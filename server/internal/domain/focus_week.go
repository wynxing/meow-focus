package domain

import (
	"time"
	_ "time/tzdata"
)

const FocusWeekDays = 7

// FocusDay summarizes completed, positive-duration sessions credited on a requested
// calendar day. It is intentionally independent of the mutable daily counters.
type FocusDay struct {
	Date             string `json:"date"`
	Minutes          int    `json:"minutes"`
	Sessions         int    `json:"sessions"`
	Coins            int    `json:"coins"`
	DualSyncSessions int    `json:"dual_sync_sessions"`
}

type FocusWeek struct {
	Timezone string     `json:"timezone"`
	Days     []FocusDay `json:"days"`
	location *time.Location
}

// NewFocusWeek returns seven chronological buckets (today and six preceding
// UTC days), including empty days, plus the inclusive start time.
func NewFocusWeek(now time.Time) (FocusWeek, time.Time) {
	return NewFocusWeekIn(now, time.UTC)
}

// NewFocusWeekIn labels seven actual calendar days in the requested zone.
// Step calendar labels in UTC so a 23/25-hour DST day (or a historical
// skipped date) cannot make a date duplicate or disappear from the report.
func NewFocusWeekIn(now time.Time, location *time.Location) (FocusWeek, time.Time) {
	if location == nil {
		location = time.UTC
	}
	local := now.In(location)
	todayLabel := time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, time.UTC)
	firstLabel := todayLabel.AddDate(0, 0, -(FocusWeekDays - 1))
	week := FocusWeek{Timezone: location.String(), Days: make([]FocusDay, FocusWeekDays), location: location}
	for i := range week.Days {
		week.Days[i].Date = firstLabel.AddDate(0, 0, i).Format("2006-01-02")
	}
	start := time.Date(firstLabel.Year(), firstLabel.Month(), firstLabel.Day(), 0, 0, 0, 0, location)
	return week, start
}

// Add credits a settled session to its completion day. Running/aborted sessions,
// empty attempts and future completions must not affect a report.
func (w *FocusWeek) Add(session FocusSession, now time.Time) {
	if session.Status != "completed" || session.EndedAt == nil || session.EndedAt.After(now) || session.ActualMinutes <= 0 {
		return
	}
	location := w.location
	if location == nil {
		location = time.UTC
	}
	date := session.EndedAt.In(location).Format("2006-01-02")
	for i := range w.Days {
		day := &w.Days[i]
		if day.Date != date {
			continue
		}
		day.Minutes += session.ActualMinutes
		day.Sessions++
		day.Coins += session.CoinsEarned
		if session.IsDualSync {
			day.DualSyncSessions++
		}
		return
	}
}
