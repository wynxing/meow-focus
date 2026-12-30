package store

import (
	"context"
	"crypto/rand"
	"database/sql"
	"encoding/hex"
	"errors"
	"fmt"
	"io/fs"
	"sort"
	"strings"
	"time"
	"unicode/utf8"

	_ "github.com/lib/pq"
	"github.com/wynxing/meow-focus/server/internal/domain"
	"github.com/wynxing/meow-focus/server/migrations"
)

type PostgresStore struct {
	db *sql.DB
}

func NewPostgresStore(ctx context.Context, dsn string) (*PostgresStore, error) {
	db, err := sql.Open("postgres", dsn)
	if err != nil {
		return nil, fmt.Errorf("open postgres: %w", err)
	}
	db.SetMaxOpenConns(20)
	db.SetMaxIdleConns(5)
	db.SetConnMaxLifetime(30 * time.Minute)

	pingCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	if err := db.PingContext(pingCtx); err != nil {
		_ = db.Close()
		return nil, fmt.Errorf("ping postgres: %w", err)
	}

	ps := &PostgresStore{db: db}
	if err := ps.Migrate(ctx); err != nil {
		_ = db.Close()
		return nil, err
	}
	return ps, nil
}

func (p *PostgresStore) Close() error {
	return p.db.Close()
}

