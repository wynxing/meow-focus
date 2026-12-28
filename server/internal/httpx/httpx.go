package httpx

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/wynxing/meow-focus/server/internal/store"
)

type contextKey string

const userIDContextKey contextKey = "meow_auth_user_id"

func WriteJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func WriteError(w http.ResponseWriter, err error) {
	status := http.StatusInternalServerError
	switch {
	case errors.Is(err, store.ErrUnauthorized):
		status = http.StatusUnauthorized
	case errors.Is(err, store.ErrInvalidInput), errors.Is(err, store.ErrSelfPair):
		status = http.StatusBadRequest
	case errors.Is(err, store.ErrNotFound):
		status = http.StatusNotFound
	case errors.Is(err, store.ErrForbidden):
		status = http.StatusForbidden
	case errors.Is(err, store.ErrFocusNotDue), errors.Is(err, store.ErrFocusRunning), errors.Is(err, store.ErrAlreadyPaired), errors.Is(err, store.ErrCatAlreadyFull), errors.Is(err, store.ErrNudgeCooldown), errors.Is(err, store.ErrNotCooling), errors.Is(err, store.ErrAlreadyOwned):
		status = http.StatusConflict
	case errors.Is(err, store.ErrNotPaired), errors.Is(err, store.ErrInsufficientCoins), errors.Is(err, store.ErrInsufficientItem):
		status = http.StatusUnprocessableEntity
	}
	WriteJSON(w, status, map[string]string{"error": err.Error()})
}

func DecodeJSON(r *http.Request, dst any) error {
	defer r.Body.Close()
	if err := json.NewDecoder(r.Body).Decode(dst); err != nil {
		return store.ErrInvalidInput
	}
	return nil
}

func WithAuthContext(jwtSecret string, next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		rawToken := extractBearerOrQueryToken(r)
		if rawToken != "" {
			if uid, err := VerifyToken(rawToken, jwtSecret, time.Now().UTC()); err == nil {
				ctx := context.WithValue(r.Context(), userIDContextKey, uid)
				r = r.WithContext(ctx)
			}
		}
		next.ServeHTTP(w, r)
	})
}

func extractBearerOrQueryToken(r *http.Request) string {
	if token := BearerToken(r); token != "" {
		return token
	}
	if r.URL.Path == "/api/v1/realtime/stream" {
		return strings.TrimSpace(r.URL.Query().Get("token"))
	}
	return ""
}

func RequireUserID(r *http.Request) (int64, error) {
	if uid, ok := r.Context().Value(userIDContextKey).(int64); ok && uid > 0 {
		return uid, nil
	}
	return 0, store.ErrUnauthorized
}

// BearerToken reads only the Authorization header; secure account mode never
// accepts query credentials, forwarded identity headers, or legacy tokens.
func BearerToken(r *http.Request) string {
	if len(r.Header.Values("Authorization")) != 1 {
		return ""
	}
	h := strings.TrimSpace(r.Header.Get("Authorization"))
	if len(h) > 7 && strings.EqualFold(h[:7], "Bearer ") {
		return strings.TrimSpace(h[7:])
	}
	return ""
}
func WithVerifiedUser(r *http.Request, uid int64) *http.Request {
	return r.WithContext(context.WithValue(r.Context(), userIDContextKey, uid))
}
