package focus

import (
	"net/http"
	"time"

	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func RegisterRoutes(mux *http.ServeMux, st store.Store, hub *realtime.Hub, nowFn func() time.Time) {
	if nowFn == nil {
		nowFn = func() time.Time { return time.Now().UTC() }
	}
	mux.HandleFunc("GET /api/v1/focus/weekly", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		week, err := st.GetFocusWeek(userID, nowFn())
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, week)
	})

	mux.HandleFunc("POST /api/v1/focus/start", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		var req struct {
			Tag           string `json:"tag"`
			Mode          string `json:"mode"`
			TargetMinutes int    `json:"target_minutes"`
		}
		if err := httpx.DecodeJSON(r, &req); err != nil {
			httpx.WriteError(w, err)
			return
		}
		sess, err := st.StartFocus(userID, req.Tag, req.Mode, req.TargetMinutes)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		if sess.CoupleID != nil {
			hub.NotifyCouple(*sess.CoupleID, "partner_focus_started", map[string]any{
				"user_id": userID,
				"session": sess,
			})
		}
		httpx.WriteJSON(w, http.StatusCreated, map[string]any{"session": sess})
	})

	mux.HandleFunc("POST /api/v1/focus/finish", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		var req struct {
			SessionID int64 `json:"session_id"`
		}
		if err := httpx.DecodeJSON(r, &req); err != nil {
			httpx.WriteError(w, err)
			return
		}
		sess, user, cat, err := st.FinishFocus(userID, req.SessionID, nowFn())
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		if sess.CoupleID != nil {
			hub.NotifyCouple(*sess.CoupleID, "partner_focus_finished", map[string]any{
				"user_id": userID,
				"session": sess,
				"cat":     cat,
			})
		}
		httpx.WriteJSON(w, http.StatusOK, map[string]any{
			"session": sess,
			"user":    user,
			"cat":     cat,
		})
	})

	mux.HandleFunc("POST /api/v1/focus/abort", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		var req struct {
			SessionID int64 `json:"session_id"`
		}
		if err := httpx.DecodeJSON(r, &req); err != nil {
			httpx.WriteError(w, err)
			return
		}
		sess, err := st.AbortFocus(userID, req.SessionID)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, map[string]any{"session": sess})
	})
}
