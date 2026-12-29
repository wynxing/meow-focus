// Package account implements the new account primitives. They are not exposed
// by the legacy HTTP router: the secure transport and cutover are separate work.
package account

import (
	"bufio"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"regexp"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/wynxing/meow-focus/server/internal/store"
	"golang.org/x/crypto/argon2"
)

const (
	claimTTL        = 24 * time.Hour
	accessTTL       = 15 * time.Minute
	idleTTL         = 7 * 24 * time.Hour
	absoluteTTL     = 30 * 24 * time.Hour
	hashMemory      = 19 * 1024
	hashIterations  = 2
	hashParallelism = 1
	hashSize        = 32
)

var ErrInvalidCredentials = errors.New("invalid credentials or expired authorization")

// PasswordPolicyVersion is advertised by the secure health endpoint so clients
// never show a shorter minimum for an older server.
const PasswordPolicyVersion = "v2"
const PasswordMinLength = 8
const PasswordMaxLength = 128

var ErrPasswordPolicy = errors.New("password violates policy")
var ErrPasswordTooShort = fmt.Errorf("%w: too short", ErrPasswordPolicy)
var ErrPasswordTooLong = fmt.Errorf("%w: too long", ErrPasswordPolicy)
var ErrPasswordLetter = fmt.Errorf("%w: missing ASCII letter", ErrPasswordPolicy)
var ErrPasswordDigit = fmt.Errorf("%w: missing ASCII digit", ErrPasswordPolicy)
var ErrPasswordCommon = fmt.Errorf("%w: common or compromised password", ErrPasswordPolicy)
var ErrPasswordEncoding = fmt.Errorf("%w: invalid encoding", ErrPasswordPolicy)

// PasswordPolicyReason is safe to return only for checks on a password the
// caller has just supplied for enrollment/replacement, never for login checks.
func PasswordPolicyReason(e error) string {
	switch {
	case errors.Is(e, ErrPasswordTooShort):
		return "too_short"
	case errors.Is(e, ErrPasswordTooLong):
		return "too_long"
	case errors.Is(e, ErrPasswordLetter):
		return "missing_letter"
	case errors.Is(e, ErrPasswordDigit):
		return "missing_digit"
	case errors.Is(e, ErrPasswordCommon):
		return "common"
	case errors.Is(e, ErrPasswordEncoding):
		return "invalid_encoding"
	default:
		return "invalid"
	}
}

var ErrLoginPolicy = errors.New("login name must contain 3 to 64 ASCII letters, digits, periods, underscores or hyphens")
var ErrBusy = errors.New("authentication temporarily busy")
var loginPattern = regexp.MustCompile(`^[a-z0-9][a-z0-9._-]{2,63}$`)

// A small local baseline only; deployment must supply a maintained compromised-password blocklist.
var commonPasswords = map[string]bool{
	"passwordpassword": true, "password": true, "password1": true, "password123": true,
	"qwerty123": true, "qwerty1234": true, "abc12345": true, "abc123456": true,
	"12345678": true, "123456789": true, "1234567890": true, "a12345678": true,
	"admin123": true, "admin1234": true, "letmein1": true, "meowfocus1": true,
	"11111111": true, "00000000": true, "abcd1234": true, "password123456789": true, "123456789012345": true,
	"1234567890123456": true, "qwertyuiopasdfgh": true, "administrator123": true,
	"letmeinletmein123": true, "meowfocusmeowfocus": true, "abcdefghijklmnop": true,
}
var hashes = make(chan struct{}, 2)

type Service struct {
	store     store.AccountStore
	now       func() time.Time
	blocklist map[string]struct{}
}

func New(st store.AccountStore, clock func() time.Time) *Service {
	if clock == nil {
		clock = time.Now
	}
	return &Service{store: st, now: clock}
}

type Invite struct {
	UserID    int64
	Code      string
	ExpiresAt time.Time
}
type Enrollment struct {
	UserID       int64
	RecoveryCode string
}
type Session struct {
	UserID            int64     `json:"user_id"`
	ID                string    `json:"session_id"`
	AccessToken       string    `json:"access_token"`
	RefreshToken      string    `json:"refresh_token"`
	AccessExpiresAt   time.Time `json:"access_expires_at"`
	AbsoluteExpiresAt time.Time `json:"absolute_expires_at"`
}

