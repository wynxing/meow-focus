package couple

import "net/http"

func RegisterRoutes(mux *http.ServeMux) {
	mux.HandleFunc("POST /api/v1/couples/pair", notImplemented)
	mux.HandleFunc("POST /api/v1/couples/unbind", notImplemented)
	mux.HandleFunc("GET /api/v1/couples/dashboard", notImplemented)
}

func notImplemented(w http.ResponseWriter, _ *http.Request) {
	w.WriteHeader(http.StatusNotImplemented)
}
