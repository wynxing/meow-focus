package auth

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"mime"
	"net"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/wynxing/meow-focus/server/internal/account"
	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/store"
)

type bucket struct {
	count int
	until time.Time
}
type accountLimiter struct {
	mu      sync.Mutex
	buckets map[string]bucket
	global  bucket
	clock   func() time.Time
}

func keyDigest(value string) string {
	h := sha256.Sum256([]byte(value))
	return hex.EncodeToString(h[:])
}
func allowBucket(b bucket, now time.Time, window time.Duration, max int) (bucket, bool) {
	if !now.Before(b.until) {
		b = bucket{until: now.Add(window)}
	}
	if b.count >= max {
		return b, false
	}
	b.count++
	return b, true
}

// Single-process limiter for isolated and small-instance tests. No forwarded
// address headers are trusted. Global work/size/entry caps prevent map or KDF
// exhaustion; moving to multiple workers requires a shared persistent limiter.
func (l *accountLimiter) allow(r *http.Request, principal string) bool {
	now := l.clock()
	ip, _, e := net.SplitHostPort(r.RemoteAddr)
	if e != nil {
		ip = r.RemoteAddr
	}
	source := "src:" + keyDigest(ip)
	target := "account:" + keyDigest(strings.ToLower(strings.TrimSpace(principal)))
	l.mu.Lock()
	defer l.mu.Unlock()
	for k, b := range l.buckets {
		if !now.Before(b.until) {
			delete(l.buckets, k)
		}
	}
	next, ok := allowBucket(l.global, now, time.Minute, 120)
	if !ok {
		return false
	}
	l.global = next
	if len(l.buckets) > 4094 {
		return false
	}
	s, ok := allowBucket(l.buckets[source], now, time.Minute, 30)
	if !ok {
		return false
	}
	l.buckets[source] = s
	if principal != "" {
		b, ok := allowBucket(l.buckets[target], now, 5*time.Minute, 10)
		if !ok {
			return false
		}
		l.buckets[target] = b
	}
	return true
}