// Session IDs are identifiers, not authenticators; access and refresh are
// independent unpredictable capabilities, protected by distinct digest domains.
func secret() (string, error) {
	var b [32]byte
	if _, err := rand.Read(b[:]); err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(b[:]), nil
}
func digest(kind, raw string) (string, error) {
	if len(raw) != 43 {
		return "", ErrInvalidCredentials
	}
	b, e := base64.RawURLEncoding.Strict().DecodeString(raw)
	if e != nil || len(b) != 32 || base64.RawURLEncoding.EncodeToString(b) != raw {
		return "", ErrInvalidCredentials
	}
	h := sha256.Sum256(append([]byte("meow-account:"+kind+":"), b...))
	return hex.EncodeToString(h[:]), nil
}
func normalizeLogin(raw string) (string, error) {
	raw = strings.TrimSpace(raw)
	for _, r := range raw {
		if r > 127 {
			return "", ErrLoginPolicy
		}
	}
	login := strings.ToLower(raw)
	if !loginPattern.MatchString(login) {
		return "", ErrLoginPolicy
	}
	return login, nil
}
func checkPassword(p string) error {
	if !utf8.ValidString(p) {
		return ErrPasswordEncoding
	}
	n := utf8.RuneCountInString(p)
	if n < PasswordMinLength {
		return ErrPasswordTooShort
	}
	if n > PasswordMaxLength || len(p) > 512 {
		return ErrPasswordTooLong
	}
	if commonPasswords[strings.ToLower(p)] {
		return ErrPasswordCommon
	}
	letter, digit := false, false
	for _, r := range p {
		letter = letter || ('a' <= r && r <= 'z') || ('A' <= r && r <= 'Z')
		digit = digit || ('0' <= r && r <= '9')
	}
	if !letter {
		return ErrPasswordLetter
	}
	if !digit {
		return ErrPasswordDigit
	}
	return nil
}
func derive(p string, salt []byte) ([]byte, error) {
	select {
	case hashes <- struct{}{}:
		defer func() { <-hashes }()
	default:
		return nil, ErrBusy
	}
	return argon2.IDKey([]byte(p), salt, hashIterations, hashMemory, hashParallelism, hashSize), nil
}

const hashPrefix = "argon2id-v19-m19456-t2-p1"

