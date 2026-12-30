package store

import (
	"fmt"
	"testing"
	"time"
)

func TestMemoryRoomSharedPurchase(t *testing.T) {
	testRoomSharedPurchase(t, NewMemoryStore())
}

func TestPostgresRoomSharedPurchase(t *testing.T) {
	testRoomSharedPurchase(t, openTestPostgresStore(t))
}

func testRoomSharedPurchase(t *testing.T, st Store) {
	t.Helper()
	suffix := fmt.Sprintf("%d", time.Now().UnixNano())
	a, err := st.LoginOrCreateUser("room_a_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	b, err := st.LoginOrCreateUser("room_b_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	cp, cat, err := st.AdoptAndCreateCouple(a.ID, "猫", "orange")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err = st.PairByInviteCode(b.ID, cp.InviteCode); err != nil {
		t.Fatal(err)
	}

	balanceBefore := 0
	for _, uid := range []int64{a.ID, b.ID} {
		sess, err := st.StartFocus(uid, "学习", "countdown", 120)
		if err != nil {
			t.Fatal(err)
		}
		_, earned, _, err := st.FinishFocus(uid, sess.ID, sess.StartedAt.Add(120*time.Minute))
		if err != nil {
			t.Fatal(err)
		}
		if earned.Coins < 120 {
			t.Fatalf("fixture must afford toy, got %d", earned.Coins)
		}
		balanceBefore += earned.Coins
	}

	type attempt struct {
		outcome ActionReceipt
		notify  int64
		err     error
	}
	out := make(chan attempt, 2)
	gate := make(chan struct{})
	for i, uid := range []int64{a.ID, b.ID} {
		go func(i int, uid int64) {
			<-gate
			result, notify, err := st.ApplyAction(uid, ActionRequest{
				RequestID: fmt.Sprintf("room-purchase-action-%03d", i),
				Action:    "buy", CatID: cat.ID, ItemID: "toy_feather", Quantity: 1,
			})
			out <- attempt{result, notify, err}
		}(i, uid)
	}
	close(gate)
	applied, owned := 0, 0
	for range 2 {
		r := <-out
		if r.err != nil {
			t.Fatal(r.err)
		}
		switch r.outcome.Outcome {
		case "applied":
			applied++
			if r.notify != cp.ID {
				t.Fatalf("notified wrong household %d", r.notify)
			}
		case "already_owned":
			owned++
			if r.notify != 0 {
				t.Fatalf("duplicate notified household %d", r.notify)
			}
		default:
			t.Fatalf("unexpected outcome %+v", r)
		}
	}
	if applied != 1 || owned != 1 {
		t.Fatalf("applied=%d already owned=%d", applied, owned)
	}

	// One global inventory entry for the pair, not a second paid copy.
	for _, uid := range []int64{a.ID, b.ID} {
		inv, err := st.ListInventory(uid)
		if err != nil {
			t.Fatal(err)
		}
		found := false
		for _, entry := range inv {
			if entry.ItemID == "toy_feather" {
				found = true
				if entry.Quantity != 1 || !entry.IsEquipped {
					t.Fatalf("bad shared inventory %+v", entry)
				}
			}
		}
		if !found {
			t.Fatalf("user %d cannot see toy", uid)
		}
	}
	// Either co-owner can remove it or put it back; no extra coins.
	if _, err := st.EquipDecor(b.ID, "toy_feather", false); err != nil {
		t.Fatal(err)
	}
	if _, err := st.EquipDecor(a.ID, "toy_feather", true); err != nil {
		t.Fatal(err)
	}
	balanceAfter := 0
	for _, uid := range []int64{a.ID, b.ID} {
		u, err := st.GetUser(uid)
		if err != nil {
			t.Fatal(err)
		}
		balanceAfter += u.Coins
	}
	if balanceAfter != balanceBefore-120 {
		t.Fatalf("duplicate debit, balance %d → %d", balanceBefore, balanceAfter)
	}
}
