package store

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"reflect"
	"testing"
	"time"

	"github.com/wynxing/meow-focus/server/internal/domain"
)

func TestCompanionProjectionClosedContract(t *testing.T) {
	now := time.Date(2026, 12, 28, 8, 0, 0, 0, time.UTC)
	cat := domain.Cat{Breed: "orange", Satiety: 80, Mood: 80, VisualStatus: "energetic"}
	for breed := range domain.ValidBreeds {
		cat.Breed = breed
		v, err := companionProjection(1, cat, nil, now)
		if err != nil || v.Display.Breed != breed || v.Display.Vibe != "resting" || v.Display.ObservedAtMS != now.UnixMilli() || v.Display.Schema != 1 {
			t.Fatalf("invalid projection %+v %v", v, err)
		}
	}
	cat.Breed = "calico"
	cat.Mood = 92
	if v, err := companionProjection(1, cat, nil, now); err != nil || v.Display.Vibe != "playful" {
		t.Fatal("playful projection", v, err)
	}
	cat.Satiety = 20
	if v, err := companionProjection(1, cat, nil, now); err != nil || v.Display.Vibe != "needsCare" {
		t.Fatal("needs care takes priority over mood", v, err)
	}
	for _, invalid := range []domain.Cat{
		{Breed: "unknown", Mood: 90, Satiety: 80, VisualStatus: "energetic"},
		{Breed: "orange", Mood: 101, Satiety: 80, VisualStatus: "energetic"},
		{Breed: "orange", Mood: 90, Satiety: -1, VisualStatus: "energetic"},
		{Breed: "orange", Mood: 90, Satiety: 80, VisualStatus: "untrusted"},
	} {
		if _, err := companionProjection(1, invalid, nil, now); !errors.Is(err, ErrNotPaired) {
			t.Fatalf("invalid evidence accepted: %v", err)
		}
	}
	run := companionRun{CoupleID: 1, Recoverable: true, Mode: "countdown", TargetMinutes: 25, StartedAt: now.Add(-15 * time.Minute)}
	first, err := companionProjection(1, cat, &run, now)
	if err != nil || first.Display.FocusDeadlineMS == nil || *first.Display.FocusDeadlineMS != now.Add(10*time.Minute).UnixMilli() {
		t.Fatal("incorrect deadline", first, err)
	}
	overdue, err := companionProjection(1, cat, &run, now.Add(24*time.Hour))
	if err != nil || overdue.Display.FocusDeadlineMS == nil || *overdue.Display.FocusDeadlineMS != *first.Display.FocusDeadlineMS {
		t.Fatal("overdue read extended or settled original deadline")
	}
	for _, alter := range []func(*companionRun){
		func(r *companionRun) { r.CoupleID = 2 },
		func(r *companionRun) { r.Recoverable = false },
		func(r *companionRun) { r.Mode = "stopwatch" },
		func(r *companionRun) { r.TargetMinutes = 9 },
		func(r *companionRun) { r.TargetMinutes = 121 },
		func(r *companionRun) { r.StartedAt = now.Add(time.Millisecond) },
		func(r *companionRun) { r.StartedAt = time.Time{} },
		func(r *companionRun) { r.Ended = true },
	} {
		bad := run
		alter(&bad)
		v, err := companionProjection(1, cat, &bad, now)
		if err != nil || v.Display.FocusDeadlineMS != nil {
			t.Fatalf("untrusted timer escaped: %+v %v", v.Display, err)
		}
	}
	data, err := json.Marshal(first)
	if err != nil || string(data) != "{}" {
		t.Fatal("internal observation scope serialized")
	}
}

func TestMemoryCompanionSnapshot(t *testing.T) {
	testCompanionSnapshot(t, NewMemoryStore())
}
func TestPostgresCompanionSnapshot(t *testing.T) {
	testCompanionSnapshot(t, openTestPostgresStore(t))
}

