package domain

import "time"

const FocusWeekDays = 7

// FocusDay summarizes completed, positive-duration sessions credited on a UTC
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
}

// NewFocusWeek returns seven chronological buckets (today and six preceding
// UTC days), including empty days, plus the inclusive start time.
func NewFocusWeek(now time.Time) (FocusWeek, time.Time) {
	utc := now.UTC()
	today := time.Date(utc.Year(), utc.Month(), utc.Day(), 0, 0, 0, 0, time.UTC)
	start := today.AddDate(0, 0, -(FocusWeekDays - 1))
	week := FocusWeek{Timezone: "UTC", Days: make([]FocusDay, FocusWeekDays)}
	for i := range week.Days {
		week.Days[i].Date = start.AddDate(0, 0, i).Format("2006-01-02")
	}
	return week, start
}

// Add credits a settled session to its completion day. Running/aborted sessions,
// empty attempts and future completions must not affect a report.
func (w *FocusWeek) Add(session FocusSession, now time.Time) {
	if session.Status != "completed" || session.EndedAt == nil || session.EndedAt.After(now) || session.ActualMinutes <= 0 {
		return
	}
	date := session.EndedAt.UTC().Format("2006-01-02")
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
