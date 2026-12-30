package store

import (
	"errors"
	"fmt"
	"reflect"
	"sync"
	"testing"
	"time"

	"github.com/wynxing/meow-focus/server/internal/domain"
)

func TestMemoryCatSurprises(t *testing.T) {
	testCatSurprises(t, NewMemoryStore())
}
func TestPostgresCatSurprises(t *testing.T) {
	testCatSurprises(t, openTestPostgresStore(t))
}
func testCatSurprises(t *testing.T, st Store) {
	t.Helper()
	suffix := fmt.Sprint(time.Now().UnixNano())
	user := func(name string) domain.User {
		u, err := st.LoginOrCreateUser(name + suffix)
		if err != nil {
			t.Fatal(err)
		}
		return u
	}
	a, b, c := user("surprise_a_"), user("surprise_b_"), user("surprise_c_")
	cp, _, err := st.AdoptAndCreateCouple(a.ID, "奶糖", "orange")
	if err != nil {
		t.Fatal(err)
	}
	album := func(uid int64) []string {
		t.Helper()
		dash, err := st.GetCoupleDashboard(uid)
		if err != nil {
			t.Fatal(err)
		}
		return dash.CatSurprises
	}
	if got := album(a.ID); got != nil {
		t.Fatalf("pending leaked %+v", got)
	}
	if _, _, err = st.PairByInviteCode(b.ID, cp.InviteCode); err != nil {
		t.Fatal(err)
	}
	if got := album(a.ID); got == nil || len(got) != 0 {
		t.Fatalf("empty album %+v", got)
	}
	start := func(uid int64) domain.FocusSession {
		t.Helper()
		sess, err := st.StartFocus(uid, "阅读", "countdown", 25)
		if err != nil {
			t.Fatal(err)
		}
		return sess
	}
	finish := func(sess domain.FocusSession, now time.Time) {
		t.Helper()
		if _, _, _, err := st.FinishFocus(sess.UserID, sess.ID, now); err != nil {
			t.Fatal(err)
		}
	}
	short := start(a.ID)
	finish(short, short.StartedAt.Add(time.Minute))
	canceled := start(b.ID)
	if _, err := st.AbortFocus(b.ID, canceled.ID); err != nil {
		t.Fatal(err)
	}
	if got := album(a.ID); len(got) != 0 {
		t.Fatalf("short or aborted got keepsake %+v", got)
	}
	one, two := start(a.ID), start(b.ID)
	// Even if the other countdown is still running, it is not a settled dual memory.
	finish(one, two.StartedAt.Add(25*time.Minute))
	first := album(a.ID)
	if len(first) != 1 || first[0] == domain.TogetherSurprise {
		t.Fatalf("first keepsake %+v", first)
	}
	if got := album(b.ID); !reflect.DeepEqual(first, got) {
		t.Fatalf("partner mismatch %v != %v", first, got)
	}
	previous, err := st.GetUser(a.ID)
	if err != nil {
		t.Fatal(err)
	}
	if _, _, _, err := st.FinishFocus(a.ID, one.ID, two.StartedAt.Add(25*time.Minute)); !errors.Is(err, ErrInvalidInput) {
		t.Fatalf("replay %v", err)
	}
	if got := album(a.ID); !reflect.DeepEqual(first, got) {
		t.Fatalf("replay changed collection %+v", got)
	}
	after, err := st.GetUser(a.ID)
	if err != nil || previous.Coins != after.Coins {
		t.Fatalf("replay or read changed currency %+v %v", after, err)
	}
	finish(two, two.StartedAt.Add(25*time.Minute))
	paired := album(a.ID)
	if len(paired) != 2 || paired[0] != domain.TogetherSurprise || paired[1] != first[0] {
		t.Fatalf("dual keepsake %+v", paired)
	}
	if got := album(b.ID); !reflect.DeepEqual(paired, got) {
		t.Fatalf("partner mismatch %+v", got)
	}
	if _, err = st.GetCoupleDashboard(c.ID); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("outsider %+v", err)
	}
	if _, err = st.RequestUnbind(a.ID, false); err != nil {
		t.Fatal(err)
	}
	if got := album(b.ID); got != nil {
		t.Fatalf("cooling leaked %+v", got)
	}
	if _, err = st.CancelUnbind(b.ID); err != nil {
		t.Fatal(err)
	}
	if got := album(a.ID); !reflect.DeepEqual(paired, got) {
		t.Fatalf("cancel cooling lost collection %+v", got)
	}
	old := start(a.ID)
	if _, err = st.RequestUnbind(a.ID, true); err != nil {
		t.Fatal(err)
	}
	if _, err = st.GetCoupleDashboard(b.ID); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("archived %+v", err)
	}
	next, _, err := st.AdoptAndCreateCouple(a.ID, "另一只", "calico")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err = st.PairByInviteCode(c.ID, next.InviteCode); err != nil {
		t.Fatal(err)
	}
	finish(old, old.StartedAt.Add(25*time.Minute))
	if got := album(c.ID); got == nil || len(got) != 0 {
		t.Fatalf("old focus leaked to new pair %+v", got)
	}
	// Race the two real settlements: the special item must be discovered once
	// even when both devices complete simultaneously.
	r1, r2 := start(a.ID), start(c.ID)
	end := r2.StartedAt.Add(25 * time.Minute)
	var wg sync.WaitGroup
	failures := make(chan error, 2)
	for _, s := range []domain.FocusSession{r1, r2} {
		wg.Add(1)
		go func(s domain.FocusSession) {
			defer wg.Done()
			_, _, _, err := st.FinishFocus(s.UserID, s.ID, end)
			failures <- err
		}(s)
	}
	wg.Wait()
	close(failures)
	for err := range failures {
		if err != nil {
			t.Fatal(err)
		}
	}
	got := album(c.ID)
	if len(got) != 2 || got[0] != domain.TogetherSurprise || got[1] == domain.TogetherSurprise {
		t.Fatalf("concurrent settlement not exactly one normal and one dual keepsake %+v", got)
	}
	if other := album(a.ID); !reflect.DeepEqual(got, other) {
		t.Fatalf("concurrent mismatch %+v %+v", got, other)
	}
}