// Inspect directly: normal dashboard/GetUser calls can mutate decay/reset.
func rawCompanionState(t *testing.T, st Store, uid, cid int64) []any {
	t.Helper()
	switch s := st.(type) {
	case *MemoryStore:
		s.mu.RLock()
		defer s.mu.RUnlock()
		c, u := s.cats[cid], s.users[uid]
		return []any{c.Satiety, c.Mood, c.Level, c.Exp, c.VisualStatus, c.LastHungerTickAt, c.UpdatedAt,
			u.Coins, u.DailyFocusMinutes, u.DailyCoinMinutes, u.DailyCoinDate, u.DailyFeedCount, u.DailyPetCount}
	case *PostgresStore:
		var satiety, mood, level, exp, coins, focus, coin, feed, pet int
		var status, day string
		var tick, updated time.Time
		if err := s.db.QueryRow(`SELECT cat.satiety, cat.mood, cat.level,cat.exp,cat.visual_status,cat.last_hunger_tick_at,cat.updated_at,
			u.coins,u.daily_focus_minutes,u.daily_coin_minutes,u.daily_coin_date::text,u.daily_feed_count,u.daily_pet_count
			FROM cats cat CROSS JOIN users u WHERE cat.couple_id=$1 AND u.id=$2`, cid, uid).
			Scan(&satiety, &mood, &level, &exp, &status, &tick, &updated, &coins, &focus, &coin, &day, &feed, &pet); err != nil {
			t.Fatal(err)
		}
		return []any{satiety, mood, level, exp, status, tick, updated, coins, focus, coin, day, feed, pet}
	default:
		t.Fatal("unexpected fixture store")
		return nil
	}
}
func testCompanionSnapshot(t *testing.T, st Store) {
	t.Helper()
	ctx := context.Background()
	suffix := fmt.Sprintf("%d", time.Now().UnixNano())
	user := func(s string) int64 {
		u, err := st.LoginOrCreateUser("companion-" + s + suffix)
		if err != nil {
			t.Fatal(err)
		}
		return u.ID
	}
	a, b, c := user("a"), user("b"), user("c")
	cp, _, err := st.AdoptAndCreateCouple(a, "fixture cat name", "calico")
	if err != nil {
		t.Fatal(err)
	}
	read := func(uid int64, at time.Time, wantErr bool) CompanionObservation {
		t.Helper()
		v, e := st.ObserveCompanion(ctx, uid, at)
		if wantErr {
			if !errors.Is(e, ErrNotPaired) {
				t.Fatalf("expected unavailable: %v", e)
			}
			return v
		}
		if e != nil {
			t.Fatal(e)
		}
		if v.CoupleID <= 0 || v.Display.Schema != 1 || v.Display.ObservedAtMS != at.UnixMilli() {
			t.Fatalf("bad display %+v", v)
		}
		return v
	}
	now := time.Now().UTC()
	read(a, now, true)
	read(c, now, true)
	if _, _, err = st.PairByInviteCode(b, cp.InviteCode); err != nil {
		t.Fatal(err)
	}
	if v := read(a, now, false); v.Display.Breed != "calico" || v.Display.FocusDeadlineMS != nil {
		t.Fatalf("initial %+v", v)
	}
	partner, created, err := st.StartFocusRecoverable(b, "private partner label", "countdown", 40, "companion-partner-0001")
	if err != nil || !created {
		t.Fatal(err)
	}
	now = time.Now().UTC()
	if v := read(a, now, false); v.Display.FocusDeadlineMS != nil {
		t.Fatal("partner focus leaked")
	}
	if v := read(b, now, false); v.Display.FocusDeadlineMS == nil || *v.Display.FocusDeadlineMS != partner.StartedAt.Add(40*time.Minute).UnixMilli() {
		t.Fatalf("wrong partner own timer %+v", v)
	}
	legacy, err := st.StartFocus(a, "legacy private label", "countdown", 10)
	if err != nil {
		t.Fatal(err)
	}
	if v := read(a, time.Now().UTC(), false); v.Display.FocusDeadlineMS != nil {
		t.Fatal("legacy focus projected")
	}
	if _, err = st.AbortFocus(a, legacy.ID); err != nil {
		t.Fatal(err)
	}
	watch, created, err := st.StartFocusRecoverable(a, "private stopwatch", "stopwatch", 10, "companion-stopwatch-01")
	if err != nil || !created {
		t.Fatal(err)
	}
	if v := read(a, time.Now().UTC(), false); v.Display.FocusDeadlineMS != nil {
		t.Fatal("stopwatch falsely shown as countdown")
	}
	if _, err = st.AbortFocus(a, watch.ID); err != nil {
		t.Fatal(err)
	}
	run, created, err := st.StartFocusRecoverable(a, "private own label", "countdown", 25, "companion-my-run-0001")
	if err != nil || !created {
		t.Fatal(err)
	}
	before := rawCompanionState(t, st, a, cp.ID)
	want := run.StartedAt.Add(25 * time.Minute).UnixMilli()
	for _, at := range []time.Time{run.StartedAt, run.StartedAt.Add(time.Minute), run.StartedAt.Add(25 * time.Minute), run.StartedAt.Add(72 * time.Hour)} {
		v := read(a, at, false)
		if v.CoupleID != cp.ID || v.Display.FocusDeadlineMS == nil || *v.Display.FocusDeadlineMS != want {
			t.Fatalf("deadline changed %+v", v)
		}
	}
	if v := read(a, run.StartedAt.Add(-time.Second), false); v.Display.FocusDeadlineMS != nil {
		t.Fatal("future focus projected")
	}
	if after := rawCompanionState(t, st, a, cp.ID); !reflect.DeepEqual(before, after) {
		t.Fatalf("read caused state change %v -> %v", before, after)
	}
	if sess, e := st.GetFocusSession(a, run.ID); e != nil || sess.Status != "running" || sess.CoinsEarned != 0 || sess.EndedAt != nil {
		t.Fatalf("read settled timer %+v %v", sess, e)
	}
	// Cooling is unavailable for both; canceling cooling restores the same
	// current household, but an archived household never resurfaces.
	if _, err = st.RequestUnbind(a, false); err != nil {
		t.Fatal(err)
	}
	read(a, time.Now().UTC(), true)
	read(b, time.Now().UTC(), true)
	if _, err = st.CancelUnbind(a); err != nil {
		t.Fatal(err)
	}
	if v := read(a, time.Now().UTC(), false); v.Display.FocusDeadlineMS == nil || *v.Display.FocusDeadlineMS != want {
		t.Fatal("cancel unbind reset original deadline")
	}
	if _, err = st.RequestUnbind(a, true); err != nil {
		t.Fatal(err)
	}
	read(a, time.Now().UTC(), true)
	read(b, time.Now().UTC(), true)
	newCP, _, err := st.AdoptAndCreateCouple(a, "new fixture", "siamese")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err = st.PairByInviteCode(c, newCP.InviteCode); err != nil {
		t.Fatal(err)
	}
	for _, uid := range []int64{a, c} {
		v := read(uid, time.Now().UTC(), false)
		if v.CoupleID != newCP.ID || v.Display.Breed != "siamese" || v.Display.FocusDeadlineMS != nil {
			t.Fatalf("old home/focus leaked %+v", v)
		}
	}
	if _, err = st.AbortFocus(a, run.ID); err != nil {
		t.Fatal(err)
	}
	fresh, created, err := st.StartFocusRecoverable(a, "fresh", "countdown", 10, "companion-new-home-01")
	if err != nil || !created {
		t.Fatal(err)
	}
	if _, _, _, err = st.FinishFocus(a, fresh.ID, fresh.StartedAt.Add(10*time.Minute)); err != nil {
		t.Fatal(err)
	}
	if v := read(a, time.Now().UTC(), false); v.Display.FocusDeadlineMS != nil {
		t.Fatal("completed timer projected")
	}
}
