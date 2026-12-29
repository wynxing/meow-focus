package store

import (
	"context"
	"database/sql"
	"errors"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/lib/pq"
)

func accountErr(err error) error {
	if errors.Is(err, sql.ErrNoRows) {
		return ErrAccountUnavailable
	}
	var pe *pq.Error
	if errors.As(err, &pe) && pe.Code == "23505" {
		return ErrAccountConflict
	}
	return err
}
func lockAccountUser(ctx context.Context, tx *sql.Tx, id int64) error {
	var found int64
	return accountErr(tx.QueryRowContext(ctx, "SELECT id FROM users WHERE id=$1 FOR UPDATE", id).Scan(&found))
}
func createPendingAccountTx(ctx context.Context, tx *sql.Tx, nickname, digest string, expires, now time.Time) (id int64, err error) {
	nickname = strings.TrimSpace(nickname)
	if nickname == "" || utf8.RuneCountInString(nickname) > 64 || !now.Before(expires) {
		return 0, ErrInvalidInput
	}
	if e := tx.QueryRowContext(ctx, "INSERT INTO users(nickname,daily_coin_date,created_at) VALUES($1,$2::date,$3) RETURNING id", nickname, now.UTC().Format("2006-01-02"), now).Scan(&id); e != nil {
		return 0, e
	}
	_, err = tx.ExecContext(ctx, "INSERT INTO account_claims(digest,user_id,expires_at) VALUES($1,$2,$3)", digest, id, expires)
	return id, accountErr(err)
}
func (p *PostgresStore) CreatePendingAccount(nickname, digest string, expires, now time.Time) (id int64, err error) {
	ctx := context.Background()
	err = p.withTx(ctx, func(tx *sql.Tx) error {
		id, err = createPendingAccountTx(ctx, tx, nickname, digest, expires, now)
		return err
	})
	if err != nil {
		id = 0
	}
	return
}
func ensureUnclaimedUserTx(ctx context.Context, tx *sql.Tx, id int64) error {
	if e := lockAccountUser(ctx, tx, id); e != nil {
		return e
	}
	var exists bool
	if e := tx.QueryRowContext(ctx, "SELECT EXISTS(SELECT 1 FROM account_credentials WHERE user_id=$1)", id).Scan(&exists); e != nil {
		return e
	}
	if exists {
		return ErrAccountUnavailable
	}
	return nil
}
func revokePendingClaimsTx(ctx context.Context, tx *sql.Tx, id int64, now time.Time) error {
	_, e := tx.ExecContext(ctx, "UPDATE account_claims SET revoked_at=$2 WHERE user_id=$1 AND consumed_at IS NULL AND revoked_at IS NULL", id, now)
	return e
}
func issueAccountClaimTx(ctx context.Context, tx *sql.Tx, id int64, digest string, expires, now time.Time) error {
	if !now.Before(expires) {
		return ErrAccountUnavailable
	}
	if e := ensureUnclaimedUserTx(ctx, tx, id); e != nil {
		return e
	}
	if e := revokePendingClaimsTx(ctx, tx, id, now); e != nil {
		return e
	}
	_, e := tx.ExecContext(ctx, "INSERT INTO account_claims(digest,user_id,expires_at) VALUES($1,$2,$3)", digest, id, expires)
	return accountErr(e)
}
func (p *PostgresStore) IssueAccountClaim(id int64, digest string, expires, now time.Time) error {
	ctx := context.Background()
	return p.withTx(ctx, func(tx *sql.Tx) error {
		return issueAccountClaimTx(ctx, tx, id, digest, expires, now)
	})
}
func (p *PostgresStore) ClaimAccount(digest, login, hash, recovery string, now time.Time) (id int64, err error) {
	ctx := context.Background()
	err = p.withTx(ctx, func(tx *sql.Tx) error {
		if e := tx.QueryRowContext(ctx, "SELECT user_id FROM account_claims WHERE digest=$1", digest).Scan(&id); e != nil {
			return accountErr(e)
		}
		if e := lockAccountUser(ctx, tx, id); e != nil {
			return e
		}
		var valid bool
		if e := tx.QueryRowContext(ctx, "SELECT EXISTS(SELECT 1 FROM account_claims WHERE digest=$1 AND user_id=$2 AND expires_at>$3 AND consumed_at IS NULL AND revoked_at IS NULL)", digest, id, now).Scan(&valid); e != nil {
			return e
		}
		if !valid {
			return ErrAccountUnavailable
		}
		if _, e := tx.ExecContext(ctx, "INSERT INTO account_credentials(user_id,login_name,password_hash,recovery_digest,updated_at) VALUES($1,$2,$3,$4,$5)", id, login, hash, recovery, now); e != nil {
			return accountErr(e)
		}
		_, e := tx.ExecContext(ctx, "UPDATE account_claims SET consumed_at=$2 WHERE digest=$1", digest, now)
		return e
	})
	if err != nil {
		id = 0
	}
	return
}
func (p *PostgresStore) AccountCredential(login string) (c AccountCredential, err error) {
	err = p.db.QueryRow("SELECT user_id,login_name,password_hash,credential_version,recovery_digest FROM account_credentials WHERE login_name=$1", login).Scan(&c.UserID, &c.LoginName, &c.PasswordHash, &c.Version, &c.RecoveryDigest)
	return c, accountErr(err)
}
func (p *PostgresStore) CreateAccountSession(s AccountSession, now time.Time) error {
	if !validSession(s, now) {
		return ErrAccountUnavailable
	}
	ctx := context.Background()
	return p.withTx(ctx, func(tx *sql.Tx) error {
		if e := lockAccountUser(ctx, tx, s.UserID); e != nil {
			return e
		}
		var version int64
		if e := tx.QueryRowContext(ctx, "SELECT credential_version FROM account_credentials WHERE user_id=$1", s.UserID).Scan(&version); e != nil {
			return accountErr(e)
		}
		if version != s.Version {
			return ErrAccountUnavailable
		}
		_, e := tx.ExecContext(ctx, `INSERT INTO account_sessions(session_id,user_id,credential_version,access_digest,refresh_digest,access_expires_at,idle_expires_at,absolute_expires_at) VALUES($1,$2,$3,$4,$5,$6,$7,$8)`, s.ID, s.UserID, s.Version, s.AccessDigest, s.RefreshDigest, s.AccessExpiresAt, s.IdleExpiresAt, s.AbsoluteExpiresAt)
		return accountErr(e)
	})
}

