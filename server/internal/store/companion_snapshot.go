package store

import (
	"context"
	"database/sql"
	"errors"
	"time"

	"github.com/wynxing/meow-focus/server/internal/domain"
)

// CompanionSnapshot is a deliberately closed, read-only display contract.
// Never serialize the household's identifiers, raw cat statistics, nicknames,
// focus tags, rewards, notes or the partner's focus activity.
type CompanionSnapshot struct {
	Schema          int    `json:"schema"`
	Breed           string `json:"breed"`
	Vibe            string `json:"vibe"`
	ObservedAtMS    int64  `json:"observed_at_ms"`
	FocusDeadlineMS *int64 `json:"focus_deadline_ms,omitempty"`
}

// The scope stays on the server. A handler must revalidate the current
// household before writing a response; do not marshal this observation.
type CompanionObservation struct {
	CoupleID int64             `json:"-"`
	Display  CompanionSnapshot `json:"-"`
}

type companionRun struct {
	CoupleID      int64
	Recoverable   bool
	Mode          string
	TargetMinutes int
	StartedAt     time.Time
	Ended         bool
}

func companionProjection(coupleID int64, cat domain.Cat, run *companionRun, now time.Time) (CompanionObservation, error) {
	observed := now.UTC().UnixMilli()
	if coupleID <= 0 || observed <= 0 ||
		cat.Satiety < 0 || cat.Satiety > domain.MaxSatiety ||
		cat.Mood < 0 || cat.Mood > domain.MaxMood {
		return CompanionObservation{}, ErrNotPaired
	}
	if _, valid := domain.ValidBreeds[cat.Breed]; !valid {
		return CompanionObservation{}, ErrNotPaired
	}
	switch cat.VisualStatus {
	case "energetic", "peckish", "hungry_alert", "hiding_box":
	default:
		return CompanionObservation{}, ErrNotPaired
	}
	// Project only the authoritative stored cat state. Do not trigger the
	// natural decay job, reset daily counters, or change rewards on a poll.
	// The server hunger ticker maintains that state independently.
	vibe := "resting"
	if cat.Satiety <= 20 || cat.VisualStatus == "hungry_alert" || cat.VisualStatus == "hiding_box" {
		vibe = "needsCare"
	} else if cat.Mood >= 90 {
		vibe = "playful"
	}
	out := CompanionObservation{CoupleID: coupleID, Display: CompanionSnapshot{
		Schema: 1, Breed: cat.Breed, Vibe: vibe, ObservedAtMS: observed,
	}}
	// A persisted, recoverable countdown owned by this account and this
	// household is the only source of a deadline. Never reset the deadline
	// relative to polling time. An overdue running row stays overdue until
	// the original App confirms settlement or cancellation.
	if run != nil && run.CoupleID == coupleID && run.Recoverable &&
		run.Mode == "countdown" && run.TargetMinutes >= 10 &&
		run.TargetMinutes <= domain.MaxFocusMinutesOnce &&
		!run.Ended && run.StartedAt.UnixMilli() > 0 && !run.StartedAt.After(now) {
		deadline := run.StartedAt.Add(time.Duration(run.TargetMinutes) * time.Minute).UnixMilli()
		if deadline > 0 && deadline <= observed+int64(domain.MaxFocusMinutesOnce)*time.Minute.Milliseconds() {
			out.Display.FocusDeadlineMS = &deadline
		}
	}
	return out, nil
}

