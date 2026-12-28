package domain

import (
	"testing"
	"time"
)

func TestFocusWeekBucketsAndFilters(t *testing.T) {
	// Local offset crosses a UTC day boundary; the report follows UTC.
	now := time.Date(2026, 12, 26, 1, 0, 0, 0, time.FixedZone("UTC+8", 8*60*60))
	week, start := NewFocusWeek(now)
	if len(week.Days) != 7 || week.Timezone != "UTC" || start.Format("2006-01-02") != "2026-12-19" || week.Days[6].Date != "2026-12-25" {
		t.Fatalf("incorrect range: %+v %s", week, start)
	}
	add := func(when time.Time, status string, minutes, coins int, dual bool) {
		week.Add(FocusSession{Status: status, EndedAt: &when, ActualMinutes: minutes, CoinsEarned: coins, IsDualSync: dual}, now)
	}
	add(start.Add(-time.Nanosecond), "completed", 20, 20, false)
	add(start, "completed", 15, 15, false)
	add(start.Add(6*time.Hour), "completed", 25, 37, true)
	add(now, "completed", 10, 0, false)
	add(now, "aborted", 30, 30, true)
	add(now, "running", 30, 30, true)
	add(now, "completed", 0, 0, false)
	add(now.Add(time.Nanosecond), "completed", 20, 20, false)
	week.Add(FocusSession{Status: "completed", ActualMinutes: 20}, now)
	if got := week.Days[0]; got.Minutes != 40 || got.Sessions != 2 || got.Coins != 52 || got.DualSyncSessions != 1 {
		t.Fatalf("first day: %+v", got)
	}
	for i := 1; i < 6; i++ {
		if week.Days[i].Minutes != 0 || week.Days[i].Sessions != 0 || week.Days[i].Coins != 0 || week.Days[i].DualSyncSessions != 0 {
			t.Fatalf("empty day: %+v", week.Days[i])
		}
	}
	if got := week.Days[6]; got.Minutes != 10 || got.Sessions != 1 || got.Coins != 0 || got.DualSyncSessions != 0 {
		t.Fatalf("last day: %+v", got)
	}
}

func TestFocusWeekLocalDateAndDST(t *testing.T) {
	shanghai, err := time.LoadLocation("Asia/Shanghai")
	if err != nil {
		t.Fatal(err)
	}
	now := time.Date(2026, 12, 26, 1, 0, 0, 0, shanghai)
	week, start := NewFocusWeekIn(now, shanghai)
	if week.Timezone != "Asia/Shanghai" || week.Days[6].Date != "2026-12-26" || !start.Equal(time.Date(2026, 12, 20, 0, 0, 0, 0, shanghai)) {
		t.Fatalf("local range %+v %s", week, start)
	}
	before := time.Date(2026, 12, 25, 15, 59, 0, 0, time.UTC)
	after := before.Add(2 * time.Minute)
	for _, ended := range []time.Time{before, after} {
		week.Add(FocusSession{Status: "completed", EndedAt: &ended, ActualMinutes: 10, CoinsEarned: 10}, now)
	}
	if week.Days[5].Sessions != 1 || week.Days[6].Sessions != 1 {
		t.Fatalf("Shanghai local date boundary: %+v", week)
	}
	ny, err := time.LoadLocation("America/New_York")
	if err != nil {
		t.Fatal(err)
	}
	// 2026 spring-forward day has 23 hours; both UTC instants map to
	// March 8, despite one being March 9 UTC.
	now = time.Date(2026, 3, 9, 1, 0, 0, 0, ny)
	week, start = NewFocusWeekIn(now, ny)
	if week.Days[6].Date != "2026-03-09" || week.Days[5].Date != "2026-03-08" || !start.Equal(time.Date(2026, 3, 3, 0, 0, 0, 0, ny)) {
		t.Fatalf("DST range %+v %s", week, start)
	}
	for _, ended := range []time.Time{time.Date(2026, 3, 8, 5, 1, 0, 0, time.UTC), time.Date(2026, 3, 9, 3, 59, 0, 0, time.UTC)} {
		week.Add(FocusSession{Status: "completed", EndedAt: &ended, ActualMinutes: 25, CoinsEarned: 25}, now)
	}
	if week.Days[5].Sessions != 2 || week.Days[6].Sessions != 0 {
		t.Fatalf("DST local date buckets %+v", week)
	}
}
