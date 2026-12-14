package httpx

import (
	"encoding/json"
	"errors"
	"net/http"
	"strconv"

	"github.com/wynxing/meow-focus/server/internal/store"
)

func WriteJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func WriteError(w http.ResponseWriter, err error) {
	status := http.StatusInternalServerError
	switch {
	case errors.Is(err, store.ErrInvalidInput):
		status = http.StatusBadRequest
	case errors.Is(err, store.ErrNotFound):
		status = http.StatusNotFound
	case errors.Is(err, store.ErrForbidden):
		status = http.StatusForbidden
	case errors.Is(err, store.ErrAlreadyPaired), errors.Is(err, store.ErrCatAlreadyFull), errors.Is(err, store.ErrNudgeCooldown):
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

func RequireUserID(r *http.Request) (int64, error) {
	raw := r.Header.Get("X-User-ID")
	if raw == "" {
		raw = r.URL.Query().Get("user_id")
	}
	id, err := strconv.ParseInt(raw, 10, 64)
	if err != nil || id <= 0 {
		return 0, store.ErrInvalidInput
	}
	return id, nil
}
