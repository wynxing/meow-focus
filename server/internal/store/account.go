package store

import (
	"errors"
	"time"
)

// These records contain only digests/hashes, never plaintext credentials.
// The strong-account service is deliberately separate from nickname login.
var ErrAccountUnavailable = errors.New("account unavailable")
var ErrAccountConflict = errors.New("account enrollment conflict")

type AccountCredential struct {
	UserID         int64  `json:"-"`
	LoginName      string `json:"-"`
	PasswordHash   string `json:"-"`
	Version        int64  `json:"-"`
	RecoveryDigest string `json:"-"`
}

type AccountClaim struct {
	UserID    int64
	Digest    string
	ExpiresAt time.Time
	Consumed  bool
	Revoked   bool
}

type AccountSession struct {
	ID                string
	UserID            int64
	Version           int64
	AccessDigest      string
	RefreshDigest     string
	AccessExpiresAt   time.Time
	IdleExpiresAt     time.Time
	AbsoluteExpiresAt time.Time
	Revoked           bool
}

type AccountStore interface {
	// Admin-only operations. A new pending account always gets a fresh user ID.
	CreatePendingAccount(nickname, digest string, expires, now time.Time) (int64, error)
	IssueAccountClaim(userID int64, digest string, expires, now time.Time) error
	ClaimAccount(digest, login, passwordHash, recoveryDigest string, now time.Time) (int64, error)
	AccountCredential(login string) (AccountCredential, error)
	CreateAccountSession(session AccountSession, now time.Time) error
	AccountAccess(digest string, now time.Time) (AccountSession, error)
	RotateAccountSession(oldRefresh string, replacement AccountSession, now time.Time) (AccountSession, error)
	RevokeAccountSession(userID int64, sessionID string) error
	RecoverAccount(login, oldRecovery, newHash, newRecovery string, now time.Time) (int64, error)
	ReplaceAccountCredential(userID, version int64, sessionID, accessDigest, newHash, newRecovery string, now time.Time) error
}

func validSession(s AccountSession, now time.Time) bool {
	return !s.Revoked && now.Before(s.IdleExpiresAt) && now.Before(s.AbsoluteExpiresAt)
}

func validClaim(c AccountClaim, now time.Time) bool {
	return !c.Consumed && !c.Revoked && now.Before(c.ExpiresAt)
}

var _ AccountStore = (*MemoryStore)(nil)
var _ AccountStore = (*PostgresStore)(nil)
