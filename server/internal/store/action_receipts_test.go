package store

import (
	"errors"
	"fmt"
	"testing"
	"time"
)

func TestMemoryActionReceipts(t *testing.T)   { testActionReceipts(t, NewMemoryStore()) }
func TestPostgresActionReceipts(t *testing.T) { testActionReceipts(t, openTestPostgresStore(t)) }
func testActionReceipts(t *testing.T, st Store) {
	t.Helper()
	suffix := fmt.Sprintf("%d", time.Now().UnixNano())
	a, err := st.LoginOrCreateUser("action_a_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	b, err := st.LoginOrCreateUser("action_b_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	_, cat, err := st.AdoptAndCreateCouple(a.ID, "小猫", "orange")
	if err != nil {
		t.Fatal(err)
	}
	buy := ActionRequest{RequestID: "buy-action-key-0001", Action: "buy", CatID: cat.ID, ItemID: "staple_basic", Quantity: 1}
	rejected, _, err := st.ApplyAction(a.ID, buy)
	if err != nil || rejected.Outcome != "insufficient_coins" {
		t.Fatalf("initial rejection %+v %v", rejected, err)
	}
	sess, err := st.StartFocus(a.ID, "学习", "countdown", 60)
	if err != nil {
		t.Fatal(err)
	}
	_, before, _, err := st.FinishFocus(a.ID, sess.ID, sess.StartedAt.Add(time.Hour))
	if err != nil {
		t.Fatal(err)
	}
	if retry, _, err := st.ApplyAction(a.ID, buy); err != nil || retry != rejected {
		t.Fatalf("failure transformed after earning coins: %+v %v", retry, err)
	}
	buy.RequestID = "buy-action-key-0002"
	quantity := func() int {
		inv, err := st.ListInventory(a.ID)
		if err != nil {
			t.Fatal(err)
		}
		for _, i := range inv {
			if i.ItemID == "staple_basic" {
				return i.Quantity
			}
		}
		return 0
	}
	oldQty := quantity()
	type result struct {
		receipt ActionReceipt
		notify  int64
		err     error
	}
	race := func(req ActionRequest) (result, result) {
		gate := make(chan struct{})
		out := make(chan result, 2)
		for i := 0; i < 2; i++ {
			go func() { <-gate; r, n, e := st.ApplyAction(a.ID, req); out <- result{r, n, e} }()
		}
		close(gate)
		return <-out, <-out
	}
	x, y := race(buy)
	if x.err != nil || y.err != nil || x.receipt != y.receipt || x.receipt.Outcome != "applied" {
		t.Fatalf("buy duplicate %+v %+v", x, y)
	}
	u, err := st.GetUser(a.ID)
	if err != nil || u.Coins != before.Coins-20 || quantity() != oldQty+1 {
		t.Fatalf("duplicate debit: %+v err %v inventory %d", u, err, quantity())
	}
	if r, err := st.GetActionReceipt(a.ID, buy.RequestID); err != nil || r != x.receipt {
		t.Fatalf("receipt after lost response %+v %v", r, err)
	}
	if _, err := st.GetActionReceipt(b.ID, buy.RequestID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("cross-account receipt %v", err)
	}
	changed := buy
	changed.Quantity = 2
	if _, _, err := st.ApplyAction(a.ID, changed); !errors.Is(err, ErrInvalidInput) {
		t.Fatalf("changed payload %v", err)
	}
	if _, ok := st.(*PostgresStore); ok {
		// A new store/connection pool observes the original committed receipt.
		other := openTestPostgresStore(t)
		r, err := other.GetActionReceipt(a.ID, buy.RequestID)
		if err != nil || r != x.receipt {
			t.Fatalf("new pool receipt %+v %v", r, err)
		}
	}
	buy.RequestID = "buy-action-key-0003"
	if r, _, err := st.ApplyAction(a.ID, buy); err != nil || r.Outcome != "applied" || quantity() != oldQty+2 {
		t.Fatalf("intentional second purchase %+v %v", r, err)
	}
	feed := ActionRequest{RequestID: "feed-action-key-001", Action: "feed", CatID: cat.ID, ItemID: "staple_basic", Note: "加油"}
	qtyBefore := quantity()
	x, y = race(feed)
	if x.err != nil || y.err != nil || x.receipt != y.receipt || x.receipt.Outcome != "applied" || x.receipt.ActualExp <= 0 || ((x.notify == 0) == (y.notify == 0)) || quantity() != qtyBefore-1 {
		t.Fatalf("duplicate feed %+v %+v qty %d", x, y, quantity())
	}
	after, err := st.GetUser(a.ID)
	if err != nil || after.DailyFeedCount != 1 {
		t.Fatalf("duplicate daily feed count %+v %v", after, err)
	}
	feed.RequestID = "feed-action-key-002"
	feed.CatID++
	if r, n, err := st.ApplyAction(a.ID, feed); err != nil || r.Outcome != "cat_changed" || n != 0 || quantity() != qtyBefore-1 {
		t.Fatalf("wrong cat %+v %d %v", r, n, err)
	}
}
