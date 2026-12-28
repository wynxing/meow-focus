package store

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/wynxing/meow-focus/server/internal/domain"
)

// The client sees the two consent flags relative to itself, and only current
// window text. No partner identifier, history, read markers or delivery events.
type QuietNoteView struct {
	CoupleID       int64      `json:"couple_id"`
	Revision       int64      `json:"revision"`
	SelfEnabled    bool       `json:"self_enabled"`
	PartnerEnabled bool       `json:"partner_enabled"`
	Self           *QuietNote `json:"self,omitempty"`
	Partner        *QuietNote `json:"partner,omitempty"`
}
type QuietNote struct {
	Body      string    `json:"body"`
	WrittenAt time.Time `json:"written_at"`
}
type QuietNoteCommand struct {
	RequestID        string `json:"request_id"`
	CoupleID         int64  `json:"couple_id"`
	ExpectedRevision int64  `json:"expected_revision"`
	Action           string `json:"action"`
	Body             string `json:"body,omitempty"`
}
type QuietNoteReceipt struct {
	RequestID string `json:"request_id"`
	Outcome   string `json:"outcome"`
	Revision  int64  `json:"revision"`
}
type quietNoteBoard struct {
	revision           int64
	aEnabled, bEnabled bool
	window             int64
}
type quietNoteKey struct{ coupleID, uid int64 }
type quietNoteRecord struct {
	window int64
	note   QuietNote
}
type quietNoteReceiptRecord struct {
	coupleID int64
	digest   string
	receipt  QuietNoteReceipt
}

func (r QuietNoteCommand) validate() error {
	if !validFocusRequestID(r.RequestID) || r.CoupleID <= 0 || r.ExpectedRevision < 0 {
		return ErrInvalidInput
	}
	switch r.Action {
	case "enable", "disable", "retract":
		if r.Body != "" {
			return ErrInvalidInput
		}
	case "write":
		// Bound bytes before decoding; accept literal single-line user text,
		// including emoji and non-Latin scripts, never invisible controls.
		if len(r.Body) > 240 || !utf8.ValidString(r.Body) ||
			r.Body == "" || strings.TrimSpace(r.Body) != r.Body ||
			utf8.RuneCountInString(r.Body) > 60 {
			return ErrInvalidInput
		}
		visible := false
		for _, ch := range r.Body {
			if unicode.IsControl(ch) || ch == '\u2028' || ch == '\u2029' ||
				(unicode.Is(unicode.Cf, ch) && ch != '\u200c' && ch != '\u200d') {
				return ErrInvalidInput
			}
			if unicode.IsLetter(ch) || unicode.IsNumber(ch) || unicode.IsPunct(ch) || unicode.IsSymbol(ch) {
				visible = true
			}
		}
		if !visible {
			return ErrInvalidInput
		}
	default:
		return ErrInvalidInput
	}
	return nil
}
func (r QuietNoteCommand) digest() string {
	b, _ := json.Marshal(r)
	return fmt.Sprintf("%x", sha256.Sum256(b))
}
func (b quietNoteBoard) active() bool { return b.aEnabled && b.bEnabled && b.window > 0 }
func (b quietNoteBoard) view(cp domain.Couple, uid int64) QuietNoteView {
	v := QuietNoteView{CoupleID: cp.ID, Revision: b.revision, SelfEnabled: b.aEnabled, PartnerEnabled: b.bEnabled}
	if uid != cp.UserAID {
		v.SelfEnabled, v.PartnerEnabled = v.PartnerEnabled, v.SelfEnabled
	}
	return v
}
func (b quietNoteBoard) disabled() quietNoteBoard {
	if b.aEnabled || b.bEnabled {
		b.revision++
		b.aEnabled, b.bEnabled, b.window = false, false, 0
	}
	return b
}

