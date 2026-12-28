package auth

import (
	"net/http"
	"time"

	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/store"
)

const defaultTokenTTL = 30 * 24 * time.Hour

func RegisterRoutes(mux *http.ServeMux, st store.Store, jwtSecret string) {
	mux.HandleFunc("POST /api/v1/auth/login", func(w http.ResponseWriter, r *http.Request) {
		var req struct {
			Nickname string `json:"nickname"`
		}
		if err := httpx.DecodeJSON(r, &req); err != nil {
			httpx.WriteError(w, err)
			return
		}
		user, err := st.LoginOrCreateUser(req.Nickname)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		token, err := httpx.SignToken(user.ID, jwtSecret, time.Now().UTC(), defaultTokenTTL)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, map[string]any{
			"user":  user,
			"token": token,
		})
	})

	RegisterMe(mux, st)
}

func RegisterMe(mux *http.ServeMux, st store.Store) {
	mux.HandleFunc("GET /api/v1/auth/me", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		user, err := st.GetUser(userID)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, map[string]any{"user": user})
	})
}