func makeHash(password string) (string, error) {
	if e := checkPassword(password); e != nil {
		return "", e
	}
	salt := make([]byte, 16)
	if _, e := rand.Read(salt); e != nil {
		return "", e
	}
	key, e := derive(password, salt)
	if e != nil {
		return "", e
	}
	return hashPrefix + "$" + base64.RawStdEncoding.EncodeToString(salt) + "$" + base64.RawStdEncoding.EncodeToString(key), nil
}
func verifyHash(password, encoded string) (bool, error) {
	// Limit expensive work, and never accept arbitrary KDF cost settings from records.
	if !utf8.ValidString(password) || len(password) > 512 {
		return false, nil
	}
	parts := strings.Split(encoded, "$")
	if len(parts) != 3 || parts[0] != hashPrefix {
		return false, ErrInvalidCredentials
	}
	salt, e := base64.RawStdEncoding.Strict().DecodeString(parts[1])
	if e != nil || len(salt) != 16 {
		return false, ErrInvalidCredentials
	}
	want, e := base64.RawStdEncoding.Strict().DecodeString(parts[2])
	if e != nil || len(want) != hashSize {
		return false, ErrInvalidCredentials
	}
	actual, e := derive(password, salt)
	if e != nil {
		return false, e
	}
	return subtle.ConstantTimeCompare(actual, want) == 1, nil
}
func (s *Service) IssueClaim(userID int64) (Invite, error) {
	raw, e := secret()
	if e != nil {
		return Invite{}, e
	}
	d, _ := digest("claim", raw)
	now := s.now().UTC()
	if e = s.store.IssueAccountClaim(userID, d, now.Add(claimTTL), now); e != nil {
		return Invite{}, e
	}
	return Invite{UserID: userID, Code: raw, ExpiresAt: now.Add(claimTTL)}, nil
}
func (s *Service) InviteNew(nickname string) (Invite, error) {
	raw, e := secret()
	if e != nil {
		return Invite{}, e
	}
	d, _ := digest("claim", raw)
	now := s.now().UTC()
	id, e := s.store.CreatePendingAccount(nickname, d, now.Add(claimTTL), now)
	if e != nil {
		return Invite{}, e
	}
	return Invite{UserID: id, Code: raw, ExpiresAt: now.Add(claimTTL)}, nil
}
func (s *Service) Claim(code, login, password string) (Enrollment, error) {
	d, e := digest("claim", code)
	if e != nil {
		return Enrollment{}, e
	}
	login, e = normalizeLogin(login)
	if e != nil {
		return Enrollment{}, e
	}
	h, e := s.hashPassword(password)
	if e != nil {
		return Enrollment{}, e
	}
	recovery, e := secret()
	if e != nil {
		return Enrollment{}, e
	}
	rd, _ := digest("recovery", recovery)
	id, e := s.store.ClaimAccount(d, login, h, rd, s.now().UTC())
	if e != nil {
		return Enrollment{}, e
	}
	return Enrollment{UserID: id, RecoveryCode: recovery}, nil
}
func (s *Service) Login(login, password string) (Session, error) {
	login, e := normalizeLogin(login)
	if e != nil {
		return Session{}, ErrInvalidCredentials
	}
	c, e := s.store.AccountCredential(login)
	if errors.Is(e, store.ErrAccountUnavailable) {
		// Same KDF work for a missing principal (no authenticatable dummy hash).
		if utf8.ValidString(password) && len(password) <= 512 {
			if _, err := derive(password, make([]byte, 16)); err != nil {
				return Session{}, err
			}
		}
		return Session{}, ErrInvalidCredentials
	}
	if e != nil {
		return Session{}, e
	}
	ok, e := verifyHash(password, c.PasswordHash)
	if e != nil {
		return Session{}, e
	}
	if !ok {
		return Session{}, ErrInvalidCredentials
	}
	now := s.now().UTC()
	id, e := secret()
	if e != nil {
		return Session{}, e
	}
	out, record, e := sessionPair(now)
	if e != nil {
		return Session{}, e
	}
	// Use digest-like hex for the non-secret session identity column.
	out.ID, _ = digest("session-id", id)
	record.ID = out.ID
	record.UserID = c.UserID
	record.Version = c.Version
	out.UserID = c.UserID
	if e = s.store.CreateAccountSession(record, now); e != nil {
		return Session{}, e
	}
	return out, nil
}
func sessionPair(now time.Time) (Session, store.AccountSession, error) {
	access, e := secret()
	if e != nil {
		return Session{}, store.AccountSession{}, e
	}
	refresh, e := secret()
	if e != nil {
		return Session{}, store.AccountSession{}, e
	}
	ad, _ := digest("access", access)
	rd, _ := digest("refresh", refresh)
	out := Session{AccessToken: access, RefreshToken: refresh, AccessExpiresAt: now.Add(accessTTL), AbsoluteExpiresAt: now.Add(absoluteTTL)}
	record := store.AccountSession{AccessDigest: ad, RefreshDigest: rd, AccessExpiresAt: out.AccessExpiresAt, IdleExpiresAt: now.Add(idleTTL), AbsoluteExpiresAt: out.AbsoluteExpiresAt}
	return out, record, nil
}
func (s *Service) Refresh(token string) (Session, error) {
	d, e := digest("refresh", token)
	if e != nil {
		return Session{}, e
	}
	now := s.now().UTC()
	out, r, e := sessionPair(now)
	if e != nil {
		return Session{}, e
	}
	r, e = s.store.RotateAccountSession(d, r, now)
	if e != nil {
		return Session{}, e
	}
	out.UserID = r.UserID
	out.ID = r.ID
	out.AccessExpiresAt = r.AccessExpiresAt
	out.AbsoluteExpiresAt = r.AbsoluteExpiresAt
	return out, nil
}
func (s *Service) Authenticate(token string) (int64, string, error) {
	d, e := digest("access", token)
	if e != nil {
		return 0, "", e
	}
	a, e := s.store.AccountAccess(d, s.now().UTC())
	if e != nil {
		return 0, "", e
	}
	return a.UserID, a.ID, nil
}
func (s *Service) Logout(token string) error {
	uid, id, e := s.Authenticate(token)
	if e != nil {
		return e
	}
	return s.store.RevokeAccountSession(uid, id)
}
func (s *Service) Recover(login, recovery, password string) (Enrollment, error) {
	login, e := normalizeLogin(login)
	if e != nil {
		return Enrollment{}, ErrInvalidCredentials
	}
	rd, e := digest("recovery", recovery)
	if e != nil {
		return Enrollment{}, e
	}
	hash, e := s.hashPassword(password)
	if e != nil {
		return Enrollment{}, e
	}
	code, e := secret()
	if e != nil {
		return Enrollment{}, e
	}
	next, _ := digest("recovery", code)
	id, e := s.store.RecoverAccount(login, rd, hash, next, s.now().UTC())
	if e != nil {
		return Enrollment{}, e
	}
	return Enrollment{UserID: id, RecoveryCode: code}, nil
}

