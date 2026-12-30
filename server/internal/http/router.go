package apphttp

import (
	"fmt"
	"log/slog"
	"net/http"
	"time"

	"github.com/wynxing/meow-focus/server/internal/account"
	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/modules/auth"
	"github.com/wynxing/meow-focus/server/internal/modules/cat"
	"github.com/wynxing/meow-focus/server/internal/modules/couple"
	"github.com/wynxing/meow-focus/server/internal/modules/focus"
	"github.com/wynxing/meow-focus/server/internal/modules/shop"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func NewRouter(logger *slog.Logger, st store.Store, hub *realtime.Hub, jwtSecret string) http.Handler {
	return NewRouterWithClock(logger, st, hub, jwtSecret, nil)
}

func NewRouterWithClock(logger *slog.Logger, st store.Store, hub *realtime.Hub, jwtSecret string, nowFn func() time.Time) http.Handler {
	return buildRouter(logger, st, hub, jwtSecret, nowFn, nil, "")
}

// NewSecureRouter is intentionally separate. No legacy sign-in or JWT middleware
// is installed in this mode; TLS is required even if an untrusted proxy claims HTTPS.
func NewSecureRouter(logger *slog.Logger, st store.Store, hub *realtime.Hub, svc *account.Service, serverID string, nowFn func() time.Time) http.Handler {
	if svc == nil || serverID == "" {
		panic("secure router requires service and instance identity")
	}
	return buildRouter(logger, st, hub, "", nowFn, svc, serverID)
}

func buildRouter(logger *slog.Logger, st store.Store, hub *realtime.Hub, jwtSecret string, nowFn func() time.Time, svc *account.Service, serverID string) http.Handler {
	mux := http.NewServeMux()

	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) {
		out := map[string]string{"status": "ok", "auth_mode": "legacy"}
		if svc != nil {
			out["auth_mode"] = "account"
			out["password_policy"] = account.PasswordPolicyVersion
			out["server_id"] = serverID
			out["shared_goal"] = "v1"
			out["quiet_notes"] = "v1"
			out["companion_snapshot"] = "v1"
		}
		httpx.WriteJSON(w, http.StatusOK, out)
	})

	mux.HandleFunc("GET /api/v1/realtime/stream", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		coupleID, ok := st.GetCoupleIDForUser(userID)
		if !ok {
			httpx.WriteError(w, store.ErrNotPaired)
			return
		}
		flusher, ok := w.(http.Flusher)
		if !ok {
			http.Error(w, "streaming unsupported", http.StatusInternalServerError)
			return
		}
		w.Header().Set("Content-Type", "text/event-stream")
		w.Header().Set("Cache-Control", "no-cache")
		w.Header().Set("Connection", "keep-alive")

		// Recheck both live account session and couple membership before every
		// event, and periodically even when the stream is otherwise idle.
		valid := func() bool {
			if svc == nil {
				return true
			}
			uid, _, e := svc.Authenticate(httpx.BearerToken(r))
			current, paired := st.GetCoupleIDForUser(userID)
			return e == nil && uid == userID && paired && current == coupleID
		}
		var heartbeat <-chan time.Time
		if svc != nil {
			ticker := time.NewTicker(5 * time.Second)
			defer ticker.Stop()
			heartbeat = ticker.C
		}
		ch := hub.Subscribe(coupleID)
		defer hub.Unsubscribe(coupleID, ch)
		flusher.Flush()

		for {
			select {
			case <-r.Context().Done():
				return
			case <-heartbeat:
				if !valid() {
					return
				}
				if _, e := fmt.Fprint(w, ": keepalive\n\n"); e != nil {
					return
				}
				flusher.Flush()
			case evt, open := <-ch:
				if !open || !valid() {
					return
				}
				data, err := evt.MarshalJSONLine()
				if err != nil {
					continue
				}
				if _, e := fmt.Fprintf(w, "event: %s\ndata: %s\n\n", evt.Type, data); e != nil {
					return
				}
				flusher.Flush()
			}
		}
	})

	if svc != nil {
		auth.RegisterAccountRoutes(mux, st, svc, nowFn)
		registerSharedGoals(mux, st, svc, nowFn)
		registerQuietNotes(mux, st, svc, nowFn)
		registerCompanionSnapshot(mux, st, svc, nowFn)
	} else {
		auth.RegisterRoutes(mux, st, jwtSecret)
	}
	couple.RegisterRoutes(mux, st, hub)
	cat.RegisterRoutes(mux, st, hub)
	registerActions(mux, st, hub)
	focus.RegisterRoutes(mux, st, hub, nowFn)
	shop.RegisterRoutes(mux, st, hub)

	logger.Info("http routes registered")
	if svc == nil {
		return withCORS(httpx.WithAuthContext(jwtSecret, mux))
	}
	// Native clients send TLS and Bearer only. Don't trust forwarded headers
	// or enable cross-origin browser access on this candidate.
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		if r.TLS == nil {
			httpx.WriteJSON(w, http.StatusUpgradeRequired, map[string]string{"error": "https_required"})
			return
		}
		// The same instance identity is authenticated by this TLS response;
		// native clients reject a changed instance between probe and data read.
		w.Header().Set("X-MeowFocus-Server-ID", serverID)
		if token := httpx.BearerToken(r); token != "" {
			if uid, _, e := svc.Authenticate(token); e == nil {
				r = httpx.WithVerifiedUser(r, uid)
			}
		}
		mux.ServeHTTP(w, r)
	})
}

func withCORS(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Headers", "Content-Type, X-User-ID, Authorization")
		w.Header().Set("Access-Control-Allow-Methods", "GET, POST, PUT, PATCH, DELETE, OPTIONS")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}
