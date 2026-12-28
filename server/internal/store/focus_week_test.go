package store

import (
	"errors"
	"fmt"
	"testing"
	"time"
)

func TestMemoryFocusWeek(t *testing.T) {
	testFocusWeek(t, NewMemoryStore())
}

func TestPostgresFocusWeek(t *testing.T) {
	testFocusWeek(t, openTestPostgresStore(t))
}

func testFocusWeek(t *testing.T, st Store) {
	t.Helper()
	owner, err := st.LoginOrCreateUser(fmt.Sprintf("week_owner_%d", time.Now().UnixNano()))
	if err != nil {
		t.Fatal(err)
	}
	other, err := st.LoginOrCreateUser(fmt.Sprintf("week_other_%d", time.Now().UnixNano()))
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now().UTC()
	empty, err := st.GetFocusWeek(owner.ID, now)
	if err != nil || len(empty.Days) != 7 || empty.Days[6].Sessions != 0 {
		t.Fatalf("empty report: %+v err=%v", empty, err)
	}
	if _, err := st.GetFocusWeek(-1, now); !errors.Is(err, ErrNotFound) {
		t.Fatalf("missing user: %v", err)
	}
	finish := func(uid int64, mins int) time.Time {
		t.Helper()
		started, err := st.StartFocus(uid, "学习", "countdown", 25)
		if err != nil {
			t.Fatal(err)
		}
		end := started.StartedAt.Add(time.Duration(mins) * time.Minute)
		if _, _, _, err := st.FinishFocus(uid, started.ID, end); err != nil {
			t.Fatal(err)
		}
		return end
	}
	ownEnd := finish(owner.ID, 25)
	otherEnd := finish(other.ID, 45)
	_ = finish(owner.ID, 0)
	aborted, err := st.StartFocus(owner.ID, "学习", "countdown", 25)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := st.AbortFocus(owner.ID, aborted.ID); err != nil {
		t.Fatal(err)
	}
	if _, err := st.StartFocus(owner.ID, "学习", "countdown", 25); err != nil {
		t.Fatal(err)
	}
	week, err := st.GetFocusWeek(owner.ID, otherEnd)
	if err != nil {
		t.Fatal(err)
	}
	if len(week.Days) != 7 || week.Timezone != "UTC" {
		t.Fatalf("week: %+v", week)
	}
	for _, day := range week.Days {
		if day.Date == ownEnd.UTC().Format("2006-01-02") {
			if day.Minutes != 25 || day.Sessions != 1 || day.Coins != 25 || day.DualSyncSessions != 0 {
				t.Fatalf("owner day: %+v", day)
			}
		} else if day.Minutes != 0 || day.Sessions != 0 || day.Coins != 0 || day.DualSyncSessions != 0 {
			t.Fatalf("unexpected history: %+v", day)
		}
	}
	zone, err := time.LoadLocation("Asia/Shanghai")
	if err != nil {
		t.Fatal(err)
	}
	local, err := st.GetFocusWeekIn(owner.ID, otherEnd, zone)
	if err != nil {
		t.Fatal(err)
	}
	if local.Timezone != "Asia/Shanghai" || local.Days[6].Date != otherEnd.In(zone).Format("2006-01-02") {
		t.Fatalf("local report %+v", local)
	}
	for _, day := range local.Days {
		if day.Date == ownEnd.In(zone).Format("2006-01-02") {
			if day.Sessions != 1 || day.Minutes != 25 {
				t.Fatalf("local own day %+v", day)
			}
		} else if day.Sessions != 0 {
			t.Fatalf("leaked history %+v", day)
		}
	}

	future, err := st.GetFocusWeek(owner.ID, otherEnd.AddDate(0, 0, 7))
	if err != nil {
		t.Fatal(err)
	}
	for _, day := range future.Days {
		if day.Sessions != 0 {
			t.Fatalf("expired history: %+v", day)
		}
	}
	before, err := st.GetFocusWeek(owner.ID, ownEnd.Add(-time.Second))
	if err != nil {
		t.Fatal(err)
	}
	for _, day := range before.Days {
		if day.Sessions != 0 {
			t.Fatalf("future history: %+v", day)
		}
	}
}
