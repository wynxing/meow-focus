package apphttp

import (
	"encoding/json"
	"log/slog"
	"net/http"

	"github.com/wynxing/meow-focus/server/internal/modules/auth"
	"github.com/wynxing/meow-focus/server/internal/modules/cat"
	"github.com/wynxing/meow-focus/server/internal/modules/couple"
	"github.com/wynxing/meow-focus/server/internal/modules/focus"
	"github.com/wynxing/meow-focus/server/internal/modules/shop"
	"github.com/wynxing/meow-focus/server/internal/realtime"
)

func NewRouter(logger *slog.Logger, hub *realtime.Hub) http.Handler {
	mux := http.NewServeMux()

	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
	})

	auth.RegisterRoutes(mux)
	couple.RegisterRoutes(mux)
	cat.RegisterRoutes(mux, hub)
	focus.RegisterRoutes(mux, hub)
	shop.RegisterRoutes(mux)

	logger.Info("http routes registered")
	return mux
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}
