package domain

import "time"

// EffectiveFocusEnd limits credited time to the requested countdown duration
// (or the server-wide cap for stopwatch mode). Reporting/settling a session
// late, for instance after an app is resumed, does not extend its active window.
func EffectiveFocusEnd(session FocusSession, asOf time.Time) time.Time {
	end := asOf
	if session.EndedAt != nil && session.EndedAt.Before(end) {
		end = *session.EndedAt
	}
	maxMinutes := MaxFocusMinutesOnce
	if session.Mode == "countdown" && session.TargetMinutes > 0 && session.TargetMinutes < maxMinutes {
		maxMinutes = session.TargetMinutes
	}
	deadline := session.StartedAt.Add(time.Duration(maxMinutes) * time.Minute)
	if deadline.Before(end) {
		end = deadline
	}
	if end.Before(session.StartedAt) {
		return session.StartedAt
	}
	return end
}

func EffectiveFocusMinutes(session FocusSession, asOf time.Time) int {
	return int(EffectiveFocusEnd(session, asOf).Sub(session.StartedAt) / time.Minute)
}

// HasEffectiveFocusOverlap compares bounded actual focus windows, not delayed
// network settlement timestamps. A canceled session never qualifies.
func HasEffectiveFocusOverlap(a, b FocusSession, asOf time.Time) bool {
	if a.Status == "aborted" || b.Status == "aborted" {
		return false
	}
	start := a.StartedAt
	if b.StartedAt.After(start) {
		start = b.StartedAt
	}
	end := EffectiveFocusEnd(a, asOf)
	if otherEnd := EffectiveFocusEnd(b, asOf); otherEnd.Before(end) {
		end = otherEnd
	}
	return end.Sub(start) >= time.Duration(DualSyncMinOverlap)*time.Minute
}
