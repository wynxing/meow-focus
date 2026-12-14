package cat

import (
	"errors"
	"net/http"

	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func RegisterRoutes(mux *http.ServeMux, st store.Store, hub *realtime.Hub) {
	mux.HandleFunc("GET /api/v1/cat", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		c, err := st.GetCatByUser(userID)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, map[string]any{"cat": c})
	})

	mux.HandleFunc("POST /api/v1/cat/feed", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		var req struct {
			ItemID string `json:"item_id"`
			Note   string `json:"note"`
		}
		if err := httpx.DecodeJSON(r, &req); err != nil {
			httpx.WriteError(w, err)
			return
		}
		res, err := st.FeedCat(userID, req.ItemID, req.Note)
		if err != nil {
			if errors.Is(err, store.ErrCatAlreadyFull) {
				httpx.WriteJSON(w, http.StatusConflict, res)
				return
			}
			httpx.WriteError(w, err)
			return
		}
		hub.NotifyCouple(res.Cat.CoupleID, "cat_fed", map[string]any{
			"cat": res.Cat,
			"log": res.Log,
		})
		httpx.WriteJSON(w, http.StatusOK, res)
	})

	mux.HandleFunc("POST /api/v1/cat/pet", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		res, err := st.PetCat(userID)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, res)
	})

	mux.HandleFunc("POST /api/v1/cat/nudge", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		coupleID, err := st.NudgePartner(userID)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		hub.NotifyCouple(coupleID, "cat_nudge", map[string]any{"from_user_id": userID})
		httpx.WriteJSON(w, http.StatusOK, map[string]string{"status": "nudged"})
	})

	mux.HandleFunc("POST /api/v1/cat/vacation", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		var req struct {
			Enable bool `json:"enable"`
		}
		if err := httpx.DecodeJSON(r, &req); err != nil {
			httpx.WriteError(w, err)
			return
		}
		c, err := st.ToggleVacation(userID, req.Enable)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		httpx.WriteJSON(w, http.StatusOK, map[string]any{"cat": c})
	})
}
