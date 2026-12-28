package store

import (
	"strings"
	"time"
	"unicode/utf8"

	"github.com/wynxing/meow-focus/server/internal/domain"
)

func (m *MemoryStore) CreatePendingAccount(nickname, digest string, expires, now time.Time) (int64, error) {
	nickname = strings.TrimSpace(nickname)
	if nickname == "" || utf8.RuneCountInString(nickname) > 64 || !now.Before(expires) {
		return 0, ErrInvalidInput
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	if _, exists := m.accountClaims[digest]; exists {
		return 0, ErrAccountConflict
	}
	id := m.nextUserID
	m.nextUserID++
	m.users[id] = &domain.User{ID: id, Nickname: nickname, CreatedAt: now, DailyCoinDate: now.UTC().Format("2006-01-02")}
	m.accountClaims[digest] = AccountClaim{UserID: id, Digest: digest, ExpiresAt: expires}
	return id, nil
}

func (m *MemoryStore) IssueAccountClaim(userID int64, digest string, expires, now time.Time) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if _, ok := m.users[userID]; !ok || !now.Before(expires) {
		return ErrAccountUnavailable
	}
	if _, ok := m.accountCredentials[userID]; ok {
		return ErrAccountUnavailable
	}
	if _, ok := m.accountClaims[digest]; ok {
		return ErrAccountConflict
	}
	for k, c := range m.accountClaims {
		if c.UserID == userID && !c.Consumed && !c.Revoked {
			c.Revoked = true
			m.accountClaims[k] = c
		}
	}
	m.accountClaims[digest] = AccountClaim{UserID: userID, Digest: digest, ExpiresAt: expires}
	return nil
}

func (m *MemoryStore) ClaimAccount(digest, login, hash, recovery string, now time.Time) (int64, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	c, ok := m.accountClaims[digest]
	if !ok || !validClaim(c, now) {
		return 0, ErrAccountUnavailable
	}
	if _, ok = m.accountCredentials[c.UserID]; ok {
		return 0, ErrAccountUnavailable
	}
	for _, cred := range m.accountCredentials {
		if cred.LoginName == login || cred.RecoveryDigest == recovery {
			return 0, ErrAccountConflict
		}
	}
	m.accountCredentials[c.UserID] = AccountCredential{UserID: c.UserID, LoginName: login, PasswordHash: hash, Version: 1, RecoveryDigest: recovery}
	c.Consumed = true
	m.accountClaims[digest] = c
	return c.UserID, nil
}

func (m *MemoryStore) AccountCredential(login string) (AccountCredential, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	for _, c := range m.accountCredentials {
		if c.LoginName == login {
			return c, nil
		}
	}
	return AccountCredential{}, ErrAccountUnavailable
}

func (m *MemoryStore) CreateAccountSession(s AccountSession, now time.Time) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	c, ok := m.accountCredentials[s.UserID]
	if !ok || c.Version != s.Version || !validSession(s, now) {
		return ErrAccountUnavailable
	}
	if _, ok = m.accountSessions[s.ID]; ok {
		return ErrAccountConflict
	}
	for _, v := range m.accountSessions {
		if v.AccessDigest == s.AccessDigest || v.RefreshDigest == s.RefreshDigest {
			return ErrAccountConflict
		}
	}
	m.accountSessions[s.ID] = s
	return nil
}
func (m *MemoryStore) AccountAccess(digest string, now time.Time) (AccountSession, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	for _, s := range m.accountSessions {
		if s.AccessDigest == digest && validSession(s, now) && now.Before(s.AccessExpiresAt) && m.accountCredentials[s.UserID].Version == s.Version {
			return s, nil
		}
	}
	return AccountSession{}, ErrAccountUnavailable
}

func (m *MemoryStore) RotateAccountSession(old string, next AccountSession, now time.Time) (AccountSession, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	for id, s := range m.accountSessions {
		if s.RefreshDigest != old || !validSession(s, now) || m.accountCredentials[s.UserID].Version != s.Version {
			continue
		}
		for _, v := range m.accountSessions {
			if v.AccessDigest == next.AccessDigest || v.RefreshDigest == next.RefreshDigest {
				return AccountSession{}, ErrAccountConflict
			}
		}
		s.AccessDigest = next.AccessDigest
		s.RefreshDigest = next.RefreshDigest
		s.AccessExpiresAt = minTime(next.AccessExpiresAt, s.AbsoluteExpiresAt)
		s.IdleExpiresAt = minTime(next.IdleExpiresAt, s.AbsoluteExpiresAt)
		m.accountSessions[id] = s
		return s, nil
	}
	return AccountSession{}, ErrAccountUnavailable
}

func minTime(a, b time.Time) time.Time {
	if a.Before(b) {
		return a
	}
	return b
}

func (m *MemoryStore) RevokeAccountSession(userID int64, id string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	s, ok := m.accountSessions[id]
	if !ok || s.UserID != userID {
		return ErrAccountUnavailable
	}
	s.Revoked = true
	m.accountSessions[id] = s
	return nil
}
func (m *MemoryStore) RecoverAccount(login, oldRecovery, newHash, newRecovery string, now time.Time) (int64, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	for id, c := range m.accountCredentials {
		if c.LoginName != login || c.RecoveryDigest != oldRecovery {
			continue
		}
		for _, v := range m.accountCredentials {
			if v.RecoveryDigest == newRecovery {
				return 0, ErrAccountConflict
			}
		}
		c.PasswordHash = newHash
		c.RecoveryDigest = newRecovery
		c.Version++
		m.accountCredentials[id] = c
		for k, s := range m.accountSessions {
			if s.UserID == id {
				s.Revoked = true
				m.accountSessions[k] = s
			}
		}
		return id, nil
	}
	return 0, ErrAccountUnavailable
}

func (m *MemoryStore) ReplaceAccountCredential(uid, version int64, sid, access, newHash, newRecovery string, now time.Time) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	c, ok := m.accountCredentials[uid]
	if !ok || c.Version != version {
		return ErrAccountUnavailable
	}
	s, ok := m.accountSessions[sid]
	if !ok || s.UserID != uid || s.Version != version || s.AccessDigest != access || !validSession(s, now) || !now.Before(s.AccessExpiresAt) {
		return ErrAccountUnavailable
	}
	for _, v := range m.accountCredentials {
		if v.RecoveryDigest == newRecovery {
			return ErrAccountConflict
		}
	}
	c.Version++
	c.PasswordHash = newHash
	c.RecoveryDigest = newRecovery
	m.accountCredentials[uid] = c
	for k, s := range m.accountSessions {
		if s.UserID == uid {
			s.Revoked = true
			m.accountSessions[k] = s
		}
	}
	return nil
}
