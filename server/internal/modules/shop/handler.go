package shop

import (
	"net/http"

	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func RegisterRoutes(mux *http.ServeMux, st store.Store, hub *realtime.Hub) {
	mux.HandleFunc("GET /api/v1/shop/items", func(w http.ResponseWriter, r *http.Request) {
		items, err := st.ListShopItems()
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		var inventory any = []any{}
		if userID, err := httpx.RequireUserID(r); err == nil {
			if inv, err := st.ListInventory(userID); err == nil {
				inventory = inv
			}
		}
		httpx.WriteJSON(w, http.StatusOK, map[string]any{
			"items":     items,
			"inventory": inventory,
		})
	})

	mux.HandleFunc("POST /api/v1/shop/buy", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		var req struct {
			ItemID   string `json:"item_id"`
			Quantity int    `json:"quantity"`
		}
		if err := httpx.DecodeJSON(r, &req); err != nil {
			httpx.WriteError(w, err)
			return
		}
		user, entry, err := st.BuyShopItem(userID, req.ItemID, req.Quantity)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		if entry.Category == "decor" || entry.Category == "toy" {
			hub.NotifyCouple(entry.CoupleID, "room_inventory_changed", nil)
		}
		httpx.WriteJSON(w, http.StatusOK, map[string]any{
			"user":      user,
			"inventory": entry,
		})
	})

	mux.HandleFunc("POST /api/v1/shop/decor/equip", func(w http.ResponseWriter, r *http.Request) {
		userID, err := httpx.RequireUserID(r)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		var req struct {
			ItemID   string `json:"item_id"`
			Equipped bool   `json:"equipped"`
		}
		if err := httpx.DecodeJSON(r, &req); err != nil {
			httpx.WriteError(w, err)
			return
		}
		entry, err := st.EquipDecor(userID, req.ItemID, req.Equipped)
		if err != nil {
			httpx.WriteError(w, err)
			return
		}
		hub.NotifyCouple(entry.CoupleID, "room_inventory_changed", nil)
		httpx.WriteJSON(w, http.StatusOK, map[string]any{"inventory": entry})
	})
}
