package couple

import (
	"net/http"

	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func RegisterRoutes(mux *http.ServeMux, st store.Store, hub *realtime.Hub) {
	mux.HandleFunc("POST /api/v1/couples/adopt", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		var req struct {
			CatName string `json:"cat_name"`
			Breed   string `json:"breed"`
		}
		if err := httpx.DecodeJSON(r, &req); err != nil {
			httpx.WriteError(w, err)
			return
		}
		cp, cat, err := st.AdoptAndCreateCouple(userID, req.CatName, req.Breed)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		httpx.WriteJSON(w, http.StatusCreated, map[string]any{"couple": cp, "cat": cat})
	})

	mux.HandleFunc("POST /api/v1/couples/pair", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		var req struct {
			InviteCode string `json:"invite_code"`
		}
		if err := httpx.DecodeJSON(r, &req); err != nil {
			httpx.WriteError(w, err)
			return
		}
		cp, cat, err := st.PairByInviteCode(userID, req.InviteCode)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		hub.NotifyCouple(cp.ID, "couple_paired", map[string]any{"couple_id": cp.ID})
		httpx.WriteJSON(w, http.StatusOK, map[string]any{"couple": cp, "cat": cat})
	})

	mux.HandleFunc("POST /api/v1/couples/unbind", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		var req struct {
			Immediate bool `json:"immediate"`
		}
		_ = httpx.DecodeJSON(r, &req)
		cp, err := st.RequestUnbind(userID, req.Immediate)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		evtType := "couple_unbind_updated"
		if cp.Status == "archived" {
			evtType = "couple_archived"
		}
		hub.NotifyCouple(cp.ID, evtType, map[string]any{"couple": cp})
		httpx.WriteJSON(w, http.StatusOK, map[string]any{"couple": cp})
	})

	mux.HandleFunc("POST /api/v1/couples/unbind/cancel", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		cp, err := st.CancelUnbind(userID)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		hub.NotifyCouple(cp.ID, "couple_unbind_updated", map[string]any{"couple": cp})
		httpx.WriteJSON(w, http.StatusOK, map[string]any{"couple": cp})
	})

	mux.HandleFunc("GET /api/v1/couples/dashboard", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		dash, err := st.GetCoupleDashboard(userID)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, dash)
	})
}
