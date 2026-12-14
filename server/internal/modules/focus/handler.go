package focus

import (
	"net/http"

	"github.com/wynxing/meow-focus/server/internal/realtime"
)

func RegisterRoutes(mux *http.ServeMux, _ *realtime.Hub) {
	mux.HandleFunc("POST /api/v1/focus/start", notImplemented)
	mux.HandleFunc("POST /api/v1/focus/finish", notImplemented)
	mux.HandleFunc("POST /api/v1/focus/abort", notImplemented)
}

func notImplemented(w http.ResponseWriter, _ *http.Request) {
	w.WriteHeader(http.StatusNotImplemented)
}
