package store

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"unicode/utf8"

	"github.com/wynxing/meow-focus/server/internal/domain"
)

type ActionRequest struct {
	RequestID string `json:"request_id"`
	Action    string `json:"action"`
	CatID     int64  `json:"cat_id"`
	ItemID    string `json:"item_id"`
	Note      string `json:"note"`
	Quantity  int    `json:"quantity"`
}

// No shared snapshot, partner details or note retained in a receipt.
// A receipt is evidence of the original operation, not the current balance.
type ActionReceipt struct {
	RequestID string `json:"request_id"`
	Outcome   string `json:"outcome"`
	ActualExp int    `json:"actual_exp"`
}
type actionRecord struct {
	digest  string
	receipt ActionReceipt
}

func (r ActionRequest) validate() error {
	if !validFocusRequestID(r.RequestID) || r.CatID <= 0 || len(r.ItemID) == 0 || len(r.ItemID) > 100 || utf8.RuneCountInString(r.Note) > 20 {
		return ErrInvalidInput
	}
	if r.Action == "feed" && r.Quantity == 0 {
		return nil
	}
	if r.Action == "buy" && r.Quantity > 0 && r.Note == "" {
		return nil
	}
	return ErrInvalidInput
}
func (r ActionRequest) digest() string {
	b, _ := json.Marshal(r)
	return fmt.Sprintf("%x", sha256.Sum256(b))
}
func actionOutcome(err error) (string, bool) {
	switch {
	case err == nil:
		return "applied", true
	case errors.Is(err, ErrNotPaired), errors.Is(err, ErrForbidden):
		return "cat_changed", true
	case errors.Is(err, ErrInvalidInput), errors.Is(err, ErrNotFound):
		return "invalid_item", true
	case errors.Is(err, ErrInsufficientCoins):
		return "insufficient_coins", true
	case errors.Is(err, ErrInsufficientItem):
		return "insufficient_item", true
	case errors.Is(err, ErrCatAlreadyFull):
		return "cat_full", true
	case errors.Is(err, ErrAlreadyOwned):
		return "already_owned", true
	default:
		return "", false
	}
}
func (m *MemoryStore) ApplyAction(uid int64, r ActionRequest) (ActionReceipt, int64, error) {
	if err := r.validate(); err != nil {
		return ActionReceipt{}, 0, err
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	k := focusRequestKey{uid, r.RequestID}
	digest := r.digest()
	if old, ok := m.actionReceipts[k]; ok {
		if old.digest != digest {
			return ActionReceipt{}, 0, ErrInvalidInput
		}
		return old.receipt, 0, nil
	}
	if m.users[uid] == nil {
		return ActionReceipt{}, 0, ErrUnauthorized
	}
	cp, cat, err := m.activeCoupleLocked(uid)
	exp := 0
	var notify int64
	if err == nil && cat.ID != r.CatID {
		err = ErrForbidden
	}
	if err == nil {
		if r.Action == "feed" {
			var res FeedResult
			res, err = m.feedCatLocked(uid, r.ItemID, r.Note)
			exp = res.ActualExp
			if err == nil {
				notify = cp.ID
			}
		} else {
			var entry domain.InventoryItem
			_, entry, err = m.buyShopItemLocked(uid, r.ItemID, r.Quantity)
			if err == nil && (entry.Category == "toy" || entry.Category == "decor") {
				notify = cp.ID
			}
		}
	}
	outcome, ok := actionOutcome(err)
	if !ok {
		return ActionReceipt{}, 0, err
	}
	receipt := ActionReceipt{r.RequestID, outcome, exp}
	m.actionReceipts[k] = actionRecord{digest, receipt}
	return receipt, notify, nil
}
func (m *MemoryStore) GetActionReceipt(uid int64, id string) (ActionReceipt, error) {
	if !validFocusRequestID(id) {
		return ActionReceipt{}, ErrInvalidInput
	}
	m.mu.RLock()
	defer m.mu.RUnlock()
	old, ok := m.actionReceipts[focusRequestKey{uid, id}]
	if !ok {
		return ActionReceipt{}, ErrNotFound
	}
	return old.receipt, nil
}
func (p *PostgresStore) ApplyAction(uid int64, r ActionRequest) (ActionReceipt, int64, error) {
	if err := r.validate(); err != nil {
		return ActionReceipt{}, 0, err
	}
	ctx := context.Background()
	digest := r.digest()
	var receipt ActionReceipt
	var notify int64
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		// Serialize the receipt key before touching business rows. Hash collisions
		// only serialize unrelated operations; the actual key remains unique.
		if _, err := tx.ExecContext(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1, 913427))", fmt.Sprintf("%d:%s", uid, r.RequestID)); err != nil {
			return err
		}
		var oldDigest string
		err := tx.QueryRowContext(ctx, "SELECT payload_digest,outcome,actual_exp FROM action_receipts WHERE user_id=$1 AND request_id=$2", uid, r.RequestID).Scan(&oldDigest, &receipt.Outcome, &receipt.ActualExp)
		receipt.RequestID = r.RequestID
		if err == nil {
			if oldDigest != digest {
				return ErrInvalidInput
			}
			return nil
		}
		if !errors.Is(err, sql.ErrNoRows) {
			return err
		}
		if _, err := tx.ExecContext(ctx, "SAVEPOINT action_mutation"); err != nil {
			return err
		}
		cp, cat, err := p.activeCoupleAndCatTx(ctx, tx, uid, r.Action == "feed")
		if err == nil && cat.ID != r.CatID {
			err = ErrForbidden
		}
		if err == nil {
			if r.Action == "feed" {
				var res FeedResult
				res, err = p.feedCatTx(ctx, tx, uid, r.ItemID, r.Note)
				receipt.ActualExp = res.ActualExp
				if err == nil {
					notify = cp.ID
				}
			} else {
				var entry domain.InventoryItem
				_, entry, err = p.buyShopItemTx(ctx, tx, uid, r.ItemID, r.Quantity)
				if err == nil && (entry.Category == "toy" || entry.Category == "decor") {
					notify = cp.ID
				}
			}
		}
		outcome, ok := actionOutcome(err)
		if !ok {
			return err
		}
		if err != nil {
			if _, e := tx.ExecContext(ctx, "ROLLBACK TO SAVEPOINT action_mutation"); e != nil {
				return e
			}
			receipt.ActualExp = 0
		}
		receipt.Outcome = outcome
		_, err = tx.ExecContext(ctx, "INSERT INTO action_receipts(user_id,request_id,payload_digest,outcome,actual_exp) VALUES($1,$2,$3,$4,$5)", uid, r.RequestID, digest, outcome, receipt.ActualExp)
		return err
	})
	if err != nil {
		return ActionReceipt{}, 0, err
	}
	return receipt, notify, nil
}
func (p *PostgresStore) GetActionReceipt(uid int64, id string) (ActionReceipt, error) {
	if !validFocusRequestID(id) {
		return ActionReceipt{}, ErrInvalidInput
	}
	r := ActionReceipt{RequestID: id}
	err := p.db.QueryRow("SELECT outcome,actual_exp FROM action_receipts WHERE user_id=$1 AND request_id=$2", uid, id).Scan(&r.Outcome, &r.ActualExp)
	if errors.Is(err, sql.ErrNoRows) {
		err = ErrNotFound
	}
	return r, err
}
