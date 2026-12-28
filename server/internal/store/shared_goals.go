package store

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"regexp"
	"strings"
	"time"

	"github.com/wynxing/meow-focus/server/internal/domain"
)

// The goal is scoped to one active two-person household. Neither proposal nor
// pause includes a progress snapshot; progress is derived only after consent.
type SharedGoalView struct {
	CoupleID      int64               `json:"couple_id"`
	Revision      int64               `json:"revision"`
	State         string              `json:"state"`
	TargetMinutes int                 `json:"target_minutes,omitempty"`
	Timezone      string              `json:"timezone,omitempty"`
	ProposedBy    int64               `json:"proposed_by,omitempty"`
	ActiveFrom    *time.Time          `json:"active_from,omitempty"`
	Progress      *SharedGoalProgress `json:"progress,omitempty"`
}

type SharedGoalProgress struct {
	Date         string `json:"date"`
	TotalMinutes int64  `json:"total_minutes"`
	SelfMinutes  int64  `json:"self_minutes"`
	Reached      bool   `json:"reached"`
}

type SharedGoalCommand struct {
	RequestID        string `json:"request_id"`
	CoupleID         int64  `json:"couple_id"`
	ExpectedRevision int64  `json:"expected_revision"`
	Action           string `json:"action"`
	TargetMinutes    int    `json:"target_minutes,omitempty"`
	Timezone         string `json:"timezone,omitempty"`
}

// Receipts acknowledge only the original operation. They never retain a
// shared snapshot or contribution totals, nor return them to another home.
type SharedGoalReceipt struct {
	RequestID string `json:"request_id"`
	Outcome   string `json:"outcome"`
	Revision  int64  `json:"revision"`
}
type goalReceiptRecord struct {
	digest   string
	coupleID int64
	receipt  SharedGoalReceipt
}

var goalZonePattern = regexp.MustCompile(`^[A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)+$`)

func goalLocation(name string) (*time.Location, error) {
	if name == "UTC" {
		return time.UTC, nil
	}
	if len(name) > 100 || !goalZonePattern.MatchString(name) || strings.HasPrefix(name, "posix/") || strings.HasPrefix(name, "right/") {
		return nil, fmt.Errorf("%w: invalid goal timezone", ErrInvalidInput)
	}
	location, err := time.LoadLocation(name)
	if err != nil {
		return nil, fmt.Errorf("%w: invalid goal timezone", ErrInvalidInput)
	}
	return location, nil
}
func (r SharedGoalCommand) validate() error {
	if !validFocusRequestID(r.RequestID) || r.CoupleID <= 0 || r.ExpectedRevision < 0 {
		return ErrInvalidInput
	}
	switch r.Action {
	case "propose":
		if r.TargetMinutes < 10 || r.TargetMinutes > 180 {
			return ErrInvalidInput
		}
		_, err := goalLocation(r.Timezone)
		return err
	case "confirm", "pause":
		if r.TargetMinutes != 0 || r.Timezone != "" {
			return ErrInvalidInput
		}
		return nil
	default:
		return ErrInvalidInput
	}
}
func (r SharedGoalCommand) digest() string {
	b, _ := json.Marshal(r)
	return fmt.Sprintf("%x", sha256.Sum256(b))
}
func goalMember(cp domain.Couple, uid int64) bool {
	return cp.Status == "active" && cp.UserBID != nil && cp.UserAID != *cp.UserBID && (cp.UserAID == uid || *cp.UserBID == uid)
}
func noGoal(coupleID int64) SharedGoalView { return SharedGoalView{CoupleID: coupleID, State: "none"} }

// Called under the household lock. A new proposal withdraws previous consent.
// Changing or resuming always requires a different member to confirm the exact
// new revision. Either partner can immediately pause without penalties.
func stepGoal(old SharedGoalView, uid int64, r SharedGoalCommand, now time.Time) (SharedGoalView, string) {
	if old.Revision != r.ExpectedRevision {
		return old, "conflict"
	}
	next := old
	next.Progress = nil
	switch r.Action {
	case "propose":
		next.State = "proposed"
		next.TargetMinutes = r.TargetMinutes
		next.Timezone = r.Timezone
		next.ProposedBy = uid
		next.ActiveFrom = nil
	case "confirm":
		if old.State != "proposed" || old.ProposedBy == uid {
			return old, "not_allowed"
		}
		start := now.UTC()
		next.State = "active"
		next.ActiveFrom = &start
	case "pause":
		if old.State != "active" && old.State != "proposed" {
			return old, "not_allowed"
		}
		next.State = "paused"
		next.ActiveFrom = nil
	default:
		return old, "not_allowed"
	}
	next.Revision++
	return next, "applied"
}