// Revocations reset BOTH consents; opening again requires two fresh enables.
// The opening revision is a unique window id, not a wall-clock comparison.
// A replay cannot restore a prior window, even at identical timestamp precision.
func stepQuietNote(old quietNoteBoard, cp domain.Couple, uid int64, r QuietNoteCommand) (quietNoteBoard, string) {
	if old.revision != r.ExpectedRevision {
		return old, "conflict"
	}
	next := old
	switch r.Action {
	case "enable":
		if uid == cp.UserAID {
			if next.aEnabled {
				return old, "not_allowed"
			}
			next.aEnabled = true
		} else {
			if next.bEnabled {
				return old, "not_allowed"
			}
			next.bEnabled = true
		}
		if next.aEnabled && next.bEnabled {
			next.window = old.revision + 1
		}
	case "disable":
		if !old.aEnabled && !old.bEnabled {
			return old, "not_allowed"
		}
		return old.disabled(), "applied"
	case "write":
		if !old.active() {
			return old, "not_allowed"
		}
	case "retract":
		// Authors may explicitly remove their own latest stored note even
		// while the board is disabled; no lookup of partner content is needed.
	default:
		return old, "not_allowed"
	}
	next.revision++
	return next, "applied"
}
func partnerOf(cp domain.Couple, uid int64) int64 {
	if uid == cp.UserAID {
		return *cp.UserBID
	}
	return cp.UserAID
}
func (m *MemoryStore) GetQuietNotes(uid int64) (QuietNoteView, error) {
	m.mu.RLock()
	defer m.mu.RUnlock()
	cp, _, err := m.activeCoupleLocked(uid)
	if err != nil {
		return QuietNoteView{}, err
	}
	if !goalMember(*cp, uid) {
		return QuietNoteView{}, ErrNotPaired
	}
	b := m.noteBoards[cp.ID]
	v := b.view(*cp, uid)
	if b.active() {
		for _, member := range []int64{uid, partnerOf(*cp, uid)} {
			if n, ok := m.notes[quietNoteKey{cp.ID, member}]; ok && n.window == b.window {
				note := n.note
				if member == uid {
					v.Self = &note
				} else {
					v.Partner = &note
				}
			}
		}
	}
	return v, nil
}
func (m *MemoryStore) ApplyQuietNote(uid int64, r QuietNoteCommand, clock func() time.Time) (QuietNoteReceipt, error) {
	if err := r.validate(); err != nil {
		return QuietNoteReceipt{}, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	cp, _, err := m.activeCoupleLocked(uid)
	if err != nil {
		return QuietNoteReceipt{}, err
	}
	if !goalMember(*cp, uid) || cp.ID != r.CoupleID {
		return QuietNoteReceipt{}, ErrForbidden
	}
	k := focusRequestKey{uid, r.RequestID}
	digest := r.digest()
	if saved, ok := m.noteReceipts[k]; ok {
		if saved.coupleID != cp.ID || saved.digest != digest {
			return QuietNoteReceipt{}, ErrInvalidInput
		}
		return saved.receipt, nil
	}
	next, outcome := stepQuietNote(m.noteBoards[cp.ID], *cp, uid, r)
	if outcome == "applied" {
		m.noteBoards[cp.ID] = next
		nk := quietNoteKey{cp.ID, uid}
		switch r.Action {
		case "write":
			m.notes[nk] = quietNoteRecord{next.window, QuietNote{r.Body, goalNow(clock)}}
		case "retract":
			delete(m.notes, nk)
		}
	}
	receipt := QuietNoteReceipt{r.RequestID, outcome, next.revision}
	m.noteReceipts[k] = quietNoteReceiptRecord{cp.ID, digest, receipt}
	return receipt, nil
}
func (m *MemoryStore) GetQuietNoteReceipt(uid, coupleID int64, id string) (QuietNoteReceipt, error) {
	if coupleID <= 0 || !validFocusRequestID(id) {
		return QuietNoteReceipt{}, ErrInvalidInput
	}
	m.mu.RLock()
	defer m.mu.RUnlock()
	cp, _, err := m.activeCoupleLocked(uid)
	if err != nil {
		return QuietNoteReceipt{}, err
	}
	if !goalMember(*cp, uid) || cp.ID != coupleID {
		return QuietNoteReceipt{}, ErrForbidden
	}
	saved, ok := m.noteReceipts[focusRequestKey{uid, id}]
	if !ok || saved.coupleID != coupleID {
		return QuietNoteReceipt{}, ErrNotFound
	}
	return saved.receipt, nil
}
func (m *MemoryStore) disableQuietNotesLocked(coupleID int64) {
	if b, ok := m.noteBoards[coupleID]; ok {
		m.noteBoards[coupleID] = b.disabled()
	}
}
func readQuietBoardTx(ctx context.Context, tx *sql.Tx, coupleID int64) (quietNoteBoard, error) {
	var b quietNoteBoard
	err := tx.QueryRowContext(ctx, `SELECT revision,a_enabled,b_enabled,window_revision FROM quiet_note_boards WHERE couple_id=$1`, coupleID).Scan(&b.revision, &b.aEnabled, &b.bEnabled, &b.window)
	if errors.Is(err, sql.ErrNoRows) {
		return quietNoteBoard{}, nil
	}
	return b, err
}
func (p *PostgresStore) GetQuietNotes(uid int64) (QuietNoteView, error) {
	ctx := context.Background()
	var v QuietNoteView
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		cp, _, err := p.activeCoupleAndCatTx(ctx, tx, uid, false)
		if err != nil {
			return err
		}
		if !goalMember(cp, uid) {
			return ErrNotPaired
		}
		b, err := readQuietBoardTx(ctx, tx, cp.ID)
		if err != nil {
			return err
		}
		v = b.view(cp, uid)
		if !b.active() {
			return nil
		} // No content query before both consents.
		rows, err := tx.QueryContext(ctx, `SELECT user_id,body,written_at FROM quiet_notes WHERE couple_id=$1 AND window_revision=$2 AND user_id IN ($3,$4)`, cp.ID, b.window, uid, partnerOf(cp, uid))
		if err != nil {
			return err
		}
		defer rows.Close()
		for rows.Next() {
			var author int64
			var note QuietNote
			if err := rows.Scan(&author, &note.Body, &note.WrittenAt); err != nil {
				return err
			}
			note.WrittenAt = note.WrittenAt.UTC()
			if author == uid {
				v.Self = &note
			} else {
				v.Partner = &note
			}
		}
		return rows.Err()
	})
	if err != nil {
		return QuietNoteView{}, err
	}
	return v, nil
}
func (p *PostgresStore) ApplyQuietNote(uid int64, r QuietNoteCommand, clock func() time.Time) (QuietNoteReceipt, error) {
	if err := r.validate(); err != nil {
		return QuietNoteReceipt{}, err
	}
	ctx := context.Background()
	var receipt QuietNoteReceipt
	digest := r.digest()
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		cp, _, err := p.activeCoupleAndCatTx(ctx, tx, uid, false)
		if err != nil {
			return err
		}
		if !goalMember(cp, uid) || cp.ID != r.CoupleID {
			return ErrForbidden
		}
		var oldCouple int64
		var oldDigest string
		receipt.RequestID = r.RequestID
		err = tx.QueryRowContext(ctx, `SELECT couple_id,payload_digest,outcome,revision FROM quiet_note_receipts WHERE user_id=$1 AND request_id=$2`, uid, r.RequestID).Scan(&oldCouple, &oldDigest, &receipt.Outcome, &receipt.Revision)
		if err == nil {
			if oldCouple != cp.ID || oldDigest != digest {
				return ErrInvalidInput
			}
			return nil
		}
		if !errors.Is(err, sql.ErrNoRows) {
			return err
		}
		b, err := readQuietBoardTx(ctx, tx, cp.ID)
		if err != nil {
			return err
		}
		next, outcome := stepQuietNote(b, cp, uid, r)
		if outcome == "applied" {
			_, err = tx.ExecContext(ctx, `INSERT INTO quiet_note_boards(couple_id,revision,a_enabled,b_enabled,window_revision) VALUES($1,$2,$3,$4,$5)
                ON CONFLICT(couple_id) DO UPDATE SET revision=EXCLUDED.revision,a_enabled=EXCLUDED.a_enabled,b_enabled=EXCLUDED.b_enabled,window_revision=EXCLUDED.window_revision`, cp.ID, next.revision, next.aEnabled, next.bEnabled, next.window)
			if err != nil {
				return err
			}
			switch r.Action {
			case "write":
				_, err = tx.ExecContext(ctx, `INSERT INTO quiet_notes(couple_id,user_id,window_revision,body,written_at) VALUES($1,$2,$3,$4,$5)
                    ON CONFLICT(couple_id,user_id) DO UPDATE SET window_revision=EXCLUDED.window_revision,body=EXCLUDED.body,written_at=EXCLUDED.written_at`, cp.ID, uid, next.window, r.Body, goalNow(clock))
			case "retract":
				_, err = tx.ExecContext(ctx, `DELETE FROM quiet_notes WHERE couple_id=$1 AND user_id=$2`, cp.ID, uid)
			}
			if err != nil {
				return err
			}
		}
		receipt = QuietNoteReceipt{r.RequestID, outcome, next.revision}
		_, err = tx.ExecContext(ctx, `INSERT INTO quiet_note_receipts(user_id,request_id,couple_id,payload_digest,outcome,revision) VALUES($1,$2,$3,$4,$5,$6)`, uid, r.RequestID, cp.ID, digest, outcome, next.revision)
		return err
	})
	if err != nil {
		return QuietNoteReceipt{}, err
	}
	return receipt, nil
}
func (p *PostgresStore) GetQuietNoteReceipt(uid, coupleID int64, id string) (QuietNoteReceipt, error) {
	if coupleID <= 0 || !validFocusRequestID(id) {
		return QuietNoteReceipt{}, ErrInvalidInput
	}
	ctx := context.Background()
	var receipt QuietNoteReceipt
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		cp, _, err := p.activeCoupleAndCatTx(ctx, tx, uid, false)
		if err != nil {
			return err
		}
		if !goalMember(cp, uid) || cp.ID != coupleID {
			return ErrForbidden
		}
		receipt.RequestID = id
		err = tx.QueryRowContext(ctx, `SELECT outcome,revision FROM quiet_note_receipts WHERE user_id=$1 AND couple_id=$2 AND request_id=$3`, uid, coupleID, id).Scan(&receipt.Outcome, &receipt.Revision)
		if errors.Is(err, sql.ErrNoRows) {
			return ErrNotFound
		}
		return err
	})
	if err != nil {
		return QuietNoteReceipt{}, err
	}
	return receipt, nil
}
func disableQuietNotesTx(ctx context.Context, tx *sql.Tx, coupleID int64) error {
	_, err := tx.ExecContext(ctx, `UPDATE quiet_note_boards SET revision=revision+1,a_enabled=false,b_enabled=false,window_revision=0 WHERE couple_id=$1 AND (a_enabled OR b_enabled)`, coupleID)
	return err
}

