package apphttp

import (
	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
	"net/http"
)

func registerActions(mux *http.ServeMux, st store.Store, hub *realtime.Hub) {
	mux.HandleFunc("POST /api/v1/actions", func(w http.ResponseWriter, r *http.Request) {
		uid, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		r.Body = http.MaxBytesReader(w, r.Body, 4096)
		var req store.ActionRequest
		if err = httpx.DecodeJSON(r, &req); err != nil {
			httpx.WriteError(w, err)
			return
		}
		receipt, notify, err := st.ApplyAction(uid, req)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		if notify != 0 {
			if req.Action == "feed" {
				hub.NotifyCouple(notify, "cat_fed", map[string]any{"from_user_id": uid})
			} else {
				// The room is shared; send a quiet invalidation only. No balance
				// or receipt contents are exposed in the event stream.
				hub.NotifyCouple(notify, "room_inventory_changed", nil)
			}
		}
		httpx.WriteJSON(w, http.StatusOK, receipt)
	})
	mux.HandleFunc("GET /api/v1/actions/{id}", func(w http.ResponseWriter, r *http.Request) {
		uid, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		receipt, err := st.GetActionReceipt(uid, r.PathValue("id"))
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, receipt)
	})
}