const accountSessionColumns = "s.session_id,s.user_id,s.credential_version,s.access_digest,s.refresh_digest,s.access_expires_at,s.idle_expires_at,s.absolute_expires_at"

func scanAccountSession(row interface{ Scan(...any) error }) (s AccountSession, err error) {
	err = row.Scan(&s.ID, &s.UserID, &s.Version, &s.AccessDigest, &s.RefreshDigest, &s.AccessExpiresAt, &s.IdleExpiresAt, &s.AbsoluteExpiresAt)
	return s, accountErr(err)
}
func (p *PostgresStore) AccountAccess(digest string, now time.Time) (AccountSession, error) {
	return scanAccountSession(p.db.QueryRow("SELECT "+accountSessionColumns+" FROM account_sessions s JOIN account_credentials c ON c.user_id=s.user_id AND c.credential_version=s.credential_version WHERE s.access_digest=$1 AND s.revoked_at IS NULL AND s.access_expires_at>$2 AND s.idle_expires_at>$2 AND s.absolute_expires_at>$2", digest, now))
}
func (p *PostgresStore) RotateAccountSession(old string, next AccountSession, now time.Time) (out AccountSession, err error) {
	ctx := context.Background()
	err = p.withTx(ctx, func(tx *sql.Tx) error {
		var id int64
		if e := tx.QueryRowContext(ctx, "SELECT user_id FROM account_sessions WHERE refresh_digest=$1", old).Scan(&id); e != nil {
			return accountErr(e)
		}
		if e := lockAccountUser(ctx, tx, id); e != nil {
			return e
		}
		s, e := scanAccountSession(tx.QueryRowContext(ctx, "SELECT "+accountSessionColumns+" FROM account_sessions s JOIN account_credentials c ON c.user_id=s.user_id AND c.credential_version=s.credential_version WHERE s.refresh_digest=$1 AND s.revoked_at IS NULL AND s.idle_expires_at>$2 AND s.absolute_expires_at>$2", old, now))
		if e != nil {
			return e
		}
		s.AccessDigest = next.AccessDigest
		s.RefreshDigest = next.RefreshDigest
		s.AccessExpiresAt = minTime(next.AccessExpiresAt, s.AbsoluteExpiresAt)
		s.IdleExpiresAt = minTime(next.IdleExpiresAt, s.AbsoluteExpiresAt)
		if _, e = tx.ExecContext(ctx, "UPDATE account_sessions SET access_digest=$2,refresh_digest=$3,access_expires_at=$4,idle_expires_at=$5 WHERE session_id=$1", s.ID, s.AccessDigest, s.RefreshDigest, s.AccessExpiresAt, s.IdleExpiresAt); e != nil {
			return accountErr(e)
		}
		out = s
		return nil
	})
	if err != nil {
		out = AccountSession{}
	}
	return
}
func (p *PostgresStore) RevokeAccountSession(userID int64, id string) error {
	ctx := context.Background()
	return p.withTx(ctx, func(tx *sql.Tx) error {
		if e := lockAccountUser(ctx, tx, userID); e != nil {
			return e
		}
		res, e := tx.ExecContext(ctx, "UPDATE account_sessions SET revoked_at=COALESCE(revoked_at,NOW()) WHERE user_id=$1 AND session_id=$2", userID, id)
		if e != nil {
			return e
		}
		n, e := res.RowsAffected()
		if e != nil {
			return e
		}
		if n != 1 {
			return ErrAccountUnavailable
		}
		return nil
	})
}
func (p *PostgresStore) RecoverAccount(login, oldRecovery, newHash, newRecovery string, now time.Time) (id int64, err error) {
	ctx := context.Background()
	err = p.withTx(ctx, func(tx *sql.Tx) error {
		if e := tx.QueryRowContext(ctx, "SELECT user_id FROM account_credentials WHERE login_name=$1", login).Scan(&id); e != nil {
			return accountErr(e)
		}
		if e := lockAccountUser(ctx, tx, id); e != nil {
			return e
		}
		res, e := tx.ExecContext(ctx, "UPDATE account_credentials SET password_hash=$3,recovery_digest=$4,credential_version=credential_version+1,updated_at=$5 WHERE user_id=$1 AND recovery_digest=$2", id, oldRecovery, newHash, newRecovery, now)
		if e != nil {
			return accountErr(e)
		}
		n, e := res.RowsAffected()
		if e != nil {
			return e
		}
		if n != 1 {
			return ErrAccountUnavailable
		}
		_, e = tx.ExecContext(ctx, "UPDATE account_sessions SET revoked_at=$2 WHERE user_id=$1 AND revoked_at IS NULL", id, now)
		return e
	})
	if err != nil {
		id = 0
	}
	return
}