// ChangePassword also supports replacing a lost recovery code: pass the current
// password as both old and new, subject to policy. Re-authentication is required,
// and all existing device sessions are revoked on success.
func (s *Service) ChangePassword(access, login, oldPassword, newPassword string) (Enrollment, error) {
	uid, sid, e := s.Authenticate(access)
	if e != nil {
		return Enrollment{}, e
	}
	login, e = normalizeLogin(login)
	if e != nil {
		return Enrollment{}, ErrInvalidCredentials
	}
	c, e := s.store.AccountCredential(login)
	if e != nil {
		return Enrollment{}, e
	}
	if c.UserID != uid {
		return Enrollment{}, ErrInvalidCredentials
	}
	ok, e := verifyHash(oldPassword, c.PasswordHash)
	if e != nil {
		return Enrollment{}, e
	}
	if !ok {
		return Enrollment{}, ErrInvalidCredentials
	}
	hash, e := s.hashPassword(newPassword)
	if e != nil {
		return Enrollment{}, e
	}
	raw, e := secret()
	if e != nil {
		return Enrollment{}, e
	}
	rd, _ := digest("recovery", raw)
	ad, _ := digest("access", access)
	if e = s.store.ReplaceAccountCredential(uid, c.Version, sid, ad, hash, rd, s.now().UTC()); e != nil {
		return Enrollment{}, e
	}
	return Enrollment{UserID: uid, RecoveryCode: raw}, nil
}

// NewWithBlocklist loads an operator-provided, bounded, maintained password
// denylist. A secure server must explicitly supply a real list; tests may use New.
func NewWithBlocklist(st store.AccountStore, clock func() time.Time, reader io.Reader) (*Service, error) {
	if reader == nil {
		return nil, errors.New("password blocklist required")
	}
	s := New(st, clock)
	s.blocklist = make(map[string]struct{})
	scanner := bufio.NewScanner(io.LimitReader(reader, 16<<20+1))
	scanner.Buffer(make([]byte, 4096), 8192)
	var size int
	for scanner.Scan() {
		line := scanner.Text()
		size += len(line) + 1
		if size > 16<<20 {
			return nil, errors.New("password blocklist too large")
		}
		if line != "" {
			s.blocklist[strings.ToLower(line)] = struct{}{}
		}
	}
	if err := scanner.Err(); err != nil {
		return nil, errors.New("invalid password blocklist")
	}
	if len(s.blocklist) < 100 {
		return nil, errors.New("password blocklist must contain at least 100 distinct entries")
	}
	return s, nil
}
func (s *Service) hashPassword(password string) (string, error) {
	if e := checkPassword(password); e != nil {
		return "", e
	}
	if _, denied := s.blocklist[strings.ToLower(password)]; denied {
		return "", ErrPasswordCommon
	}
	return makeHash(password)
}