// A proposal is not a grant to inspect the partner's past activity. Only
// fully completed sessions started after the current activation instant and
// settled on the shared calendar date are counted. Pausing/reconfirming
// creates a new sharing window, even on the same day.
func makeGoalProgress(g SharedGoalView, now time.Time) (*SharedGoalProgress, *time.Location, time.Time, error) {
	if g.State != "active" {
		return nil, nil, time.Time{}, nil
	}
	if g.ActiveFrom == nil {
		return nil, nil, time.Time{}, errors.New("active goal missing consent time")
	}
	loc, err := goalLocation(g.Timezone)
	if err != nil {
		return nil, nil, time.Time{}, err
	}
	local := now.In(loc)
	first := time.Date(local.Year(), local.Month(), local.Day(), 0, 0, 0, 0, loc)
	// Query a small margin for timezones with repeated midnight; exact completion
	// date is checked in addGoalSession, so DST cannot shift the reporting day.
	return &SharedGoalProgress{Date: local.Format("2006-01-02")}, loc, first.Add(-24 * time.Hour), nil
}

func addGoalSession(progress *SharedGoalProgress, g SharedGoalView, cp domain.Couple, uid int64, loc *time.Location, s domain.FocusSession, now time.Time) {
	if progress == nil || g.ActiveFrom == nil || s.CoupleID == nil || *s.CoupleID != cp.ID ||
		(s.UserID != cp.UserAID && (cp.UserBID == nil || s.UserID != *cp.UserBID)) ||
		s.Status != "completed" || s.ActualMinutes <= 0 || s.EndedAt == nil ||
		s.StartedAt.Before(*g.ActiveFrom) || s.EndedAt.Before(s.StartedAt) || s.EndedAt.After(now) ||
		s.EndedAt.In(loc).Format("2006-01-02") != progress.Date {
		return
	}
	progress.TotalMinutes += int64(s.ActualMinutes)
	if s.UserID == uid {
		progress.SelfMinutes += int64(s.ActualMinutes)
	}
	progress.Reached = progress.TotalMinutes >= int64(g.TargetMinutes)
}

func copyGoal(g SharedGoalView) SharedGoalView {
	// Defensive copy: callers must never mutate a stored consent timestamp.
	if g.ActiveFrom != nil {
		start := *g.ActiveFrom
		g.ActiveFrom = &start
	}
	g.Progress = nil
	return g
}

func (m *MemoryStore) GetSharedGoal(uid int64, now time.Time) (SharedGoalView, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	cp, _, err := m.activeCoupleLocked(uid)
	if err != nil {
		return SharedGoalView{}, err
	}
	if !goalMember(*cp, uid) {
		return SharedGoalView{}, ErrNotPaired
	}
	g, ok := m.sharedGoals[cp.ID]
	if !ok {
		return noGoal(cp.ID), nil
	}
	g = copyGoal(g)
	progress, loc, _, err := makeGoalProgress(g, now)
	if err != nil {
		return SharedGoalView{}, err
	}
	if progress != nil {
		for _, s := range m.focusSessions {
			addGoalSession(progress, g, *cp, uid, loc, *s, now)
		}
	}
	g.Progress = progress
	return g, nil
}

// Evaluate the trusted server clock only after holding the household lock,
// not when an HTTP request entered its queue. The command body never sets it.
func goalNow(clock func() time.Time) time.Time {
	if clock == nil {
		return time.Now().UTC()
	}
	return clock().UTC()
}

