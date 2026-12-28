package store

import (
	"context"
	"database/sql"
	"time"

	"github.com/wynxing/meow-focus/server/internal/domain"
)

// GetFocusWeek exposes only the caller's completed sessions, including personal
// sessions from before or after pairing; it never exposes a partner's history.
func (m *MemoryStore) GetFocusWeek(userID int64, now time.Time) (domain.FocusWeek, error) {
	return m.GetFocusWeekIn(userID, now, time.UTC)
}
func (m *MemoryStore) GetFocusWeekIn(userID int64, now time.Time, location *time.Location) (domain.FocusWeek, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()

	if _, ok := m.users[userID]; !ok {
		return domain.FocusWeek{}, ErrNotFound
	}
	week, _ := domain.NewFocusWeekIn(now, location)
	for _, session := range m.focusSessions {
		if session.UserID == userID {
			week.Add(*session, now)
		}
	}
	return week, nil
}

func (p *PostgresStore) GetFocusWeek(userID int64, now time.Time) (domain.FocusWeek, error) {
	return p.GetFocusWeekIn(userID, now, time.UTC)
}
func (p *PostgresStore) GetFocusWeekIn(userID int64, now time.Time, location *time.Location) (domain.FocusWeek, error) {
	week, start := domain.NewFocusWeekIn(now, location)
	// On unusual zones with a repeated midnight, a one-day search margin
	// includes both occurrences. Add still checks the exact local date label.
	if location != nil && location != time.UTC {
		start = start.Add(-24 * time.Hour)
	}

	// One snapshot binds the requested user and their sessions, including the
	// empty history case; filter recent completed records at the database.
	rows, err := p.db.QueryContext(context.Background(), `
        SELECT f.ended_at, f.actual_minutes, f.coins_earned, f.is_dual_sync
        FROM users u
        LEFT JOIN focus_sessions f ON f.user_id = u.id
            AND f.status = 'completed'
            AND f.actual_minutes > 0
            AND f.ended_at >= $2 AND f.ended_at <= $3
        WHERE u.id = $1`, userID, start, now.UTC())
	if err != nil {
		return domain.FocusWeek{}, err
	}
	defer rows.Close()
	found := false
	for rows.Next() {
		found = true
		var ended sql.NullTime
		var minutes, coins sql.NullInt64
		var dual sql.NullBool
		if err := rows.Scan(&ended, &minutes, &coins, &dual); err != nil {
			return domain.FocusWeek{}, err
		}
		if ended.Valid {
			week.Add(domain.FocusSession{
				Status: "completed", EndedAt: &ended.Time, ActualMinutes: int(minutes.Int64),
				CoinsEarned: int(coins.Int64), IsDualSync: dual.Bool,
			}, now)
		}
	}
	if err := rows.Err(); err != nil {
		return domain.FocusWeek{}, err
	}
	if !found {
		return domain.FocusWeek{}, ErrNotFound
	}
	return week, nil
}
