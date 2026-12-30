package apphttp

import (
	"io"
	"log/slog"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func TestRoomInventoryQuietInvalidation(t *testing.T) {
	st := store.NewMemoryStore()
	u, err := st.LoginOrCreateUser("decor-owner")
	if err != nil {
		t.Fatal(err)
	}
	partner, err := st.LoginOrCreateUser("decor-partner")
	if err != nil {
		t.Fatal(err)
	}
	other, err := st.LoginOrCreateUser("decor-outsider")
	if err != nil {
		t.Fatal(err)
	}

	cp, cat, err := st.AdoptAndCreateCouple(u.ID, "猫猫", "orange")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err = st.PairByInviteCode(partner.ID, cp.InviteCode); err != nil {
		t.Fatal(err)
	}
	otherCP, _, err := st.AdoptAndCreateCouple(other.ID, "另一只猫", "calico")
	if err != nil {
		t.Fatal(err)
	}
	sess, err := st.StartFocus(u.ID, "学习", "countdown", 120)
	if err != nil {
		t.Fatal(err)
	}
	if _, _, _, err = st.FinishFocus(u.ID, sess.ID, sess.StartedAt.Add(120*time.Minute)); err != nil {
		t.Fatal(err)
	}

	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	hub := realtime.NewHub(logger)
	roomEvents := hub.Subscribe(cp.ID)
	outsiderEvents := hub.Subscribe(otherCP.ID)
	defer hub.Unsubscribe(cp.ID, roomEvents)
	defer hub.Unsubscribe(otherCP.ID, outsiderEvents)
	ts := httptest.NewServer(NewRouter(logger, st, hub, "test-secret"))
	defer ts.Close()
	type login struct {
		Token string `json:"token"`
	}
	a := mustPost[login](t, ts.URL+"/api/v1/auth/login", "", map[string]any{"nickname": "decor-owner"})
	b := mustPost[login](t, ts.URL+"/api/v1/auth/login", "", map[string]any{"nickname": "decor-partner"})

	nextEvent := func() {
		t.Helper()
		select {
		case evt := <-roomEvents:
			if evt.Type != "room_inventory_changed" || evt.CoupleID != cp.ID || len(evt.Data) != 0 {
				t.Fatalf("expected scoped quiet invalidation, got %+v", evt)
			}
		default:
			t.Fatal("missing quiet inventory invalidation")
		}
		select {
		case evt := <-outsiderEvents:
			t.Fatalf("unrelated couple received %+v", evt)
		default:
		}
	}

	buy := store.ActionRequest{
		RequestID: "room-furniture-buy-001",
		Action:    "buy",
		CatID:     cat.ID,
		ItemID:    "toy_feather",
		Quantity:  1,
	}
	first := mustPost[store.ActionReceipt](t, ts.URL+"/api/v1/actions", a.Token, buy)
	if first.Outcome != "applied" {
		t.Fatalf("buy outcome %+v", first)
	}
	nextEvent()
	replay := mustPost[store.ActionReceipt](t, ts.URL+"/api/v1/actions", a.Token, buy)
	if replay != first {
		t.Fatalf("replay changed receipt %+v", replay)
	}
	select {
	case evt := <-roomEvents:
		t.Fatalf("replay fired event %+v", evt)
	default:
	}

	// A partner can freely place/remove a shared decoration, without spending.
	_ = mustPost[map[string]any](t, ts.URL+"/api/v1/shop/decor/equip", b.Token, map[string]any{
		"item_id": "toy_feather", "equipped": false,
	})
	nextEvent()
	after, err := st.ListInventory(u.ID)
	if err != nil {
		t.Fatal(err)
	}
	found := false
	for _, entry := range after {
		if entry.ItemID == "toy_feather" {
			found = true
			if entry.IsEquipped || entry.Quantity != 1 {
				t.Fatalf("unexpected inventory %+v", entry)
			}
		}
	}
	if !found {
		t.Fatal("shared toy is missing")
	}
}