func securityError(w http.ResponseWriter, status int, code string) {
	httpx.WriteJSON(w, status, map[string]string{"error": code})
}
func decodeAccount(w http.ResponseWriter, r *http.Request, dst any) bool {
	media, _, e := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if e != nil || media != "application/json" {
		securityError(w, http.StatusUnsupportedMediaType, "json_required")
		return false
	}
	r.Body = http.MaxBytesReader(w, r.Body, 16<<10)
	defer r.Body.Close()
	dec := json.NewDecoder(r.Body)
	dec.DisallowUnknownFields()
	if e = dec.Decode(dst); e != nil {
		securityError(w, http.StatusBadRequest, "invalid_input")
		return false
	}
	if e = dec.Decode(new(any)); e != io.EOF {
		securityError(w, http.StatusBadRequest, "invalid_input")
		return false
	}
	return true
}
func accountFailure(w http.ResponseWriter, e error) {
	switch {
	case errors.Is(e, account.ErrPasswordPolicy):
		// Preserve the legacy machine-readable error, adding a fixed reason for
		// updated clients. Never include the supplied password or blocklist entry.
		httpx.WriteJSON(w, http.StatusBadRequest, map[string]string{
			"error": "password_policy", "reason": account.PasswordPolicyReason(e),
		})
	case errors.Is(e, account.ErrLoginPolicy):
		securityError(w, http.StatusBadRequest, "login_policy")
	case errors.Is(e, account.ErrBusy):
		w.Header().Set("Retry-After", "3")
		securityError(w, http.StatusTooManyRequests, "try_later")
	case errors.Is(e, store.ErrAccountConflict), errors.Is(e, store.ErrAccountUnavailable), errors.Is(e, account.ErrInvalidCredentials):
		securityError(w, http.StatusUnauthorized, "invalid_credentials_or_invitation")
	default:
		securityError(w, http.StatusServiceUnavailable, "authentication_unavailable")
	}
}
func RegisterAccountRoutes(mux *http.ServeMux, st store.Store, svc *account.Service, clock func() time.Time) {
	if clock == nil {
		clock = time.Now
	}
	limiter := accountLimiter{buckets: make(map[string]bucket), clock: clock}
	permitted := func(w http.ResponseWriter, r *http.Request, principal string) bool {
		if !limiter.allow(r, principal) {
			w.Header().Set("Retry-After", "60")
			securityError(w, http.StatusTooManyRequests, "try_later")
			return false
		}
		return true
	}
	// Old client receives an explicit upgrade-required status. It never gets a legacy token.
	mux.HandleFunc("POST /api/v1/auth/login", func(w http.ResponseWriter, _ *http.Request) {
		securityError(w, http.StatusUpgradeRequired, "secure_client_required")
	})
	RegisterMe(mux, st)
	mux.HandleFunc("POST /api/v1/auth/account/claim", func(w http.ResponseWriter, r *http.Request) {
		var q struct {
			Code     string `json:"code"`
			Login    string `json:"login"`
			Password string `json:"password"`
		}
		if !decodeAccount(w, r, &q) || !permitted(w, r, q.Login) {
			return
		}
		en, e := svc.Claim(q.Code, q.Login, q.Password)
		if e != nil {
			accountFailure(w, e)
			return
		}
		httpx.WriteJSON(w, http.StatusCreated, map[string]any{"user_id": en.UserID, "recovery_code": en.RecoveryCode})
	})
	mux.HandleFunc("POST /api/v1/auth/account/login", func(w http.ResponseWriter, r *http.Request) {
		var q struct {
			Login    string `json:"login"`
			Password string `json:"password"`
		}
		if !decodeAccount(w, r, &q) || !permitted(w, r, q.Login) {
			return
		}
		session, e := svc.Login(q.Login, q.Password)
		if e != nil {
			accountFailure(w, e)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, session)
	})
	mux.HandleFunc("POST /api/v1/auth/account/refresh", func(w http.ResponseWriter, r *http.Request) {
		var q struct {
			Token string `json:"refresh_token"`
		}
		if !decodeAccount(w, r, &q) || !permitted(w, r, "") {
			return
		}
		session, e := svc.Refresh(q.Token)
		if e != nil {
			accountFailure(w, e)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, session)
	})
	mux.HandleFunc("POST /api/v1/auth/account/recover", func(w http.ResponseWriter, r *http.Request) {
		var q struct {
			Login    string `json:"login"`
			Code     string `json:"recovery_code"`
			Password string `json:"password"`
		}
		if !decodeAccount(w, r, &q) || !permitted(w, r, q.Login) {
			return
		}
		en, e := svc.Recover(q.Login, q.Code, q.Password)
		if e != nil {
			accountFailure(w, e)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, map[string]any{"user_id": en.UserID, "recovery_code": en.RecoveryCode})
	})
	mux.HandleFunc("POST /api/v1/auth/account/change-password", func(w http.ResponseWriter, r *http.Request) {
		var q struct {
			Login string `json:"login"`
			Old   string `json:"old_password"`
			New   string `json:"new_password"`
		}
		if !decodeAccount(w, r, &q) || !permitted(w, r, q.Login) {
			return
		}
		en, e := svc.ChangePassword(httpx.BearerToken(r), q.Login, q.Old, q.New)
		if e != nil {
			accountFailure(w, e)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, map[string]any{"user_id": en.UserID, "recovery_code": en.RecoveryCode})
	})
	mux.HandleFunc("POST /api/v1/auth/account/logout", func(w http.ResponseWriter, r *http.Request) {
		if !permitted(w, r, "") {
			return
		}
		if e := svc.Logout(httpx.BearerToken(r)); e != nil {
			accountFailure(w, e)
			return
		}
		w.WriteHeader(http.StatusNoContent)
	})
}
