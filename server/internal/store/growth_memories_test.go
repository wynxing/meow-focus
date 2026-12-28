package store

import (
	"errors"
	"fmt"
	"testing"
	"time"
)

func TestMemoryCurrentHouseholdGrowthFacts(t *testing.T) {
	testCurrentHouseholdGrowthFacts(t, NewMemoryStore())
}
func TestPostgresCurrentHouseholdGrowthFacts(t *testing.T) {
	testCurrentHouseholdGrowthFacts(t, openTestPostgresStore(t))
}
func testCurrentHouseholdGrowthFacts(t *testing.T, st Store) {
	t.Helper()
	suffix := fmt.Sprintf("%d", time.Now().UnixNano())
	a, err := st.LoginOrCreateUser("growth_a_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	b, err := st.LoginOrCreateUser("growth_b_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	outsider, err := st.LoginOrCreateUser("growth_other_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	cp, cat, err := st.AdoptAndCreateCouple(a.ID, "奶糖", "calico")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err = st.PairByInviteCode(b.ID, cp.InviteCode); err != nil {
		t.Fatal(err)
	}
	feed, err := st.FeedCat(a.ID, "staple_basic", "一起加油")
	if err != nil {
		t.Fatal(err)
	}
	for _, uid := range []int64{a.ID, b.ID} {
		dash, err := st.GetCoupleDashboard(uid)
		if err != nil {
			t.Fatal(err)
		}
		if dash.Couple.ID != cp.ID || dash.Couple.Status != "active" || dash.Cat.ID != cat.ID || dash.Cat.Level != feed.Cat.Level || dash.Self.UserID != uid || dash.Partner == nil || len(dash.RecentFeeds) != 1 || dash.RecentFeeds[0].ID != feed.Log.ID || dash.RecentFeeds[0].CatID != cat.ID || dash.RecentFeeds[0].CoupleID != cp.ID {
			t.Fatalf("current scope facts %+v", dash)
		}
	}
	if _, err = st.GetCoupleDashboard(outsider.ID); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("outsider access: %v", err)
	}
	if _, err = st.RequestUnbind(a.ID, true); err != nil {
		t.Fatal(err)
	}
	for _, uid := range []int64{a.ID, b.ID} {
		if _, err = st.GetCoupleDashboard(uid); !errors.Is(err, ErrNotPaired) {
			t.Fatalf("archived household access: %v", err)
		}
	}
	cp2, cat2, err := st.AdoptAndCreateCouple(a.ID, "新猫", "orange")
	if err != nil {
		t.Fatal(err)
	}
	if cp2.ID == cp.ID || cat2.ID == cat.ID {
		t.Fatal("new household reused old identity")
	}
	dash, err := st.GetCoupleDashboard(a.ID)
	if err != nil {
		t.Fatal(err)
	}
	if dash.Cat.ID != cat2.ID || len(dash.RecentFeeds) != 0 || dash.TotalDualSyncs != 0 {
		t.Fatalf("archived records leaked to new household %+v", dash)
	}
}