func (m *MemoryStore) ApplySharedGoal(uid int64, r SharedGoalCommand, clock func() time.Time) (SharedGoalReceipt, error) {
	if err := r.validate(); err != nil {
		return SharedGoalReceipt{}, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	cp, _, err := m.activeCoupleLocked(uid)
	if err != nil {
		return SharedGoalReceipt{}, err
	}
	if !goalMember(*cp, uid) || r.CoupleID != cp.ID {
		return SharedGoalReceipt{}, ErrForbidden
	}
	k := focusRequestKey{uid, r.RequestID}
	digest := r.digest()
	if old, ok := m.goalReceipts[k]; ok {
		if old.coupleID != cp.ID || old.digest != digest {
			return SharedGoalReceipt{}, ErrInvalidInput
		}
		return old.receipt, nil
	}
	old, ok := m.sharedGoals[cp.ID]
	if !ok {
		old = noGoal(cp.ID)
	}
	next, outcome := stepGoal(old, uid, r, goalNow(clock))
	if outcome == "applied" {
		m.sharedGoals[cp.ID] = copyGoal(next)
	}
	receipt := SharedGoalReceipt{r.RequestID, outcome, next.Revision}
	m.goalReceipts[k] = goalReceiptRecord{digest, cp.ID, receipt}
	return receipt, nil
}

// A read-only receipt lookup lets a client reconcile a lost response without
// issuing a new intent. It is deliberately unavailable after membership
// changes, even if the caller owns an old receipt.
func (m *MemoryStore) GetSharedGoalReceipt(uid, coupleID int64, id string) (SharedGoalReceipt, error) {
	if coupleID <= 0 || !validFocusRequestID(id) {
		return SharedGoalReceipt{}, ErrInvalidInput
	}
	m.mu.RLock()
	defer m.mu.RUnlock()
	cp, _, err := m.activeCoupleLocked(uid)
	if err != nil {
		return SharedGoalReceipt{}, err
	}
	if !goalMember(*cp, uid) || cp.ID != coupleID {
		return SharedGoalReceipt{}, ErrForbidden
	}
	r, ok := m.goalReceipts[focusRequestKey{uid, id}]
	if !ok || r.coupleID != coupleID {
		return SharedGoalReceipt{}, ErrNotFound
	}
	return r.receipt, nil
}

func (m *MemoryStore) pauseSharedGoalLocked(coupleID int64) {
	if g, ok := m.sharedGoals[coupleID]; ok && g.State != "paused" {
		g.State = "paused"
		g.ActiveFrom = nil
		g.Revision++
		m.sharedGoals[coupleID] = copyGoal(g)
	}
}

func readGoalTx(ctx context.Context, tx *sql.Tx, coupleID int64) (SharedGoalView, error) {
	g := noGoal(coupleID)
	var active sql.NullTime
	err := tx.QueryRowContext(ctx, `SELECT revision,state,target_minutes,timezone,proposed_by,active_from FROM shared_goals WHERE couple_id=$1`, coupleID).Scan(&g.Revision, &g.State, &g.TargetMinutes, &g.Timezone, &g.ProposedBy, &active)
	if errors.Is(err, sql.ErrNoRows) {
		return noGoal(coupleID), nil
	}
	if err != nil {
		return SharedGoalView{}, err
	}
	if active.Valid {
		v := active.Time.UTC()
		g.ActiveFrom = &v
	}
	return g, nil
}
func (p *PostgresStore) GetSharedGoal(uid int64, now time.Time) (SharedGoalView, error) {
	ctx := context.Background()
	var result SharedGoalView
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		cp, _, err := p.activeCoupleAndCatTx(ctx, tx, uid, false)
		if err != nil {
			return err
		}
		if !goalMember(cp, uid) {
			return ErrNotPaired
		}
		g, err := readGoalTx(ctx, tx, cp.ID)
		if err != nil {
			return err
		}
		progress, loc, first, err := makeGoalProgress(g, now)
		if err != nil {
			return err
		}
		// Crucial: no query into focus_sessions until the shared goal is active.
		if progress != nil {
			rows, err := tx.QueryContext(ctx, `SELECT user_id,started_at,ended_at,actual_minutes
     FROM focus_sessions WHERE couple_id=$1 AND user_id IN ($2,$3)
     AND status='completed' AND actual_minutes>0 AND started_at >= $4
     AND ended_at >= $5 AND ended_at <= $6`, cp.ID, cp.UserAID, *cp.UserBID, *g.ActiveFrom, first, now.UTC())
			if err != nil {
				return err
			}
			defer rows.Close()
			for rows.Next() {
				var s domain.FocusSession
				var end time.Time
				if err := rows.Scan(&s.UserID, &s.StartedAt, &end, &s.ActualMinutes); err != nil {
					return err
				}
				s.CoupleID = &cp.ID
				s.Status = "completed"
				s.EndedAt = &end
				addGoalSession(progress, g, cp, uid, loc, s, now)
			}
			if err := rows.Err(); err != nil {
				return err
			}
		}
		g.Progress = progress
		result = g
		return nil
	})
	if err != nil {
		return SharedGoalView{}, err
	}
	return result, nil
}
func (p *PostgresStore) ApplySharedGoal(uid int64, r SharedGoalCommand, clock func() time.Time) (SharedGoalReceipt, error) {
	if err := r.validate(); err != nil {
		return SharedGoalReceipt{}, err
	}
	ctx := context.Background()
	digest := r.digest()
	var result SharedGoalReceipt
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		// Same couple-row lock as unbind, pairing and other shared writes.
		cp, _, err := p.activeCoupleAndCatTx(ctx, tx, uid, false)
		if err != nil {
			return err
		}
		if !goalMember(cp, uid) || r.CoupleID != cp.ID {
			return ErrForbidden
		}
		var oldDigest string
		var oldCouple int64
		result.RequestID = r.RequestID
		err = tx.QueryRowContext(ctx, `SELECT couple_id,payload_digest,outcome,revision FROM shared_goal_receipts WHERE user_id=$1 AND request_id=$2`, uid, r.RequestID).Scan(&oldCouple, &oldDigest, &result.Outcome, &result.Revision)
		if err == nil {
			if oldCouple != cp.ID || oldDigest != digest {
				return ErrInvalidInput
			}
			return nil
		}
		if !errors.Is(err, sql.ErrNoRows) {
			return err
		}
		old, err := readGoalTx(ctx, tx, cp.ID)
		if err != nil {
			return err
		}
		next, outcome := stepGoal(old, uid, r, goalNow(clock))
		if outcome == "applied" {
			_, err = tx.ExecContext(ctx, `INSERT INTO shared_goals(couple_id,revision,state,target_minutes,timezone,proposed_by,active_from)
      VALUES($1,$2,$3,$4,$5,$6,$7) ON CONFLICT(couple_id) DO UPDATE SET revision=EXCLUDED.revision,state=EXCLUDED.state,target_minutes=EXCLUDED.target_minutes,timezone=EXCLUDED.timezone,proposed_by=EXCLUDED.proposed_by,active_from=EXCLUDED.active_from`,
				cp.ID, next.Revision, next.State, next.TargetMinutes, next.Timezone, next.ProposedBy, next.ActiveFrom)
			if err != nil {
				return err
			}
		}
		result = SharedGoalReceipt{r.RequestID, outcome, next.Revision}
		_, err = tx.ExecContext(ctx, `INSERT INTO shared_goal_receipts(user_id,request_id,couple_id,payload_digest,outcome,revision) VALUES($1,$2,$3,$4,$5,$6)`, uid, r.RequestID, cp.ID, digest, outcome, next.Revision)
		return err
	})
	if err != nil {
		return SharedGoalReceipt{}, err
	}
	return result, nil
}

