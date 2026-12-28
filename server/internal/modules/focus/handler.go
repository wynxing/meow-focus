package focus

import (
	"fmt"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

var reportZonePattern = regexp.MustCompile(`^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)+$`)

func reportTimezone(r *http.Request) (*time.Location, error) {
	values, ok := r.URL.Query()["timezone"]
	if !ok {
		return time.UTC, nil
	}
	if len(values) != 1 {
		return nil, fmt.Errorf("%w: invalid report timezone", store.ErrInvalidInput)
	}
	name := values[0]
	if name == "UTC" {
		return time.UTC, nil
	}
	if len(name) > 100 || !reportZonePattern.MatchString(name) || strings.HasPrefix(name, "posix/") || strings.HasPrefix(name, "right/") {
		return nil, fmt.Errorf("%w: invalid report timezone", store.ErrInvalidInput)
	}
	location, err := time.LoadLocation(name)
	if err != nil {
		return nil, fmt.Errorf("%w: invalid report timezone", store.ErrInvalidInput)
	}
	return location, nil
}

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
		location, err := reportTimezone(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		week, err := st.GetFocusWeekIn(userID, nowFn(), location)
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

	// Separate endpoint lets new clients detect an older server safely rather
	// than silently retrying a legacy non-idempotent start.
	mux.HandleFunc("POST /api/v1/focus/start-recoverable", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		var req struct {
			Tag           string `json:"tag"`
			Mode          string `json:"mode"`
			TargetMinutes int    `json:"target_minutes"`
			RequestID     string `json:"request_id"`
		}
		if err := httpx.DecodeJSON(r, &req); err != nil {
			httpx.WriteError(w, err)
			return
		}
		sess, created, err := st.StartFocusRecoverable(userID, req.Tag, req.Mode, req.TargetMinutes, req.RequestID)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		if created && sess.CoupleID != nil {
			hub.NotifyCouple(*sess.CoupleID, "partner_focus_started", map[string]any{"user_id": userID, "session": sess})
		}
		status := http.StatusOK
		if created {
			status = http.StatusCreated
		}
		httpx.WriteJSON(w, status, map[string]any{"session": sess})
	})
	mux.HandleFunc("GET /api/v1/focus/session/{id}", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
		if err != nil || id <= 0 {
			httpx.WriteError(w, store.ErrInvalidInput)
			return
		}
		sess, err := st.GetFocusSession(userID, id)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, map[string]any{"session": sess})
	})

	mux.HandleFunc("GET /api/v1/focus/request/{key}", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		sess, err := st.GetFocusByRequest(userID, r.PathValue("key"))
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, map[string]any{"session": sess})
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
		if sess.CoupleID != nil {
			hub.NotifyCouple(*sess.CoupleID, "partner_focus_aborted", map[string]any{"user_id": userID})
		}
		httpx.WriteJSON(w, http.StatusOK, map[string]any{"session": sess})
	})
}
