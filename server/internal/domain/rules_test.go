package domain

import (
	"testing"
	"time"
)

func TestStageForLevel(t *testing.T) {
	cases := []struct {
		level int
		want  int
	}{
		{1, 1},
		{5, 1},
		{6, 2},
		{15, 2},
		{16, 3},
		{30, 3},
		{31, 4},
	}
	for _, tc := range cases {
		if got := StageForLevel(tc.level); got != tc.want {
			t.Fatalf("StageForLevel(%d) = %d, want %d", tc.level, got, tc.want)
		}
	}
}

func TestApplyFeedWithMoodBonusAndFullGuard(t *testing.T) {
	now := time.Now().UTC()
	cat := &Cat{
		Level:        1,
		Satiety:      80,
		Mood:         80,
		NextLevelExp: ExpRequiredForNextLevel(1),
	}

	applied, exp := ApplyFeed(cat, 20, 25, 0, now)
	if !applied {
		t.Fatal("expected feed to be applied")
	}
	if exp != 30 {
		t.Fatalf("expected +20%% mood bonus (30 exp), got %d", exp)
	}
	if cat.Level != 2 || cat.Satiety != MaxSatiety {
		t.Fatalf("unexpected level=%d satiety=%d", cat.Level, cat.Satiety)
	}

	appliedAgain, _ := ApplyFeed(cat, 20, 10, 0, now)
	if appliedAgain {
		t.Fatal("expected feed on full cat to be rejected")
	}
}

func TestCalculateFocusRewardsDualSyncAndDailyCap(t *testing.T) {
	coins, drain, counted := CalculateFocusRewards(25, true, 0)
	if coins != 37 || drain != 12 || counted != 25 {
		t.Fatalf("unexpected dual-sync rewards: coins=%d drain=%d counted=%d", coins, drain, counted)
	}

	coins2, drain2, counted2 := CalculateFocusRewards(25, false, 470)
	if coins2 != 10 || drain2 != 12 || counted2 != 10 {
		t.Fatalf("unexpected capped rewards: coins=%d drain=%d counted=%d", coins2, drain2, counted2)
	}
}

func TestApplyNaturalDecayAndVacation(t *testing.T) {
	base := time.Date(2026, 12, 14, 0, 0, 0, 0, time.UTC)
	cat := &Cat{
		Satiety:          5,
		Mood:             50,
		LastHungerTickAt: base,
	}

	if !ApplyNaturalDecay(cat, base.Add(3*time.Hour)) {
		t.Fatal("expected natural decay to apply")
	}
	if cat.Satiety != 0 || cat.Mood != 45 || cat.VisualStatus != "hiding_box" {
		t.Fatalf("unexpected cat after decay: %+v", cat)
	}

	until := base.Add(48 * time.Hour)
	cat.VacationModeUntil = &until
	if ApplyNaturalDecay(cat, base.Add(6*time.Hour)) {
		t.Fatal("expected vacation mode to pause decay")
	}
}