func (p *PostgresStore) GetSharedGoalReceipt(uid, coupleID int64, id string) (SharedGoalReceipt, error) {
	if coupleID <= 0 || !validFocusRequestID(id) {
		return SharedGoalReceipt{}, ErrInvalidInput
	}
	ctx := context.Background()
	var r SharedGoalReceipt
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		cp, _, err := p.activeCoupleAndCatTx(ctx, tx, uid, false)
		if err != nil {
			return err
		}
		if !goalMember(cp, uid) || cp.ID != coupleID {
			return ErrForbidden
		}
		r.RequestID = id
		err = tx.QueryRowContext(ctx, `SELECT outcome,revision FROM shared_goal_receipts WHERE user_id=$1 AND couple_id=$2 AND request_id=$3`, uid, coupleID, id).Scan(&r.Outcome, &r.Revision)
		if errors.Is(err, sql.ErrNoRows) {
			return ErrNotFound
		}
		return err
	})
	if err != nil {
		return SharedGoalReceipt{}, err
	}
	return r, nil
}

func pauseSharedGoalTx(ctx context.Context, tx *sql.Tx, coupleID int64) error {
	_, err := tx.ExecContext(ctx, `UPDATE shared_goals SET state='paused',active_from=NULL,revision=revision+1 WHERE couple_id=$1 AND state<>'paused'`, coupleID)
	return err
}
