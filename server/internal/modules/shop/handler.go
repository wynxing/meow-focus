package shop

import "net/http"

func RegisterRoutes(mux *http.ServeMux) {
	mux.HandleFunc("GET /api/v1/shop/items", notImplemented)
	mux.HandleFunc("POST /api/v1/shop/buy", notImplemented)
	mux.HandleFunc("POST /api/v1/shop/decor/equip", notImplemented)
}

func notImplemented(w http.ResponseWriter, _ *http.Request) {
	w.WriteHeader(http.StatusNotImplemented)
}