func (p *PostgresStore) Migrate(ctx context.Context) error {
	entries, err := fs.ReadDir(migrations.Files, ".")
	if err != nil {
		return fmt.Errorf("read migrations: %w", err)
	}
	names := make([]string, 0, len(entries))
	for _, entry := range entries {
		if !entry.IsDir() && strings.HasSuffix(entry.Name(), ".sql") {
			names = append(names, entry.Name())
		}
	}
	sort.Strings(names)

	return p.withTx(ctx, func(tx *sql.Tx) error {
		if _, err := tx.ExecContext(ctx, `SELECT pg_advisory_xact_lock(72839104)`); err != nil {
			return fmt.Errorf("acquire migration lock: %w", err)
		}
		if _, err := tx.ExecContext(ctx, `
			CREATE TABLE IF NOT EXISTS schema_migrations (
				filename TEXT PRIMARY KEY,
				applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
			)`); err != nil {
			return fmt.Errorf("ensure schema_migrations: %w", err)
		}
		for _, name := range names {
			var exists bool
			if err := tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM schema_migrations WHERE filename = $1)`, name).Scan(&exists); err != nil {
				return fmt.Errorf("check migration %s: %w", name, err)
			}
			if exists {
				continue
			}
			sqlBytes, err := fs.ReadFile(migrations.Files, name)
			if err != nil {
				return fmt.Errorf("read migration %s: %w", name, err)
			}
			if _, err := tx.ExecContext(ctx, string(sqlBytes)); err != nil {
				return fmt.Errorf("apply migration %s: %w", name, err)
			}
			if _, err := tx.ExecContext(ctx, `INSERT INTO schema_migrations (filename) VALUES ($1)`, name); err != nil {
				return fmt.Errorf("record migration %s: %w", name, err)
			}
		}
		return nil
	})
}

func (p *PostgresStore) LoginOrCreateUser(nickname string) (domain.User, error) {
	nickname = strings.TrimSpace(nickname)
	if nickname == "" {
		return domain.User{}, fmt.Errorf("%w: nickname required", ErrInvalidInput)
	}
	ctx := context.Background()
	now := time.Now().UTC()
	var out domain.User
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		u, err := p.findUserByNicknameTx(ctx, tx, nickname)
		if errors.Is(err, ErrNotFound) {
			today := now.Format("2006-01-02")
			row := tx.QueryRowContext(ctx, `
				INSERT INTO users (nickname, daily_coin_date)
				VALUES ($1, $2::date)
				RETURNING id, nickname, avatar_url, coins, daily_focus_minutes, daily_coin_minutes,
				          COALESCE(TO_CHAR(daily_coin_date, 'YYYY-MM-DD'), ''), daily_feed_count, daily_pet_count, created_at`,
				nickname, today,
			)
			out, err = scanUser(row)
			return err
		}
		if err != nil {
			return err
		}
		if err := p.ensureDailyResetTx(ctx, tx, &u, now); err != nil {
			return err
		}
		out = u
		return nil
	})
	return out, err
}

func (p *PostgresStore) GetUser(userID int64) (domain.User, error) {
	ctx := context.Background()
	now := time.Now().UTC()
	var out domain.User
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		u, err := p.getUserForUpdateTx(ctx, tx, userID)
		if err != nil {
			return err
		}
		if err := p.ensureDailyResetTx(ctx, tx, &u, now); err != nil {
			return err
		}
		out = u
		return nil
	})
	return out, err
}

func (p *PostgresStore) AdoptAndCreateCouple(userID int64, catName, breed string) (domain.Couple, domain.Cat, error) {
	catName = strings.TrimSpace(catName)
	if catName == "" {
		return domain.Couple{}, domain.Cat{}, fmt.Errorf("%w: cat name required", ErrInvalidInput)
	}
	if _, ok := domain.ValidBreeds[breed]; !ok {
		return domain.Couple{}, domain.Cat{}, fmt.Errorf("%w: unsupported breed %q", ErrInvalidInput, breed)
	}

	ctx := context.Background()
	now := time.Now().UTC()
	var cp domain.Couple
	var cat domain.Cat

	err := p.withTx(ctx, func(tx *sql.Tx) error {
		if _, err := p.getUserForUpdateTx(ctx, tx, userID); err != nil {
			return err
		}
		var hasActive bool
		if err := tx.QueryRowContext(ctx, `
			SELECT EXISTS(
				SELECT 1 FROM couples
				WHERE status <> 'archived' AND (user_a_id = $1 OR user_b_id = $1)
			)`, userID).Scan(&hasActive); err != nil {
			return err
		}
		if hasActive {
			return ErrAlreadyPaired
		}

		code, err := generateUniqueInviteCodeTx(ctx, tx)
		if err != nil {
			return err
		}

		cpRow := tx.QueryRowContext(ctx, `
			INSERT INTO couples (user_a_id, invite_code, status, created_at)
			VALUES ($1, $2, 'pending', $3)
			RETURNING id, user_a_id, user_b_id, invite_code, status, unbind_requested_by, unbind_effective_at, created_at`,
			userID, code, now,
		)
		cp, err = scanCouple(cpRow)
		if err != nil {
			return err
		}

		nextExp := domain.ExpRequiredForNextLevel(1)
		visual := domain.VisualStatusForSatiety(domain.InitialSatiety)
		catRow := tx.QueryRowContext(ctx, `
			INSERT INTO cats (couple_id, name, breed, stage, level, exp, next_level_exp, satiety, mood, visual_status, last_hunger_tick_at, updated_at)
			VALUES ($1, $2, $3, 1, 1, 0, $4, $5, $6, $7, $8, $8)
			RETURNING id, couple_id, name, breed, stage, level, exp, next_level_exp, satiety, mood, visual_status,
			          vacation_mode_until, last_nudge_at, last_hunger_tick_at, updated_at`,
			cp.ID, catName, breed, nextExp, domain.InitialSatiety, domain.InitialMood, visual, now,
		)
		cat, err = scanCat(catRow)
		if err != nil {
			return err
		}

		_, err = tx.ExecContext(ctx, `
			INSERT INTO couple_inventory (couple_id, item_id, quantity, updated_at)
			VALUES ($1, 'staple_basic', 2, $2)
			ON CONFLICT (couple_id, item_id) DO UPDATE SET quantity = 2, updated_at = $2`,
			cp.ID, now,
		)
		return err
	})
	return cp, cat, err
}

func (p *PostgresStore) PairByInviteCode(userID int64, inviteCode string) (domain.Couple, domain.Cat, error) {
	inviteCode = strings.ToUpper(strings.TrimSpace(inviteCode))
	if inviteCode == "" {
		return domain.Couple{}, domain.Cat{}, fmt.Errorf("%w: invite code required", ErrInvalidInput)
	}

	ctx := context.Background()
	var cp domain.Couple
	var cat domain.Cat
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		// Lock couples before users to match Adopt/Dashboard/Feed/Buy lock order.
		cpRow := tx.QueryRowContext(ctx, `
			SELECT id, user_a_id, user_b_id, invite_code, status, unbind_requested_by, unbind_effective_at, created_at
			FROM couples WHERE invite_code = $1 FOR UPDATE`, inviteCode)
		var err error
		cp, err = scanCouple(cpRow)
		if err != nil {
			return err
		}
		if cp.UserAID == userID {
			return ErrSelfPair
		}
		if cp.Status != "pending" {
			return ErrAlreadyPaired
		}

		if _, err := p.getUserForUpdateTx(ctx, tx, userID); err != nil {
			return err
		}
		var hasActive bool
		if err := tx.QueryRowContext(ctx, `
			SELECT EXISTS(
				SELECT 1 FROM couples
				WHERE status <> 'archived' AND (user_a_id = $1 OR user_b_id = $1)
			)`, userID).Scan(&hasActive); err != nil {
			return err
		}
		if hasActive {
			return ErrAlreadyPaired
		}

		updatedRow := tx.QueryRowContext(ctx, `
			UPDATE couples SET user_b_id = $1, status = 'active'
			WHERE id = $2
			RETURNING id, user_a_id, user_b_id, invite_code, status, unbind_requested_by, unbind_effective_at, created_at`,
			userID, cp.ID,
		)
		cp, err = scanCouple(updatedRow)
		if err != nil {
			return err
		}
		cat, err = p.getCatByCoupleTx(ctx, tx, cp.ID, false)
		return err
	})
	return cp, cat, err
}

func (p *PostgresStore) RequestUnbind(userID int64, immediate bool) (domain.Couple, error) {
	ctx := context.Background()
	now := time.Now().UTC()
	var cp domain.Couple
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		var err error
		cp, _, err = p.activeCoupleAndCatTx(ctx, tx, userID, false)
		if err != nil {
			return err
		}
		expired := cp.Status == "cooling" && cp.UnbindEffectiveAt != nil && !now.Before(*cp.UnbindEffectiveAt)
		if immediate || expired || (cp.Status == "cooling" && cp.UnbindRequestedBy != nil && *cp.UnbindRequestedBy != userID) {
			if err := pauseSharedGoalTx(ctx, tx, cp.ID); err != nil {
				return err
			}
			if err := disableQuietNotesTx(ctx, tx, cp.ID); err != nil {
				return err
			}
			row := tx.QueryRowContext(ctx, `
				UPDATE couples SET status = 'archived'
				WHERE id = $1
				RETURNING id, user_a_id, user_b_id, invite_code, status, unbind_requested_by, unbind_effective_at, created_at`,
				cp.ID,
			)
			cp, err = scanCouple(row)
			return err
		}
		if cp.Status == "cooling" {
			return nil
		}
		if err := pauseSharedGoalTx(ctx, tx, cp.ID); err != nil {
			return err
		}
		if err := disableQuietNotesTx(ctx, tx, cp.ID); err != nil {
			return err
		}
		effectiveAt := now.Add(domain.UnbindCooldown)
		row := tx.QueryRowContext(ctx, `
			UPDATE couples
			SET status = 'cooling', unbind_requested_by = $1, unbind_effective_at = $2
			WHERE id = $3
			RETURNING id, user_a_id, user_b_id, invite_code, status, unbind_requested_by, unbind_effective_at, created_at`,
			userID, effectiveAt, cp.ID,
		)
		cp, err = scanCouple(row)
		return err
	})
	return cp, err
}

func (p *PostgresStore) CancelUnbind(userID int64) (domain.Couple, error) {
	ctx := context.Background()
	now := time.Now().UTC()
	var cp domain.Couple
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		var err error
		cp, _, err = p.activeCoupleAndCatTx(ctx, tx, userID, false)
		if err != nil {
			return err
		}
		if cp.Status != "cooling" {
			return ErrNotCooling
		}
		if cp.UnbindEffectiveAt != nil && !now.Before(*cp.UnbindEffectiveAt) {
			return ErrNotCooling
		}
		row := tx.QueryRowContext(ctx, `
			UPDATE couples
			SET status = 'active', unbind_requested_by = NULL, unbind_effective_at = NULL
			WHERE id = $1
			RETURNING id, user_a_id, user_b_id, invite_code, status, unbind_requested_by, unbind_effective_at, created_at`,
			cp.ID,
		)
		cp, err = scanCouple(row)
		return err
	})
	return cp, err
}

func (p *PostgresStore) GetCoupleDashboard(userID int64) (domain.CoupleDashboard, error) {
	ctx := context.Background()
	now := time.Now().UTC()
	var dash domain.CoupleDashboard

	err := p.withTx(ctx, func(tx *sql.Tx) error {
		cp, cat, err := p.activeCoupleAndCatTx(ctx, tx, userID, true)
		if err != nil {
			return err
		}
		if domain.ApplyNaturalDecay(&cat, now) {
			if err := p.persistCatTx(ctx, tx, cat); err != nil {
				return err
			}
		}

		selfUser, err := p.getUserForUpdateTx(ctx, tx, userID)
		if err != nil {
			return err
		}
		if err := p.ensureDailyResetTx(ctx, tx, &selfUser, now); err != nil {
			return err
		}
		selfSummary, err := p.buildPartnerSummaryTx(ctx, tx, selfUser)
		if err != nil {
			return err
		}

		var partnerSummary *domain.PartnerSummary
		var partnerID int64
		if cp.UserAID == userID && cp.UserBID != nil {
			partnerID = *cp.UserBID
		} else if cp.UserBID != nil && *cp.UserBID == userID {
			partnerID = cp.UserAID
		}
		if partnerID != 0 {
			pu, err := p.getUserForUpdateTx(ctx, tx, partnerID)
			if err != nil {
				return err
			}
			if err := p.ensureDailyResetTx(ctx, tx, &pu, now); err != nil {
				return err
			}
			ps, err := p.buildPartnerSummaryTx(ctx, tx, pu)
			if err != nil {
				return err
			}
			partnerSummary = &ps
		}

		rows, err := tx.QueryContext(ctx, `
			SELECT fl.id, fl.couple_id, fl.cat_id, fl.fed_by_user_id, u.nickname,
			       fl.item_id, si.name, fl.note, fl.satiety_delta, fl.exp_delta, fl.created_at
			FROM feeding_logs fl
			JOIN users u ON u.id = fl.fed_by_user_id
			JOIN shop_items si ON si.id = fl.item_id
			WHERE fl.couple_id = $1
			ORDER BY fl.id DESC
			LIMIT 10`, cp.ID)
		if err != nil {
			return err
		}
		defer rows.Close()

		recent := make([]domain.FeedingLog, 0, 10)
		for rows.Next() {
			var fl domain.FeedingLog
			if err := rows.Scan(
				&fl.ID, &fl.CoupleID, &fl.CatID, &fl.FedByUserID, &fl.FedByName,
				&fl.ItemID, &fl.ItemName, &fl.Note, &fl.SatietyDelta, &fl.ExpDelta, &fl.CreatedAt,
			); err != nil {
				return err
			}
			recent = append(recent, fl)
		}
		if err := rows.Err(); err != nil {
			return err
		}
		var latest *domain.FeedingLog
		if len(recent) > 0 {
			l := recent[0]
			latest = &l
		}

		var dualSyncs int
		if err := tx.QueryRowContext(ctx, `
			SELECT COUNT(*) FROM focus_sessions
			WHERE couple_id = $1 AND is_dual_sync = TRUE AND status = 'completed'`, cp.ID).Scan(&dualSyncs); err != nil {
			return err
		}

		surprises, err := readCatSurprisesTx(ctx, tx, cp, userID)
		if err != nil {
			return err
		}
		days := int(now.Sub(cp.CreatedAt)/(24*time.Hour)) + 1
		dash = domain.CoupleDashboard{
			Couple:         cp,
			Cat:            cat,
			Self:           selfSummary,
			Partner:        partnerSummary,
			LatestFeed:     latest,
			RecentFeeds:    recent,
			TotalDualSyncs: dualSyncs,
			DaysTogether:   days,
			CatSurprises:   surprises,
		}
		return nil
	})
	return dash, err
}

func (p *PostgresStore) GetCoupleIDForUser(userID int64) (int64, bool) {
	ctx := context.Background()
	var coupleID int64
	err := p.db.QueryRowContext(ctx, `
		SELECT id FROM couples
		WHERE status <> 'archived' AND (user_a_id = $1 OR user_b_id = $1)
		LIMIT 1`, userID).Scan(&coupleID)
	if err != nil {
		return 0, false
	}
	return coupleID, true
}

func (p *PostgresStore) GetCatByUser(userID int64) (domain.Cat, error) {
	ctx := context.Background()
	now := time.Now().UTC()
	var cat domain.Cat
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		var err error
		_, cat, err = p.activeCoupleAndCatTx(ctx, tx, userID, true)
		if err != nil {
			return err
		}
		if domain.ApplyNaturalDecay(&cat, now) {
			return p.persistCatTx(ctx, tx, cat)
		}
		return nil
	})
	return cat, err
}

func (p *PostgresStore) FeedCat(userID int64, itemID, note string) (FeedResult, error) {
	ctx := context.Background()
	var res FeedResult
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		var err error
		res, err = p.feedCatTx(ctx, tx, userID, itemID, note)
		return err
	})
	return res, err
}

func (p *PostgresStore) feedCatTx(ctx context.Context, tx *sql.Tx, userID int64, itemID, note string) (FeedResult, error) {
	note = strings.TrimSpace(note)
	if utf8.RuneCountInString(note) > 20 {
		note = string([]rune(note)[:20])
	}

	now := time.Now().UTC()
	var res FeedResult
	var fullCat *domain.Cat

	err := func() error {
		cp, cat, err := p.activeCoupleAndCatTx(ctx, tx, userID, true)
		if err != nil {
			return err
		}

		var item domain.ShopItem
		if err := tx.QueryRowContext(ctx, `
			SELECT id, category, name, description, price, satiety_delta, exp_delta, mood_delta
			FROM shop_items WHERE id = $1`, itemID).Scan(
			&item.ID, &item.Category, &item.Name, &item.Description, &item.Price,
			&item.SatietyDelta, &item.ExpDelta, &item.MoodDelta,
		); err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				return fmt.Errorf("%w: item is not feedable", ErrInvalidInput)
			}
			return err
		}
		if item.Category != "staple" && item.Category != "snack" {
			return fmt.Errorf("%w: item is not feedable", ErrInvalidInput)
		}

		// Lock order: couples -> cats -> users -> couple_inventory (consistent with BuyShopItem/Dashboard).
		feeder, err := p.getUserForUpdateTx(ctx, tx, userID)
		if err != nil {
			return err
		}
		if err := p.ensureDailyResetTx(ctx, tx, &feeder, now); err != nil {
			return err
		}

		var qty int
		err = tx.QueryRowContext(ctx, `
			SELECT quantity FROM couple_inventory
			WHERE couple_id = $1 AND item_id = $2 FOR UPDATE`, cp.ID, itemID).Scan(&qty)
		if errors.Is(err, sql.ErrNoRows) {
			return ErrInsufficientItem
		}
		if err != nil {
			return err
		}
		if qty <= 0 {
			return ErrInsufficientItem
		}

		if domain.ApplyNaturalDecay(&cat, now) {
			if err := p.persistCatTx(ctx, tx, cat); err != nil {
				return err
			}
		}

		applied, actualExp := domain.ApplyFeed(&cat, item.SatietyDelta, item.ExpDelta, item.MoodDelta, now)
		if !applied {
			copyCat := cat
			fullCat = &copyCat
			return ErrCatAlreadyFull
		}

		if _, err := tx.ExecContext(ctx, `
			UPDATE couple_inventory SET quantity = quantity - 1, updated_at = $1
			WHERE couple_id = $2 AND item_id = $3`, now, cp.ID, itemID); err != nil {
			return err
		}

		feeder.DailyFeedCount++
		if _, err := tx.ExecContext(ctx, `
			UPDATE users SET daily_feed_count = $1 WHERE id = $2`,
			feeder.DailyFeedCount, feeder.ID); err != nil {
			return err
		}

		if err := p.persistCatTx(ctx, tx, cat); err != nil {
			return err
		}

		var logID int64
		if err := tx.QueryRowContext(ctx, `
			INSERT INTO feeding_logs (couple_id, cat_id, fed_by_user_id, item_id, note, satiety_delta, exp_delta, created_at)
			VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
			RETURNING id`,
			cp.ID, cat.ID, userID, item.ID, note, item.SatietyDelta, actualExp, now,
		).Scan(&logID); err != nil {
			return err
		}

		res = FeedResult{
			Cat: cat,
			Log: domain.FeedingLog{
				ID:           logID,
				CoupleID:     cp.ID,
				CatID:        cat.ID,
				FedByUserID:  userID,
				FedByName:    feeder.Nickname,
				ItemID:       item.ID,
				ItemName:     item.Name,
				Note:         note,
				SatietyDelta: item.SatietyDelta,
				ExpDelta:     actualExp,
				CreatedAt:    now,
			},
			ActualExp: actualExp,
			Message:   "投喂成功",
		}
		return nil
	}()
	if errors.Is(err, ErrCatAlreadyFull) && fullCat != nil {
		return FeedResult{
			Cat:      *fullCat,
			Refunded: true,
			Message:  "猫猫已经被喂饱啦，食物退回共享背包",
		}, ErrCatAlreadyFull
	}
	return res, err
}

func (p *PostgresStore) PetCat(userID int64) (PetResult, error) {
	ctx := context.Background()
	now := time.Now().UTC()
	var res PetResult

	err := p.withTx(ctx, func(tx *sql.Tx) error {
		_, cat, err := p.activeCoupleAndCatTx(ctx, tx, userID, true)
		if err != nil {
			return err
		}
		u, err := p.getUserForUpdateTx(ctx, tx, userID)
		if err != nil {
			return err
		}
		if err := p.ensureDailyResetTx(ctx, tx, &u, now); err != nil {
			return err
		}

		moodAdded := 0
		if u.DailyPetCount < domain.MaxPetsPerDay {
			u.DailyPetCount++
			moodAdded = domain.PetMoodBonus
			cat.Mood += moodAdded
			if cat.Mood > domain.MaxMood {
				cat.Mood = domain.MaxMood
			}
			cat.UpdatedAt = now
			if _, err := tx.ExecContext(ctx, `UPDATE users SET daily_pet_count = $1 WHERE id = $2`, u.DailyPetCount, u.ID); err != nil {
				return err
			}
			if err := p.persistCatTx(ctx, tx, cat); err != nil {
				return err
			}
		}
		res = PetResult{
			Cat:         cat,
			MoodAdded:   moodAdded,
			PetsLeftDay: domain.MaxPetsPerDay - u.DailyPetCount,
		}
		return nil
	})
	return res, err
}

func (p *PostgresStore) NudgePartner(userID int64) (int64, error) {
	ctx := context.Background()
	now := time.Now().UTC()
	var coupleID int64

	err := p.withTx(ctx, func(tx *sql.Tx) error {
		cp, cat, err := p.activeCoupleAndCatTx(ctx, tx, userID, true)
		if err != nil {
			return err
		}
		if cat.LastNudgeAt != nil && now.Sub(*cat.LastNudgeAt) < domain.NudgeCooldown {
			return ErrNudgeCooldown
		}
		if _, err := tx.ExecContext(ctx, `UPDATE cats SET last_nudge_at = $1 WHERE id = $2`, now, cat.ID); err != nil {
			return err
		}
		coupleID = cp.ID
		return nil
	})
	return coupleID, err
}

func (p *PostgresStore) ToggleVacation(userID int64, enable bool) (domain.Cat, error) {
	ctx := context.Background()
	now := time.Now().UTC()
	var cat domain.Cat

	err := p.withTx(ctx, func(tx *sql.Tx) error {
		var err error
		_, cat, err = p.activeCoupleAndCatTx(ctx, tx, userID, true)
		if err != nil {
			return err
		}
		if enable {
			until := now.Add(domain.VacationDuration)
			cat.VacationModeUntil = &until
		} else {
			cat.VacationModeUntil = nil
			cat.LastHungerTickAt = now
		}
		cat.UpdatedAt = now
		return p.persistCatTx(ctx, tx, cat)
	})
	return cat, err
}

func (p *PostgresStore) StartFocus(userID int64, tag, mode string, targetMinutes int) (domain.FocusSession, error) {
	sess, _, err := p.startFocus(userID, tag, mode, targetMinutes, "")
	return sess, err
}

func (p *PostgresStore) StartFocusRecoverable(userID int64, tag, mode string, targetMinutes int, requestID string) (domain.FocusSession, bool, error) {
	if !validFocusRequestID(requestID) {
		return domain.FocusSession{}, false, ErrInvalidInput
	}
	return p.startFocus(userID, tag, mode, targetMinutes, requestID)
}

func (p *PostgresStore) startFocus(userID int64, tag, mode string, targetMinutes int, requestID string) (domain.FocusSession, bool, error) {
	if targetMinutes < 10 || targetMinutes > domain.MaxFocusMinutesOnce {
		return domain.FocusSession{}, false, fmt.Errorf("%w: target minutes must be between 10 and 120", ErrInvalidInput)
	}
	if mode != "countdown" && mode != "stopwatch" {
		mode = "countdown"
	}
	if strings.TrimSpace(tag) == "" {
		tag = "学习"
	}

	ctx := context.Background()
	now := time.Now().UTC()
	var sess domain.FocusSession
	created := false

	err := p.withTx(ctx, func(tx *sql.Tx) error {
		// Serialize starts for the same account (including legacy clients).
		// Do not lock users before focus_sessions: finish locks session, cat, user.
		if _, err := tx.ExecContext(ctx, `SELECT pg_advisory_xact_lock($1)`, -userID); err != nil {
			return err
		}
		now = time.Now().UTC()
		var userExists bool
		if err := tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM users WHERE id = $1)`, userID).Scan(&userExists); err != nil {
			return err
		}
		if !userExists {
			return ErrNotFound
		}
		if requestID != "" {
			row := tx.QueryRowContext(ctx, `SELECT id, user_id, couple_id, tag, mode, target_minutes, actual_minutes, is_dual_sync,
                coins_earned, satiety_drain, status, started_at, ended_at
                FROM focus_sessions WHERE user_id = $1 AND client_request_id = $2`, userID, requestID)
			existing, err := scanFocusSession(row)
			if err == nil {
				if !sameFocusRequest(existing, tag, mode, targetMinutes) {
					return ErrInvalidInput
				}
				sess = existing
				return nil
			}
			if !errors.Is(err, ErrNotFound) {
				return err
			}
		}
		var cid sql.NullInt64
		err := tx.QueryRowContext(ctx, `
			SELECT id FROM couples
			WHERE status <> 'archived' AND (user_a_id = $1 OR user_b_id = $1)
			LIMIT 1`, userID).Scan(&cid)
		if err != nil && !errors.Is(err, sql.ErrNoRows) {
			return err
		}
		var couplePtr *int64
		if cid.Valid {
			v := cid.Int64
			couplePtr = &v
		}

		if requestID != "" {
			var running bool
			if err := tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM focus_sessions WHERE user_id = $1 AND status = 'running')`, userID).Scan(&running); err != nil {
				return err
			}
			if running {
				return ErrFocusRunning
			}
		} else if _, err := tx.ExecContext(ctx, `
			UPDATE focus_sessions SET status = 'aborted', ended_at = $1
			WHERE user_id = $2 AND status = 'running'`, now, userID); err != nil {
			return err
		}

		row := tx.QueryRowContext(ctx, `
			INSERT INTO focus_sessions (user_id, couple_id, tag, mode, target_minutes, status, started_at, client_request_id)
			VALUES ($1, $2, $3, $4, $5, 'running', $6, NULLIF($7, ''))
			RETURNING id, user_id, couple_id, tag, mode, target_minutes, actual_minutes, is_dual_sync,
			          coins_earned, satiety_drain, status, started_at, ended_at`,
			userID, couplePtr, tag, mode, targetMinutes, now, requestID,
		)
		sess, err = scanFocusSession(row)
		created = err == nil
		return err
	})
	return sess, created && err == nil, err
}

func (p *PostgresStore) GetFocusSession(userID, sessionID int64) (domain.FocusSession, error) {
	row := p.db.QueryRowContext(context.Background(), `SELECT id, user_id, couple_id, tag, mode, target_minutes, actual_minutes, is_dual_sync,
        coins_earned, satiety_drain, status, started_at, ended_at
        FROM focus_sessions WHERE id = $1 AND user_id = $2`, sessionID, userID)
	return scanFocusSession(row)
}

func (p *PostgresStore) GetFocusByRequest(userID int64, requestID string) (domain.FocusSession, error) {
	if !validFocusRequestID(requestID) {
		return domain.FocusSession{}, ErrInvalidInput
	}
	row := p.db.QueryRowContext(context.Background(), `SELECT id, user_id, couple_id, tag, mode, target_minutes, actual_minutes, is_dual_sync,
        coins_earned, satiety_drain, status, started_at, ended_at
        FROM focus_sessions WHERE user_id = $1 AND client_request_id = $2`, userID, requestID)
	return scanFocusSession(row)
}

func (p *PostgresStore) FinishFocus(userID, sessionID int64, now time.Time) (domain.FocusSession, domain.User, *domain.Cat, error) {
	ctx := context.Background()
	var sess domain.FocusSession
	var user domain.User
	var updatedCat *domain.Cat

	err := p.withTx(ctx, func(tx *sql.Tx) error {
		row := tx.QueryRowContext(ctx, `
			SELECT id, user_id, couple_id, tag, mode, target_minutes, actual_minutes, is_dual_sync,
			       coins_earned, satiety_drain, status, started_at, ended_at
			FROM focus_sessions WHERE id = $1 FOR UPDATE`, sessionID)
		var err error
		sess, err = scanFocusSession(row)
		if err != nil {
			return err
		}
		if sess.UserID != userID {
			return ErrForbidden
		}
		if sess.Status != "running" {
			return fmt.Errorf("%w: session already finalized", ErrInvalidInput)
		}

		var recoverable bool
		if err := tx.QueryRowContext(ctx, `SELECT client_request_id IS NOT NULL FROM focus_sessions WHERE id=$1`, sessionID).Scan(&recoverable); err != nil {
			return err
		}
		if recoverable && sess.Mode == "countdown" && now.Before(sess.StartedAt.Add(time.Duration(sess.TargetMinutes)*time.Minute)) {
			return ErrFocusNotDue
		}
		actualMinutes := domain.EffectiveFocusMinutes(sess, now)

		isDualSync, err := p.hasDualSyncOverlapTx(ctx, tx, sess, now)
		if err != nil {
			return err
		}

		// Couple -> cat -> user follows household lock order; this also
		// serializes both settlements against unbind and against each other.
		// Focus's own session is already locked; no household command locks it.
		var lockedCat *domain.Cat
		var surpriseCouple domain.Couple
		if sess.CoupleID != nil {
			cp, err := scanCouple(tx.QueryRowContext(ctx, `SELECT id,user_a_id,user_b_id,invite_code,status,unbind_requested_by,unbind_effective_at,created_at
                FROM couples WHERE id=$1 FOR UPDATE`, *sess.CoupleID))
			if err != nil && !errors.Is(err, ErrNotFound) {
				return err
			}
			if err == nil {
				surpriseCouple = cp
			}
			cat, err := p.getCatByCoupleTx(ctx, tx, *sess.CoupleID, true)
			if err != nil && !errors.Is(err, ErrNotFound) {
				return err
			}
			if err == nil {
				lockedCat = &cat
			}
		}

		user, err = p.getUserForUpdateTx(ctx, tx, userID)
		if err != nil {
			return err
		}
		if err := p.ensureDailyResetTx(ctx, tx, &user, now); err != nil {
			return err
		}

		coins, drain, countedMin := domain.CalculateFocusRewards(actualMinutes, isDualSync, user.DailyCoinMinutes)
		user.Coins += coins
		user.DailyFocusMinutes += actualMinutes
		user.DailyCoinMinutes += countedMin
		if _, err := tx.ExecContext(ctx, `
			UPDATE users SET coins = $1, daily_focus_minutes = $2, daily_coin_minutes = $3
			WHERE id = $4`,
			user.Coins, user.DailyFocusMinutes, user.DailyCoinMinutes, user.ID); err != nil {
			return err
		}

		updatedSessRow := tx.QueryRowContext(ctx, `
			UPDATE focus_sessions
			SET actual_minutes = $1, is_dual_sync = $2, coins_earned = $3, satiety_drain = $4,
			    status = 'completed', ended_at = $5
			WHERE id = $6
			RETURNING id, user_id, couple_id, tag, mode, target_minutes, actual_minutes, is_dual_sync,
			          coins_earned, satiety_drain, status, started_at, ended_at`,
			actualMinutes, isDualSync, coins, drain, now, sess.ID,
		)
		sess, err = scanFocusSession(updatedSessRow)
		if err != nil {
			return err
		}

		if err := unlockCatSurpriseTx(ctx, tx, surpriseCouple, sess, now); err != nil {
			return err
		}
		if lockedCat != nil {
			cat := *lockedCat
			domain.ApplyNaturalDecay(&cat, now)
			cat.Satiety -= drain
			if cat.Satiety < 0 {
				cat.Satiety = 0
			}
			cat.VisualStatus = domain.VisualStatusForSatiety(cat.Satiety)
			cat.UpdatedAt = now
			if err := p.persistCatTx(ctx, tx, cat); err != nil {
				return err
			}
			copyCat := cat
			updatedCat = &copyCat
		}
		return nil
	})
	return sess, user, updatedCat, err
}

func (p *PostgresStore) AbortFocus(userID, sessionID int64) (domain.FocusSession, error) {
	ctx := context.Background()
	now := time.Now().UTC()
	var sess domain.FocusSession

	err := p.withTx(ctx, func(tx *sql.Tx) error {
		row := tx.QueryRowContext(ctx, `
			SELECT id, user_id, couple_id, tag, mode, target_minutes, actual_minutes, is_dual_sync,
			       coins_earned, satiety_drain, status, started_at, ended_at
			FROM focus_sessions WHERE id = $1 FOR UPDATE`, sessionID)
		var err error
		sess, err = scanFocusSession(row)
		if err != nil {
			return err
		}
		if sess.UserID != userID {
			return ErrForbidden
		}
		// The row lock serializes finish and abort. A retry of an aborted
		// session is harmless; a completed session cannot transition again.
		if sess.Status == "aborted" {
			return nil
		}
		if sess.Status != "running" {
			return fmt.Errorf("%w: session already finalized", ErrInvalidInput)
		}
		updatedRow := tx.QueryRowContext(ctx, `
			UPDATE focus_sessions SET status = 'aborted', ended_at = $1
			WHERE id = $2
			RETURNING id, user_id, couple_id, tag, mode, target_minutes, actual_minutes, is_dual_sync,
			          coins_earned, satiety_drain, status, started_at, ended_at`,
			now, sessionID,
		)
		sess, err = scanFocusSession(updatedRow)
		return err
	})
	return sess, err
}

func (p *PostgresStore) ListShopItems() ([]domain.ShopItem, error) {
	ctx := context.Background()
	rows, err := p.db.QueryContext(ctx, `
		SELECT id, category, name, description, price, satiety_delta, exp_delta, mood_delta
		FROM shop_items ORDER BY price ASC, id ASC`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	items := make([]domain.ShopItem, 0, 8)
	for rows.Next() {
		var it domain.ShopItem
		if err := rows.Scan(&it.ID, &it.Category, &it.Name, &it.Description, &it.Price, &it.SatietyDelta, &it.ExpDelta, &it.MoodDelta); err != nil {
			return nil, err
		}
		items = append(items, it)
	}
	return items, rows.Err()
}

func (p *PostgresStore) ListInventory(userID int64) ([]domain.InventoryItem, error) {
	ctx := context.Background()
	out := make([]domain.InventoryItem, 0)
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		cp, _, err := p.activeCoupleAndCatTx(ctx, tx, userID, false)
		if err != nil {
			return err
		}
		rows, err := tx.QueryContext(ctx, `
			SELECT ci.couple_id, ci.item_id, si.name, si.category, ci.quantity, ci.purchased_by, ci.is_equipped, ci.updated_at
			FROM couple_inventory ci
			JOIN shop_items si ON si.id = ci.item_id
			WHERE ci.couple_id = $1
			ORDER BY ci.updated_at DESC, ci.item_id ASC`, cp.ID)
		if err != nil {
			return err
		}
		defer rows.Close()

		for rows.Next() {
			var inv domain.InventoryItem
			var pBy sql.NullInt64
			if err := rows.Scan(&inv.CoupleID, &inv.ItemID, &inv.ItemName, &inv.Category, &inv.Quantity, &pBy, &inv.IsEquipped, &inv.UpdatedAt); err != nil {
				return err
			}
			if pBy.Valid {
				v := pBy.Int64
				inv.PurchasedBy = &v
			}
			out = append(out, inv)
		}
		return rows.Err()
	})
	return out, err
}

func (p *PostgresStore) BuyShopItem(userID int64, itemID string, quantity int) (domain.User, domain.InventoryItem, error) {
	ctx := context.Background()
	var u domain.User
	var inv domain.InventoryItem
	err := p.withTx(ctx, func(tx *sql.Tx) error {
		var err error
		u, inv, err = p.buyShopItemTx(ctx, tx, userID, itemID, quantity)
		return err
	})
	return u, inv, err
}

func (p *PostgresStore) buyShopItemTx(ctx context.Context, tx *sql.Tx, userID int64, itemID string, quantity int) (domain.User, domain.InventoryItem, error) {
	if quantity <= 0 {
		quantity = 1
	}
	now := time.Now().UTC()
	var u domain.User
	var inv domain.InventoryItem

	err := func() error {
		cp, _, err := p.activeCoupleAndCatTx(ctx, tx, userID, false)
		if err != nil {
			return err
		}

		var item domain.ShopItem
		if err := tx.QueryRowContext(ctx, `
			SELECT id, category, name, description, price, satiety_delta, exp_delta, mood_delta
			FROM shop_items WHERE id = $1`, itemID).Scan(
			&item.ID, &item.Category, &item.Name, &item.Description, &item.Price,
			&item.SatietyDelta, &item.ExpDelta, &item.MoodDelta,
		); err != nil {
			if errors.Is(err, sql.ErrNoRows) {
				return ErrNotFound
			}
			return err
		}

		isUnique := item.Category == "decor" || item.Category == "toy"
		if isUnique {
			quantity = 1
		}

		u, err = p.getUserForUpdateTx(ctx, tx, userID)
		if err != nil {
			return err
		}
		if isUnique {
			var existingQty int
			qErr := tx.QueryRowContext(ctx, `
				SELECT quantity FROM couple_inventory
				WHERE couple_id = $1 AND item_id = $2 FOR UPDATE`, cp.ID, item.ID).Scan(&existingQty)
			if qErr != nil && !errors.Is(qErr, sql.ErrNoRows) {
				return qErr
			}
			if qErr == nil && existingQty > 0 {
				return ErrAlreadyOwned
			}
		}

		// Check affordability without multiplying untrusted quantities first.
		if quantity > u.Coins/item.Price {
			return ErrInsufficientCoins
		}
		totalCost := item.Price * quantity
		u.Coins -= totalCost
		if _, err := tx.ExecContext(ctx, `UPDATE users SET coins = $1 WHERE id = $2`, u.Coins, u.ID); err != nil {
			return err
		}

		var pBy sql.NullInt64
		if err := tx.QueryRowContext(ctx, `
			INSERT INTO couple_inventory (couple_id, item_id, quantity, purchased_by, is_equipped, updated_at)
			VALUES ($1, $2, $3, $4, $5, $6)
			ON CONFLICT (couple_id, item_id) DO UPDATE
			SET quantity = couple_inventory.quantity + EXCLUDED.quantity,
			    purchased_by = EXCLUDED.purchased_by,
			    updated_at = EXCLUDED.updated_at
			RETURNING couple_id, item_id, quantity, purchased_by, is_equipped, updated_at`,
			cp.ID, item.ID, quantity, userID, isUnique, now,
		).Scan(&inv.CoupleID, &inv.ItemID, &inv.Quantity, &pBy, &inv.IsEquipped, &inv.UpdatedAt); err != nil {
			return err
		}
		inv.ItemName = item.Name
		inv.Category = item.Category
		if pBy.Valid {
			v := pBy.Int64
			inv.PurchasedBy = &v
		}
		return nil
	}()
	return u, inv, err
}

func (p *PostgresStore) EquipDecor(userID int64, itemID string, equipped bool) (domain.InventoryItem, error) {
	ctx := context.Background()
	now := time.Now().UTC()
	var inv domain.InventoryItem

	err := p.withTx(ctx, func(tx *sql.Tx) error {
		cp, _, err := p.activeCoupleAndCatTx(ctx, tx, userID, false)
		if err != nil {
			return err
		}
		var pBy sql.NullInt64
		err = tx.QueryRowContext(ctx, `
			UPDATE couple_inventory ci
			SET is_equipped = $1, updated_at = $2
			FROM shop_items si
			WHERE ci.couple_id = $3 AND ci.item_id = $4
			  AND ci.quantity > 0 AND si.id = ci.item_id AND si.category IN ('decor', 'toy')
			RETURNING ci.couple_id, ci.item_id, si.name, si.category, ci.quantity, ci.purchased_by, ci.is_equipped, ci.updated_at`,
			equipped, now, cp.ID, itemID,
		).Scan(&inv.CoupleID, &inv.ItemID, &inv.ItemName, &inv.Category, &inv.Quantity, &pBy, &inv.IsEquipped, &inv.UpdatedAt)
		if errors.Is(err, sql.ErrNoRows) {
			return ErrNotFound
		}
		if err != nil {
			return err
		}
		if pBy.Valid {
			v := pBy.Int64
			inv.PurchasedBy = &v
		}
		return nil
	})
	return inv, err
}

func (p *PostgresStore) TickAllCats(now time.Time) int {
	ctx := context.Background()
	count := 0
	_ = p.withTx(ctx, func(tx *sql.Tx) error {
		if _, err := tx.ExecContext(ctx, `
			UPDATE couples SET status = 'archived'
			WHERE status = 'cooling' AND unbind_effective_at IS NOT NULL AND unbind_effective_at <= $1`, now); err != nil {
			return err
		}

		rows, err := tx.QueryContext(ctx, `
			SELECT c.id, c.couple_id, c.name, c.breed, c.stage, c.level, c.exp, c.next_level_exp,
			       c.satiety, c.mood, c.visual_status, c.vacation_mode_until, c.last_nudge_at,
			       c.last_hunger_tick_at, c.updated_at
			FROM cats c
			JOIN couples cp ON cp.id = c.couple_id
			WHERE cp.status <> 'archived'
			FOR UPDATE OF c`)
		if err != nil {
			return err
		}
		var cats []domain.Cat
		for rows.Next() {
			cat, err := scanCat(rows)
			if err != nil {
				rows.Close()
				return err
			}
			cats = append(cats, cat)
		}
		rows.Close()
		if err := rows.Err(); err != nil {
			return err
		}

		for _, cat := range cats {
			if domain.ApplyNaturalDecay(&cat, now) {
				if err := p.persistCatTx(ctx, tx, cat); err != nil {
					return err
				}
				count++
			}
		}
		return nil
	})
	return count
}

func (p *PostgresStore) withTx(ctx context.Context, fn func(tx *sql.Tx) error) error {
	tx, err := p.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	if err := fn(tx); err != nil {
		_ = tx.Rollback()
		return err
	}
	return tx.Commit()
}

func (p *PostgresStore) findUserByNicknameTx(ctx context.Context, tx *sql.Tx, nickname string) (domain.User, error) {
	row := tx.QueryRowContext(ctx, `
		SELECT id, nickname, avatar_url, coins, daily_focus_minutes, daily_coin_minutes,
		       COALESCE(TO_CHAR(daily_coin_date, 'YYYY-MM-DD'), ''), daily_feed_count, daily_pet_count, created_at
		FROM users WHERE LOWER(nickname) = LOWER($1) LIMIT 1 FOR UPDATE`, nickname)
	return scanUser(row)
}

func (p *PostgresStore) getUserForUpdateTx(ctx context.Context, tx *sql.Tx, userID int64) (domain.User, error) {
	row := tx.QueryRowContext(ctx, `
		SELECT id, nickname, avatar_url, coins, daily_focus_minutes, daily_coin_minutes,
		       COALESCE(TO_CHAR(daily_coin_date, 'YYYY-MM-DD'), ''), daily_feed_count, daily_pet_count, created_at
		FROM users WHERE id = $1 FOR UPDATE`, userID)
	return scanUser(row)
}

func (p *PostgresStore) ensureDailyResetTx(ctx context.Context, tx *sql.Tx, u *domain.User, now time.Time) error {
	today := now.Format("2006-01-02")
	if u.DailyCoinDate == today {
		return nil
	}
	u.DailyCoinDate = today
	u.DailyFocusMinutes = 0
	u.DailyCoinMinutes = 0
	u.DailyFeedCount = 0
	u.DailyPetCount = 0
	_, err := tx.ExecContext(ctx, `
		UPDATE users
		SET daily_coin_date = $1::date, daily_focus_minutes = 0, daily_coin_minutes = 0,
		    daily_feed_count = 0, daily_pet_count = 0
		WHERE id = $2`, today, u.ID)
	return err
}

func (p *PostgresStore) activeCoupleAndCatTx(ctx context.Context, tx *sql.Tx, userID int64, lockCat bool) (domain.Couple, domain.Cat, error) {
	row := tx.QueryRowContext(ctx, `
		SELECT id, user_a_id, user_b_id, invite_code, status, unbind_requested_by, unbind_effective_at, created_at
		FROM couples
		WHERE status <> 'archived' AND (user_a_id = $1 OR user_b_id = $1)
		LIMIT 1 FOR UPDATE`, userID)
	cp, err := scanCouple(row)
	if errors.Is(err, ErrNotFound) {
		return domain.Couple{}, domain.Cat{}, ErrNotPaired
	}
	if err != nil {
		return domain.Couple{}, domain.Cat{}, err
	}
	cat, err := p.getCatByCoupleTx(ctx, tx, cp.ID, lockCat)
	if err != nil {
		return domain.Couple{}, domain.Cat{}, err
	}
	return cp, cat, nil
}

func (p *PostgresStore) getCatByCoupleTx(ctx context.Context, tx *sql.Tx, coupleID int64, lock bool) (domain.Cat, error) {
	query := `
		SELECT id, couple_id, name, breed, stage, level, exp, next_level_exp,
		       satiety, mood, visual_status, vacation_mode_until, last_nudge_at,
		       last_hunger_tick_at, updated_at
		FROM cats WHERE couple_id = $1`
	if lock {
		query += ` FOR UPDATE`
	}
	return scanCat(tx.QueryRowContext(ctx, query, coupleID))
}

func (p *PostgresStore) persistCatTx(ctx context.Context, tx *sql.Tx, cat domain.Cat) error {
	_, err := tx.ExecContext(ctx, `
		UPDATE cats
		SET stage = $1, level = $2, exp = $3, next_level_exp = $4, satiety = $5, mood = $6,
		    visual_status = $7, vacation_mode_until = $8, last_hunger_tick_at = $9, updated_at = $10
		WHERE id = $11`,
		cat.Stage, cat.Level, cat.Exp, cat.NextLevelExp, cat.Satiety, cat.Mood,
		cat.VisualStatus, cat.VacationModeUntil, cat.LastHungerTickAt, cat.UpdatedAt, cat.ID,
	)
	return err
}

func (p *PostgresStore) buildPartnerSummaryTx(ctx context.Context, tx *sql.Tx, u domain.User) (domain.PartnerSummary, error) {
	var focusing bool
	if err := tx.QueryRowContext(ctx, `
		SELECT EXISTS(SELECT 1 FROM focus_sessions WHERE user_id = $1 AND status = 'running')`, u.ID).Scan(&focusing); err != nil {
		return domain.PartnerSummary{}, err
	}
	return domain.PartnerSummary{
		UserID:            u.ID,
		Nickname:          u.Nickname,
		Coins:             u.Coins,
		TodayFocusMinutes: u.DailyFocusMinutes,
		TodayFeedCount:    u.DailyFeedCount,
		IsFocusingNow:     focusing,
	}, nil
}

func (p *PostgresStore) hasDualSyncOverlapTx(ctx context.Context, tx *sql.Tx, sess domain.FocusSession, finishTime time.Time) (bool, error) {
	if sess.CoupleID == nil {
		return false, nil
	}
	rows, err := tx.QueryContext(ctx, `
		SELECT started_at, ended_at, mode, target_minutes, status FROM focus_sessions
		WHERE couple_id = $1 AND user_id <> $2 AND id <> $3 AND status <> 'aborted'`,
		*sess.CoupleID, sess.UserID, sess.ID,
	)
	if err != nil {
		return false, err
	}
	defer rows.Close()

	for rows.Next() {
		var other domain.FocusSession
		var otherEnd sql.NullTime
		if err := rows.Scan(&other.StartedAt, &otherEnd, &other.Mode, &other.TargetMinutes, &other.Status); err != nil {
			return false, err
		}
		if otherEnd.Valid {
			other.EndedAt = &otherEnd.Time
		}
		if domain.HasEffectiveFocusOverlap(sess, other, finishTime) {
			return true, nil
		}
	}
	return false, rows.Err()
}

func generateUniqueInviteCodeTx(ctx context.Context, tx *sql.Tx) (string, error) {
	buf := make([]byte, 3)
	for i := 0; i < 10; i++ {
		if _, err := rand.Read(buf); err != nil {
			return "", err
		}
		code := "MEOW" + strings.ToUpper(hex.EncodeToString(buf))
		var exists bool
		if err := tx.QueryRowContext(ctx, `SELECT EXISTS(SELECT 1 FROM couples WHERE invite_code = $1)`, code).Scan(&exists); err != nil {
			return "", err
		}
		if !exists {
			return code, nil
		}
	}
	return "", fmt.Errorf("failed to allocate unique invite code")
}

type rowScanner interface {
	Scan(dest ...any) error
}

func scanUser(row rowScanner) (domain.User, error) {
	var u domain.User
	err := row.Scan(
		&u.ID, &u.Nickname, &u.AvatarURL, &u.Coins,
		&u.DailyFocusMinutes, &u.DailyCoinMinutes, &u.DailyCoinDate,
		&u.DailyFeedCount, &u.DailyPetCount, &u.CreatedAt,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return domain.User{}, ErrNotFound
	}
	return u, err
}

func scanCouple(row rowScanner) (domain.Couple, error) {
	var cp domain.Couple
	var userB, unbindBy sql.NullInt64
	var unbindAt sql.NullTime
	err := row.Scan(
		&cp.ID, &cp.UserAID, &userB, &cp.InviteCode, &cp.Status,
		&unbindBy, &unbindAt, &cp.CreatedAt,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return domain.Couple{}, ErrNotFound
	}
	if err != nil {
		return domain.Couple{}, err
	}
	if userB.Valid {
		v := userB.Int64
		cp.UserBID = &v
	}
	if unbindBy.Valid {
		v := unbindBy.Int64
		cp.UnbindRequestedBy = &v
	}
	if unbindAt.Valid {
		t := unbindAt.Time
		cp.UnbindEffectiveAt = &t
	}
	return cp, nil
}

func scanCat(row rowScanner) (domain.Cat, error) {
	var cat domain.Cat
	var vacUntil, lastNudge sql.NullTime
	err := row.Scan(
		&cat.ID, &cat.CoupleID, &cat.Name, &cat.Breed, &cat.Stage, &cat.Level,
		&cat.Exp, &cat.NextLevelExp, &cat.Satiety, &cat.Mood, &cat.VisualStatus,
		&vacUntil, &lastNudge, &cat.LastHungerTickAt, &cat.UpdatedAt,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return domain.Cat{}, ErrNotFound
	}
	if err != nil {
		return domain.Cat{}, err
	}
	if vacUntil.Valid {
		t := vacUntil.Time
		cat.VacationModeUntil = &t
	}
	if lastNudge.Valid {
		t := lastNudge.Time
		cat.LastNudgeAt = &t
	}
	return cat, nil
}

func scanFocusSession(row rowScanner) (domain.FocusSession, error) {
	var s domain.FocusSession
	var cid sql.NullInt64
	var endedAt sql.NullTime
	err := row.Scan(
		&s.ID, &s.UserID, &cid, &s.Tag, &s.Mode, &s.TargetMinutes,
		&s.ActualMinutes, &s.IsDualSync, &s.CoinsEarned, &s.SatietyDrain,
		&s.Status, &s.StartedAt, &endedAt,
	)
	if errors.Is(err, sql.ErrNoRows) {
		return domain.FocusSession{}, ErrNotFound
	}
	if err != nil {
		return domain.FocusSession{}, err
	}
	if cid.Valid {
		v := cid.Int64
		s.CoupleID = &v
	}
	if endedAt.Valid {
		t := endedAt.Time
		s.EndedAt = &t
	}
	return s, nil
}