// ObserveCompanion never calls GetCoupleDashboard or GetUser, which can
// mutate hunger/daily state and expose much more information.
func (m *MemoryStore) ObserveCompanion(ctx context.Context, uid int64, now time.Time) (CompanionObservation, error) {
	if err := ctx.Err(); err != nil {
		return CompanionObservation{}, err
	}
	m.mu.RLock()
	defer m.mu.RUnlock()
	if err := ctx.Err(); err != nil {
		return CompanionObservation{}, err
	}
	cp, cat, err := m.activeCoupleLocked(uid)
	if err != nil {
		return CompanionObservation{}, err
	}
	if cat == nil || !goalMember(*cp, uid) || cat.CoupleID != cp.ID ||
		m.users[cp.UserAID] == nil || m.users[*cp.UserBID] == nil ||
		m.userCouple[cp.UserAID] != cp.ID || m.userCouple[*cp.UserBID] != cp.ID {
		return CompanionObservation{}, ErrNotPaired
	}
	var run *companionRun
	for _, row := range m.focusSessions {
		if row.UserID != uid || row.Status != "running" {
			continue
		}
		if run != nil {
			// Ambiguous/corrupt rows must not become a timer.
			run = nil
			break
		}
		run = &companionRun{Recoverable: row.Recoverable, Mode: row.Mode,
			TargetMinutes: row.TargetMinutes, StartedAt: row.StartedAt, Ended: row.EndedAt != nil}
		if row.CoupleID != nil {
			run.CoupleID = *row.CoupleID
		}
	}
	return companionProjection(cp.ID, *cat, run, now)
}

// Postgres uses one MVCC statement snapshot: membership, cat and the user's
// own running row are mutually consistent, with no row locks or writes.
// LEFT JOIN preserves unpaired/corrupt evidence as unavailable. LIMIT 2 makes
// duplicate non-archived households (or running rows) fail closed.
// No private text or other user's focus data is selected.
func (p *PostgresStore) ObserveCompanion(ctx context.Context, uid int64, now time.Time) (CompanionObservation, error) {
	rows, err := p.db.QueryContext(ctx, `
		SELECT c.id, (c.status = 'active' AND c.user_b_id IS NOT NULL AND c.user_a_id <> c.user_b_id
		  AND NOT EXISTS (
		    SELECT 1 FROM couples c2 WHERE c2.id <> c.id AND c2.status <> 'archived'
		      AND (c2.user_a_id IN (c.user_a_id, c.user_b_id)
		        OR c2.user_b_id IN (c.user_a_id, c.user_b_id))
		  )) AS valid_scope,
		  cat.breed, cat.satiety, cat.mood, cat.visual_status,
		  f.couple_id, (f.client_request_id ~ '^[A-Za-z0-9_-]{16,64}$'),
		  f.mode, f.target_minutes, f.started_at, f.ended_at
		FROM couples c
		LEFT JOIN cats cat ON cat.couple_id = c.id
		LEFT JOIN focus_sessions f ON f.user_id = $1 AND f.status = 'running'
		WHERE c.status <> 'archived' AND (c.user_a_id = $1 OR c.user_b_id = $1)
		LIMIT 2`, uid)
	if err != nil {
		return CompanionObservation{}, err
	}
	defer rows.Close()
	if !rows.Next() {
		if err := rows.Err(); err != nil {
			return CompanionObservation{}, err
		}
		return CompanionObservation{}, ErrNotPaired
	}
	var cid int64
	var valid bool
	var breed, status, mode sql.NullString
	var satiety, mood, focusCouple, minutes sql.NullInt64
	var recoverable sql.NullBool
	var start, end sql.NullTime
	if err = rows.Scan(&cid, &valid, &breed, &satiety, &mood, &status,
		&focusCouple, &recoverable, &mode, &minutes, &start, &end); err != nil {
		return CompanionObservation{}, err
	}
	if rows.Next() {
		return CompanionObservation{}, ErrNotPaired
	}
	if err = rows.Err(); err != nil {
		return CompanionObservation{}, err
	}
	if !valid || !breed.Valid || !satiety.Valid || !mood.Valid || !status.Valid {
		return CompanionObservation{}, ErrNotPaired
	}
	var run *companionRun
	if focusCouple.Valid && recoverable.Valid && mode.Valid && minutes.Valid && start.Valid {
		run = &companionRun{CoupleID: focusCouple.Int64, Recoverable: recoverable.Bool,
			Mode: mode.String, TargetMinutes: int(minutes.Int64), StartedAt: start.Time, Ended: end.Valid}
	}
	return companionProjection(cid, domain.Cat{Breed: breed.String, Satiety: int(satiety.Int64),
		Mood: int(mood.Int64), VisualStatus: status.String}, run, now)
}

// A store error not explained by missing scope must never expose its text.
func IsCompanionUnavailable(err error) bool {
	return errors.Is(err, ErrNotPaired) || errors.Is(err, ErrNotFound)
}