// CheckQuietNoteScope revalidates membership, and optionally the exact board
// revision, without inspecting any note content. A snapshot read before a
// withdrawal, edit or unlink must not be serialized after this check detects
// the change. As in any network API, an already authorized response in flight
// cannot be recalled.
func (m *MemoryStore) CheckQuietNoteScope(uid, coupleID int64, revision *int64) error {
	m.mu.RLock()
	defer m.mu.RUnlock()
	cp, _, err := m.activeCoupleLocked(uid)
	if err != nil {
		return err
	}
	if !goalMember(*cp, uid) || cp.ID != coupleID {
		return ErrForbidden
	}
	if revision != nil && m.noteBoards[cp.ID].revision != *revision {
		return ErrQuietNoteChanged
	}
	return nil
}
func (p *PostgresStore) CheckQuietNoteScope(uid, coupleID int64, revision *int64) error {
	ctx := context.Background()
	return p.withTx(ctx, func(tx *sql.Tx) error {
		cp, _, err := p.activeCoupleAndCatTx(ctx, tx, uid, false)
		if err != nil {
			return err
		}
		if !goalMember(cp, uid) || cp.ID != coupleID {
			return ErrForbidden
		}
		if revision != nil {
			b, err := readQuietBoardTx(ctx, tx, cp.ID)
			if err != nil {
				return err
			}
			if b.revision != *revision {
				return ErrQuietNoteChanged
			}
		}
		return nil
	})
}
