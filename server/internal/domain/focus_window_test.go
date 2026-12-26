package domain

import (
	"testing"
	"time"
)

func TestEffectiveFocusWindowCapsDelayedSettlement(t *testing.T) {
	start := time.Date(2026, 12, 25, 12, 0, 0, 0, time.UTC)
	session := FocusSession{StartedAt: start, Status: "running", Mode: "countdown", TargetMinutes: 15}
	for _, tc := range []struct{ elapsed, expected int }{{-1, 0}, {0, 0}, {7, 7}, {15, 15}, {120, 15}, {250, 15}} {
		if got := EffectiveFocusMinutes(session, start.Add(time.Duration(tc.elapsed)*time.Minute)); got != tc.expected {
			t.Errorf("elapsed %d: got %d want %d", tc.elapsed, got, tc.expected)
		}
	}
	session.Mode = "stopwatch"
	if got := EffectiveFocusMinutes(session, start.Add(150*time.Minute)); got != 120 {
		t.Fatalf("stopwatch cap: %d", got)
	}
}

func TestEffectiveFocusOverlapExcludesStaleRunningWindow(t *testing.T) {
	start := time.Date(2026, 12, 25, 12, 0, 0, 0, time.UTC)
	late := start.Add(90 * time.Minute)
	a := FocusSession{StartedAt: start, Status: "completed", Mode: "countdown", TargetMinutes: 15, EndedAt: &late}
	b := FocusSession{StartedAt: start.Add(30 * time.Minute), Status: "running", Mode: "countdown", TargetMinutes: 25}
	if HasEffectiveFocusOverlap(a, b, late) {
		t.Fatal("settlement delay created imaginary overlap")
	}
	a.Status = "running"
	a.EndedAt = nil
	if HasEffectiveFocusOverlap(a, b, late) {
		t.Fatal("stale running countdown created imaginary overlap")
	}
	b.StartedAt = start.Add(5 * time.Minute)
	if !HasEffectiveFocusOverlap(a, b, late) {
		t.Fatal("exactly ten minutes of genuine overlap should qualify")
	}
	b.StartedAt = b.StartedAt.Add(time.Second)
	if HasEffectiveFocusOverlap(a, b, late) {
		t.Fatal("less than ten minutes should not qualify")
	}
	b.StartedAt = start
	b.Status = "aborted"
	if HasEffectiveFocusOverlap(a, b, late) {
		t.Fatal("aborted focus must not qualify")
	}
	b.Status = "completed"
	early := start.Add(9 * time.Minute)
	b.EndedAt = &early
	if HasEffectiveFocusOverlap(a, b, late) {
		t.Fatal("actual early settlement must cap overlap")
	}
}
