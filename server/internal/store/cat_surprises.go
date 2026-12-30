package store

import (
	"context"
	"database/sql"
	"slices"
	"time"

	"github.com/wynxing/meow-focus/server/internal/domain"
)

// Both kinds of stores call these only from a real focus settlement, inside
// the same lock/transaction as completion. A dashboard read never creates
// a memory, and only active two-person homes expose the finite album.
func (m *MemoryStore) catSurprisesLocked(cp domain.Couple, uid int64) []string {
	if !goalMember(cp, uid) {
		return nil
	}
	result := append([]string{}, m.catSurprises[cp.ID]...)
	slices.Reverse(result)
	return result
}
func (m *MemoryStore) unlockCatSurpriseLocked(sess domain.FocusSession, now time.Time) {
	if sess.CoupleID == nil || sess.ActualMinutes < domain.DualSyncMinOverlap || sess.Status != "completed" {
		return
	}
	cp := m.couples[*sess.CoupleID]
	if cp == nil || !goalMember(*cp, sess.UserID) {
		return
	}
	owned := m.catSurprises[cp.ID]
	together := false
	if !slices.Contains(owned, domain.TogetherSurprise) {
		for _, other := range m.focusSessions {
			if other.UserID == partnerOf(*cp, sess.UserID) &&
				other.CoupleID != nil && *other.CoupleID == cp.ID &&
				other.Status == "completed" && other.ActualMinutes >= domain.DualSyncMinOverlap &&
				domain.HasEffectiveFocusOverlap(sess, *other, now) {
				together = true
				break
			}
		}
	}
	if kind := domain.PickCatSurprise(cp.ID, sess.ID, owned, together); kind != "" {
		m.catSurprises[cp.ID] = append(owned, kind)
	}
}
func readCatSurprisesTx(ctx context.Context, tx *sql.Tx, cp domain.Couple, uid int64) ([]string, error) {
	if !goalMember(cp, uid) {
		return nil, nil
	}
	rows, err := tx.QueryContext(ctx, "SELECT kind FROM cat_surprises WHERE couple_id=$1 ORDER BY discovery_order DESC", cp.ID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	result := []string{}
	for rows.Next() {
		var kind string
		if err := rows.Scan(&kind); err != nil {
			return nil, err
		}
		result = append(result, kind)
	}
	return result, rows.Err()
}
func unlockCatSurpriseTx(ctx context.Context, tx *sql.Tx, cp domain.Couple, sess domain.FocusSession, now time.Time) error {
	if sess.Status != "completed" || sess.ActualMinutes < domain.DualSyncMinOverlap ||
		sess.CoupleID == nil || *sess.CoupleID != cp.ID || !goalMember(cp, sess.UserID) {
		return nil
	}
	owned, err := readCatSurprisesTx(ctx, tx, cp, sess.UserID)
	if err != nil {
		return err
	}
	together := false
	if !slices.Contains(owned, domain.TogetherSurprise) {
		// Genuine dual keepsake needs both settled windows, not just an overlap
		// with a countdown which was later aborted. Query only this household and
		// current partner, and never include personal focus fields in the album.
		rows, err := tx.QueryContext(ctx, `SELECT started_at,ended_at,mode,target_minutes
        FROM focus_sessions WHERE couple_id=$1 AND user_id=$2 AND status='completed'
        AND actual_minutes >= $3 AND ended_at > $4 AND started_at < $5`,
			cp.ID, partnerOf(cp, sess.UserID), domain.DualSyncMinOverlap, sess.StartedAt, domain.EffectiveFocusEnd(sess, now))
		if err != nil {
			return err
		}
		for rows.Next() {
			other := domain.FocusSession{Status: "completed"}
			var end time.Time
			if err := rows.Scan(&other.StartedAt, &end, &other.Mode, &other.TargetMinutes); err != nil {
				rows.Close()
				return err
			}
			other.EndedAt = &end
			if domain.HasEffectiveFocusOverlap(sess, other, now) {
				together = true
				break
			}
		}
		rows.Close()
		if err := rows.Err(); err != nil {
			return err
		}
	}
	if kind := domain.PickCatSurprise(cp.ID, sess.ID, owned, together); kind != "" {
		_, err = tx.ExecContext(ctx, "INSERT INTO cat_surprises(couple_id,kind) VALUES($1,$2) ON CONFLICT DO NOTHING", cp.ID, kind)
	}
	return err
}
