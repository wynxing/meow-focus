package cat

import (
	"net/http"

	"github.com/wynxing/meow-focus/server/internal/realtime"
)

func RegisterRoutes(mux *http.ServeMux, _ *realtime.Hub) {
	mux.HandleFunc("GET /api/v1/cat", notImplemented)
	mux.HandleFunc("POST /api/v1/cat/feed", notImplemented)
	mux.HandleFunc("POST /api/v1/cat/pet", notImplemented)
}

func notImplemented(w http.ResponseWriter, _ *http.Request) {
	w.WriteHeader(http.StatusNotImplemented)
}
