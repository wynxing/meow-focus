package store

import (
	"errors"
	"fmt"
	"testing"
	"time"
)

func TestMemoryPurchaseGuards(t *testing.T)   { testPurchaseGuards(t, NewMemoryStore()) }
func TestPostgresPurchaseGuards(t *testing.T) { testPurchaseGuards(t, openTestPostgresStore(t)) }
func testPurchaseGuards(t *testing.T, st Store) {
	t.Helper()
	user, err := st.LoginOrCreateUser(fmt.Sprintf("shop_guard_%d", time.Now().UnixNano()))
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err := st.AdoptAndCreateCouple(user.ID, "团子", "orange"); err != nil {
		t.Fatal(err)
	}
	maxInt := int(^uint(0) >> 1)
	if _, _, err := st.BuyShopItem(user.ID, "staple_basic", maxInt); !errors.Is(err, ErrInsufficientCoins) {
		t.Fatalf("overflowing quantity must be rejected: %v", err)
	}
	before, err := st.GetUser(user.ID)
	if err != nil || before.Coins != 0 {
		t.Fatalf("oversized purchase changed balance: %+v err=%v", before, err)
	}
	inv, err := st.ListInventory(user.ID)
	if err != nil {
		t.Fatal(err)
	}
	for _, item := range inv {
		if item.ItemID == "staple_basic" && item.Quantity != 2 {
			t.Fatalf("oversized purchase changed inventory: %+v", item)
		}
	}
	started, err := st.StartFocus(user.ID, "学习", "countdown", 120)
	if err != nil {
		t.Fatal(err)
	}
	if _, _, _, err := st.FinishFocus(user.ID, started.ID, started.StartedAt.Add(120*time.Minute)); err != nil {
		t.Fatal(err)
	}
	// Unique goods always normalize quantities to one.
	paid, entry, err := st.BuyShopItem(user.ID, "toy_feather", maxInt)
	if err != nil || paid.Coins != 0 || entry.Quantity != 1 {
		t.Fatalf("unique purchase: user=%+v entry=%+v err=%v", paid, entry, err)
	}
	if _, _, err := st.BuyShopItem(user.ID, "toy_feather", 1); !errors.Is(err, ErrAlreadyOwned) {
		t.Fatalf("duplicate unique purchase must return already-owned even with zero balance: %v", err)
	}
}
