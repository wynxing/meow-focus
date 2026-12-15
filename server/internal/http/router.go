package apphttp

import (
	"fmt"
	"log/slog"
	"net/http"
	"time"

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
	mux := http.NewServeMux()

	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) {
		httpx.WriteJSON(w, http.StatusOK, map[string]string{"status": "ok"})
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

		ch := hub.Subscribe(coupleID)
		defer hub.Unsubscribe(coupleID, ch)
		flusher.Flush()

		for {
			select {
			case <-r.Context().Done():
				return
			case evt := <-ch:
				data, err := evt.MarshalJSONLine()
				if err != nil {
					continue
				}
				_, _ = fmt.Fprintf(w, "event: %s\ndata: %s\n\n", evt.Type, data)
				flusher.Flush()
			}
		}
	})

	auth.RegisterRoutes(mux, st, jwtSecret)
	couple.RegisterRoutes(mux, st, hub)
	cat.RegisterRoutes(mux, st, hub)
	focus.RegisterRoutes(mux, st, hub, nowFn)
	shop.RegisterRoutes(mux, st)

	logger.Info("http routes registered")
	return withCORS(httpx.WithAuthContext(jwtSecret, mux))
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