func (p *PostgresStore) ReplaceAccountCredential(uid, version int64, sid, access, newHash, newRecovery string, now time.Time) error {
	ctx := context.Background()
	return p.withTx(ctx, func(tx *sql.Tx) error {
		if e := lockAccountUser(ctx, tx, uid); e != nil {
			return e
		}
		res, e := tx.ExecContext(ctx, `UPDATE account_credentials c SET password_hash=$3,recovery_digest=$4,credential_version=credential_version+1,updated_at=$5
        WHERE user_id=$1 AND credential_version=$2 AND EXISTS(
          SELECT 1 FROM account_sessions s WHERE s.user_id=c.user_id AND s.credential_version=c.credential_version AND s.session_id=$6 AND s.access_digest=$7 AND s.revoked_at IS NULL AND s.access_expires_at>$5 AND s.idle_expires_at>$5 AND s.absolute_expires_at>$5)`, uid, version, newHash, newRecovery, now, sid, access)
		if e != nil {
			return accountErr(e)
		}
		n, e := res.RowsAffected()
		if e != nil {
			return e
		}
		if n != 1 {
			return ErrAccountUnavailable
		}
		_, e = tx.ExecContext(ctx, "UPDATE account_sessions SET revoked_at=$2 WHERE user_id=$1 AND revoked_at IS NULL", uid, now)
		return e
	})
}
