// A deliberately narrow local operator store. It never runs migrations or
// activates account mode; every operation verifies the already-active target.
package store

import (
	"context"
	"database/sql"
	"errors"
	"io/fs"
	"regexp"
	"strings"
	"time"

	"github.com/lib/pq"
	"github.com/wynxing/meow-focus/server/migrations"
)

var ErrOperatorTarget = errors.New("operator target does not match an already migrated secure database")
var operatorServerID = regexp.MustCompile(`^[a-zA-Z0-9_-]{16,128}$`)

type AccountOperator struct {
	db                         *sql.DB
	database, serverID, schema string
	expectedUserID             int64
	expectedNickname           string
}

// OpenAccountOperator is intended only for an independently verified production
// target. The public schema is fixed; a caller cannot use a custom search path
// to make the preflight inspect different tables than the subsequent writes.
func OpenAccountOperator(ctx context.Context, dsn, database, serverID string, expectedUserID int64, expectedNickname string) (*AccountOperator, error) {
	return openAccountOperator(ctx, dsn, database, serverID, "public", expectedUserID, expectedNickname)
}

func openAccountOperator(ctx context.Context, dsn, database, serverID, schema string, expectedUserID int64, expectedNickname string) (*AccountOperator, error) {
	if strings.TrimSpace(dsn) == "" || strings.TrimSpace(database) == "" || !operatorServerID.MatchString(serverID) ||
		expectedUserID < 0 || (expectedUserID > 0) != (strings.TrimSpace(expectedNickname) != "") {
		return nil, ErrOperatorTarget
	}
	db, err := sql.Open("postgres", dsn)
	if err != nil {
		return nil, ErrOperatorTarget
	}
	db.SetMaxOpenConns(1)
	op := &AccountOperator{db: db, database: database, serverID: serverID, schema: schema, expectedUserID: expectedUserID, expectedNickname: expectedNickname}
	if err := op.withVerifiedTx(ctx, true, func(context.Context, *sql.Tx) error { return nil }); err != nil {
		db.Close()
		return nil, ErrOperatorTarget
	}
	return op, nil
}

func (op *AccountOperator) Close() error { return op.db.Close() }

func (op *AccountOperator) withVerifiedTx(parent context.Context, readOnly bool, fn func(context.Context, *sql.Tx) error) error {
	ctx, cancel := context.WithTimeout(parent, 15*time.Second)
	defer cancel()
	tx, err := op.db.BeginTx(ctx, &sql.TxOptions{ReadOnly: readOnly})
	if err != nil {
		return ErrOperatorTarget
	}
	defer tx.Rollback()
	// Put pg_temp last explicitly, and pg_catalog first. Use only the schema
	// selected by the constructor (not connection URL search_path).
	if _, err = tx.ExecContext(ctx, "SET LOCAL search_path = pg_catalog, "+pq.QuoteIdentifier(op.schema)+", pg_temp"); err != nil {
		return ErrOperatorTarget
	}
	var database, serverID string
	if err = tx.QueryRowContext(ctx, "SELECT current_database()").Scan(&database); err != nil || database != op.database {
		return ErrOperatorTarget
	}
	if !readOnly {
		// Serialize with the API's migration function and keep target validation
		// and claim state changes together in a single transaction.
		if _, err = tx.ExecContext(ctx, "SELECT pg_advisory_xact_lock(72839104)"); err != nil {
			return ErrOperatorTarget
		}
	}
	schemaPrefix := pq.QuoteIdentifier(op.schema) + "."
	if err = tx.QueryRowContext(ctx, "SELECT server_id FROM "+schemaPrefix+"account_security_mode WHERE singleton=TRUE").Scan(&serverID); err != nil || serverID != op.serverID {
		return ErrOperatorTarget
	}
	entries, err := fs.ReadDir(migrations.Files, ".")
	if err != nil {
		return ErrOperatorTarget
	}
	want := map[string]bool{}
	for _, entry := range entries {
		if !entry.IsDir() && strings.HasSuffix(entry.Name(), ".sql") {
			want[entry.Name()] = true
		}
	}
	rows, err := tx.QueryContext(ctx, "SELECT filename FROM "+schemaPrefix+"schema_migrations")
	if err != nil {
		return ErrOperatorTarget
	}
	for rows.Next() {
		var name string
		if err := rows.Scan(&name); err != nil || !want[name] {
			rows.Close()
			return ErrOperatorTarget
		}
		delete(want, name)
	}
	err = rows.Err()
	rows.Close()
	if err != nil || len(want) != 0 {
		return ErrOperatorTarget
	}
	// Fail closed rather than falling through to an unrelated temporary table
	// if a DB administrator has accidentally removed or replaced a table.
	for _, table := range []string{"users", "account_claims", "account_credentials"} {
		var match bool
		err = tx.QueryRowContext(ctx, `SELECT EXISTS(
			SELECT 1 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
			WHERE n.nspname=$1 AND c.relname=$2 AND c.relkind='r' AND c.oid=pg_catalog.to_regclass($2::text))`, op.schema, table).Scan(&match)
		if err != nil || !match {
			return ErrOperatorTarget
		}
	}
	if err := fn(ctx, tx); err != nil {
		return err
	}
	return tx.Commit()
}

// The expected ID and nickname must both have been independently verified.
// This checks the exact row under the same lock used by all credential writes.
func (op *AccountOperator) verifyUser(ctx context.Context, tx *sql.Tx, id int64) error {
	if id <= 0 || id != op.expectedUserID {
		return ErrOperatorTarget
	}
	var nickname string
	if err := tx.QueryRowContext(ctx, "SELECT nickname FROM users WHERE id=$1 FOR UPDATE", id).Scan(&nickname); err != nil || nickname != op.expectedNickname {
		return ErrOperatorTarget
	}
	return ensureUnclaimedUserTx(ctx, tx, id)
}
func (op *AccountOperator) IssueAccountClaim(id int64, digest string, expires, now time.Time) error {
	return op.withVerifiedTx(context.Background(), false, func(ctx context.Context, tx *sql.Tx) error {
		if err := op.verifyUser(ctx, tx, id); err != nil {
			return err
		}
		return issueAccountClaimTx(ctx, tx, id, digest, expires, now)
	})
}
func (op *AccountOperator) CreatePendingAccount(nickname, digest string, expires, now time.Time) (id int64, err error) {
	if op.expectedUserID != 0 {
		return 0, ErrOperatorTarget
	}
	err = op.withVerifiedTx(context.Background(), false, func(ctx context.Context, tx *sql.Tx) error {
		id, err = createPendingAccountTx(ctx, tx, nickname, digest, expires, now)
		return err
	})
	if err != nil {
		id = 0
	}
	return
}
func (op *AccountOperator) RevokeClaim(id int64, now time.Time) error {
	return op.withVerifiedTx(context.Background(), false, func(ctx context.Context, tx *sql.Tx) error {
		if err := op.verifyUser(ctx, tx, id); err != nil {
			return err
		}
		return revokePendingClaimsTx(ctx, tx, id, now)
	})
}
