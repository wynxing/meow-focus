package store

import (
	"context"
	"errors"
	"fmt"
	"os"
	"sync"
	"testing"
	"time"
)

func openTestPostgresStore(t *testing.T) *PostgresStore {
	t.Helper()
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL not set; skipping PostgreSQL integration tests")
	}
	ctx := context.Background()
	ps, err := NewPostgresStore(ctx, dsn)
	if err != nil {
		t.Fatalf("NewPostgresStore failed: %v", err)
	}
	t.Cleanup(func() {
		_ = ps.Close()
	})
	return ps
}

func TestPostgresPersistenceAcrossRestartAndConcurrentFeed(t *testing.T) {
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL not set; skipping PostgreSQL integration tests")
	}

	ps1 := openTestPostgresStore(t)
	suffix := fmt.Sprintf("%d", time.Now().UnixNano())

	uA, err := ps1.LoginOrCreateUser("pg_userA_" + suffix)
	if err != nil {
		t.Fatalf("LoginOrCreateUser A: %v", err)
	}
	uB, err := ps1.LoginOrCreateUser("pg_userB_" + suffix)
	if err != nil {
		t.Fatalf("LoginOrCreateUser B: %v", err)
	}

	cp, _, err := ps1.AdoptAndCreateCouple(uA.ID, "奶糖", "calico")
	if err != nil {
		t.Fatalf("AdoptAndCreateCouple: %v", err)
	}
	if _, _, err := ps1.PairByInviteCode(uB.ID, cp.InviteCode); err != nil {
		t.Fatalf("PairByInviteCode: %v", err)
	}

	// Simulate dual-sync focus so both earn coins and drain cat satiety to 68 (80 - 12).
	sA, err := ps1.StartFocus(uA.ID, "学习", "countdown", 25)
	if err != nil {
		t.Fatalf("StartFocus A: %v", err)
	}
	sB, err := ps1.StartFocus(uB.ID, "阅读", "countdown", 25)
	if err != nil {
		t.Fatalf("StartFocus B: %v", err)
	}
	finishAt := sB.StartedAt.Add(25 * time.Minute)
	if _, _, _, err := ps1.FinishFocus(uA.ID, sA.ID, finishAt); err != nil {
		t.Fatalf("FinishFocus A: %v", err)
	}
	if _, uBAfter, _, err := ps1.FinishFocus(uB.ID, sB.ID, finishAt); err != nil {
		t.Fatalf("FinishFocus B: %v", err)
	} else if uBAfter.Coins != 37 { // 25 * 1.5 = 37
		t.Fatalf("expected dual-sync coins=37, got %d", uBAfter.Coins)
	}

	// Satiety is 56 (80 - 12 - 12). Buy 1 more basic food (total 3).
	// Feed once to reach 91 (remaining qty=2), then race two concurrent feeds:
	// first raises 91 -> 100, second sees 100 and refunds (remaining qty=1).
	if _, _, err := ps1.BuyShopItem(uB.ID, "staple_basic", 1); err != nil {
		t.Fatalf("BuyShopItem: %v", err)
	}
	if _, err := ps1.FeedCat(uA.ID, "staple_basic", "垫垫肚子"); err != nil {
		t.Fatalf("pre-feed FeedCat: %v", err)
	}

	var wg sync.WaitGroup
	var successCount, fullErrCount int
	var mu sync.Mutex
	for _, uid := range []int64{uA.ID, uB.ID} {
		wg.Add(1)
		go func(id int64) {
			defer wg.Done()
			res, err := ps1.FeedCat(id, "staple_basic", "一起加油")
			mu.Lock()
			defer mu.Unlock()
			if err == nil {
				successCount++
			} else if errors.Is(err, ErrCatAlreadyFull) && res.Refunded {
				fullErrCount++
			} else {
				t.Errorf("unexpected concurrent feed error for user %d: %v", id, err)
			}
		}(uid)
	}
	wg.Wait()
	if successCount != 1 || fullErrCount != 1 {
		t.Fatalf("expected 1 success and 1 refund error, got success=%d fullErr=%d", successCount, fullErrCount)
	}

	// Close ps1 and re-open a brand new PostgresStore to prove persistence across restarts.
	_ = ps1.Close()
	ps2, err := NewPostgresStore(context.Background(), dsn)
	if err != nil {
		t.Fatalf("re-open NewPostgresStore: %v", err)
	}
	defer ps2.Close()

	dash, err := ps2.GetCoupleDashboard(uA.ID)
	if err != nil {
		t.Fatalf("GetCoupleDashboard after restart: %v", err)
	}
	if dash.Cat.Satiety != 100 || dash.LatestFeed == nil || dash.LatestFeed.Note != "一起加油" {
		t.Fatalf("persisted dashboard mismatch: cat=%+v latestFeed=%+v", dash.Cat, dash.LatestFeed)
	}
	if dash.TotalDualSyncs != 2 {
		t.Fatalf("expected total_dual_syncs=2 after restart, got %d", dash.TotalDualSyncs)
	}
	inv, err := ps2.ListInventory(uA.ID)
	if err != nil {
		t.Fatalf("ListInventory after restart: %v", err)
	}
	if len(inv) == 0 || inv[0].Quantity != 1 {
		t.Fatalf("expected remaining staple_basic qty=1 after 2 feeds + 1 refund, got %+v", inv)
	}

	// Verify RequestUnbind -> CancelUnbind cycle restores active status.
	cpCooling, err := ps2.RequestUnbind(uA.ID, false)
	if err != nil || cpCooling.Status != "cooling" {
		t.Fatalf("RequestUnbind failed: cp=%+v err=%v", cpCooling, err)
	}
	cpCanceled, err := ps2.CancelUnbind(uB.ID)
	if err != nil || cpCanceled.Status != "active" || cpCanceled.UnbindRequestedBy != nil {
		t.Fatalf("CancelUnbind failed: cp=%+v err=%v", cpCanceled, err)
	}
}
