package store

import (
	"errors"
	"fmt"
	"testing"
	"time"

	"github.com/wynxing/meow-focus/server/internal/domain"
)

func TestMemorySharedGoalLifecycle(t *testing.T) { testSharedGoalLifecycle(t, NewMemoryStore()) }
func TestPostgresSharedGoalLifecycle(t *testing.T) {
	testSharedGoalLifecycle(t, openTestPostgresStore(t))
}

func goalTestClock(t time.Time) func() time.Time { return func() time.Time { return t } }

func testSharedGoalLifecycle(t *testing.T, st Store) {
	t.Helper()
	suffix := fmt.Sprintf("%d", time.Now().UnixNano())
	a, err := st.LoginOrCreateUser("goal_a_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	b, err := st.LoginOrCreateUser("goal_b_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	outsider, err := st.LoginOrCreateUser("goal_other_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	cp, _, err := st.AdoptAndCreateCouple(a.ID, "奶糖", "orange")
	if err != nil {
		t.Fatal(err)
	}
	now := time.Now().UTC()
	proposal := SharedGoalCommand{RequestID: "shared-goal-propose-0001", CoupleID: cp.ID, ExpectedRevision: 0, Action: "propose", TargetMinutes: 40, Timezone: "Asia/Shanghai"}
	if _, err = st.GetSharedGoal(a.ID, now); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("pending goal read: %v", err)
	}
	if _, err = st.ApplySharedGoal(a.ID, proposal, goalTestClock(now)); !errors.Is(err, ErrForbidden) {
		t.Fatalf("pending goal write: %v", err)
	}
	if _, _, err = st.PairByInviteCode(b.ID, cp.InviteCode); err != nil {
		t.Fatal(err)
	}
	if _, err = st.GetSharedGoal(outsider.ID, now); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("outsider read %v", err)
	}
	if _, err = st.ApplySharedGoal(outsider.ID, proposal, goalTestClock(now)); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("outsider write %v", err)
	}
	if g, err := st.GetSharedGoal(a.ID, now); err != nil || g.State != "none" || g.Revision != 0 || g.Progress != nil {
		t.Fatalf("initial %+v %v", g, err)
	}

	// Past personal record settled before consent is not surfaced. The end
	// clock is injected for the test; real start time precedes activation.
	old, err := st.StartFocus(a.ID, "学习", "countdown", 10)
	if err != nil {
		t.Fatal(err)
	}
	if _, _, _, err = st.FinishFocus(a.ID, old.ID, old.StartedAt.Add(10*time.Minute)); err != nil {
		t.Fatal(err)
	}
	now = time.Now().UTC()
	invalid := proposal
	invalid.Timezone = "Local"
	if _, err = st.ApplySharedGoal(a.ID, invalid, goalTestClock(now)); !errors.Is(err, ErrInvalidInput) {
		t.Fatalf("invalid zone %v", err)
	}
	future := proposal
	future.RequestID = "shared-goal-future-0001"
	future.ExpectedRevision = 1
	rejected, err := st.ApplySharedGoal(a.ID, future, goalTestClock(now))
	if err != nil || rejected.Outcome != "conflict" || rejected.Revision != 0 {
		t.Fatalf("future precondition %+v %v", rejected, err)
	}
	r, err := st.ApplySharedGoal(a.ID, proposal, goalTestClock(now))
	if err != nil || r.Outcome != "applied" || r.Revision != 1 {
		t.Fatalf("propose %+v %v", r, err)
	}
	if again, err := st.ApplySharedGoal(a.ID, future, goalTestClock(now)); err != nil || again != rejected {
		t.Fatalf("old rejected intent unexpectedly applied %+v %v", again, err)
	}
	if got, err := st.GetSharedGoalReceipt(a.ID, cp.ID, proposal.RequestID); err != nil || got != r {
		t.Fatalf("lost response receipt %+v %v", got, err)
	}
	if _, err := st.GetSharedGoalReceipt(b.ID, cp.ID, proposal.RequestID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("partner receipt scope %v", err)
	}

	changed := proposal
	changed.TargetMinutes = 55
	if _, err := st.ApplySharedGoal(a.ID, changed, goalTestClock(now)); !errors.Is(err, ErrInvalidInput) {
		t.Fatalf("payload reuse %v", err)
	}
	for _, uid := range []int64{a.ID, b.ID} {
		g, err := st.GetSharedGoal(uid, now.Add(time.Hour))
		if err != nil || g.State != "proposed" || g.ProposedBy != a.ID || g.TargetMinutes != 40 || g.Timezone != "Asia/Shanghai" || g.Progress != nil || g.ActiveFrom != nil {
			t.Fatalf("before mutual opt-in %+v %v", g, err)
		}
	}
	confirm := SharedGoalCommand{RequestID: "shared-goal-confirm-0001", CoupleID: cp.ID, ExpectedRevision: 1, Action: "confirm"}
	if self, err := st.ApplySharedGoal(a.ID, confirm, goalTestClock(now)); err != nil || self.Outcome != "not_allowed" || self.Revision != 1 {
		t.Fatalf("self approval %+v %v", self, err)
	}
	// Both retries use the same proposal revision. Two concurrent requests
	// must produce one immutable receipt and a single activation boundary.
	type receiptResult struct {
		r   SharedGoalReceipt
		err error
	}
	gate := make(chan struct{})
	out := make(chan receiptResult, 2)
	activation := time.Now().UTC()
	for i := 0; i < 2; i++ {
		go func() {
			<-gate
			r, e := st.ApplySharedGoal(b.ID, confirm, goalTestClock(activation))
			out <- receiptResult{r, e}
		}()
	}
	close(gate)
	x, y := <-out, <-out
	if x.err != nil || y.err != nil || x.r != y.r || x.r.Outcome != "applied" || x.r.Revision != 2 {
		t.Fatalf("concurrent confirm %+v %+v", x, y)
	}
	if g, err := st.GetSharedGoal(a.ID, activation.Add(time.Hour)); err != nil || g.State != "active" || g.ActiveFrom == nil || g.Progress == nil || g.Progress.TotalMinutes != 0 {
		t.Fatalf("historic contribution leak %+v %v", g, err)
	}
	// Ensure new real start times follow activation even at microsecond storage
	// precision. No wall-clock waiting for the test's simulated completion.
	time.Sleep(2 * time.Millisecond)
	sa, err := st.StartFocus(a.ID, "学习", "countdown", 25)
	if err != nil {
		t.Fatal(err)
	}
	sb, err := st.StartFocus(b.ID, "阅读", "countdown", 25)
	if err != nil {
		t.Fatal(err)
	}
	end := sb.StartedAt.Add(25 * time.Minute)
	if _, ua, _, err := st.FinishFocus(a.ID, sa.ID, end); err != nil || ua.ID != a.ID {
		t.Fatalf("settle A %+v %v", ua, err)
	}
	if _, ub, _, err := st.FinishFocus(b.ID, sb.ID, end); err != nil || ub.ID != b.ID {
		t.Fatalf("settle B %+v %v", ub, err)
	}
	// A canceled session and unrelated account cannot add progress.
	aborted, err := st.StartFocus(a.ID, "阅读", "countdown", 25)
	if err != nil {
		t.Fatal(err)
	}
	if _, err = st.AbortFocus(a.ID, aborted.ID); err != nil {
		t.Fatal(err)
	}
	if running, err := st.StartFocus(b.ID, "阅读", "countdown", 25); err != nil || running.Status != "running" {
		t.Fatalf("start running %+v %v", running, err)
	}
	balances := map[int64]int{}
	for _, uid := range []int64{a.ID, b.ID} {
		u, err := st.GetUser(uid)
		if err != nil {
			t.Fatal(err)
		}
		balances[uid] = u.Coins
		g, err := st.GetSharedGoal(uid, end.Add(time.Second))
		if err != nil || g.Progress == nil || g.Progress.TotalMinutes != 50 || g.Progress.SelfMinutes != 25 || !g.Progress.Reached || g.Revision != 2 {
			t.Fatalf("current settled progress user=%d %+v %v", uid, g, err)
		}
		// Mutating a returned timestamp cannot change stored consent.
		*g.ActiveFrom = end.Add(time.Hour)
	}
	for uid, coins := range balances {
		u, err := st.GetUser(uid)
		if err != nil || u.Coins != coins {
			t.Fatalf("goal read changed coins %+v %v", u, err)
		}
	}

	pause := SharedGoalCommand{RequestID: "shared-goal-pause-000001", CoupleID: cp.ID, ExpectedRevision: 2, Action: "pause"}
	if r, err := st.ApplySharedGoal(b.ID, pause, goalTestClock(end.Add(time.Second))); err != nil || r.Outcome != "applied" || r.Revision != 3 {
		t.Fatalf("pause %+v %v", r, err)
	}
	if g, err := st.GetSharedGoal(a.ID, end); err != nil || g.Progress != nil || g.State != "paused" || g.ActiveFrom != nil {
		t.Fatalf("paused shared data %+v %v", g, err)
	}
	if r, err := st.ApplySharedGoal(b.ID, confirm, goalTestClock(end.Add(time.Second))); err != nil || r != x.r {
		t.Fatalf("late receipt %+v %v", r, err)
	}
	if g, err := st.GetSharedGoal(a.ID, end); err != nil || g.State != "paused" {
		t.Fatalf("late confirm reactivated %+v %v", g, err)
	}
	proposal2 := SharedGoalCommand{RequestID: "shared-goal-propose-0002", CoupleID: cp.ID, ExpectedRevision: 3, Action: "propose", TargetMinutes: 60, Timezone: "America/New_York"}
	if r, err := st.ApplySharedGoal(b.ID, proposal2, goalTestClock(end.Add(time.Second))); err != nil || r.Revision != 4 || r.Outcome != "applied" {
		t.Fatalf("resume proposal %+v %v", r, err)
	}
	if g, err := st.GetSharedGoal(a.ID, end); err != nil || g.State != "proposed" || g.Progress != nil {
		t.Fatalf("change auto-enabled %+v %v", g, err)
	}
	confirm2 := SharedGoalCommand{RequestID: "shared-goal-confirm-0002", CoupleID: cp.ID, ExpectedRevision: 4, Action: "confirm"}
	if r, err := st.ApplySharedGoal(a.ID, confirm2, goalTestClock(end.Add(2*time.Second))); err != nil || r.Outcome != "applied" || r.Revision != 5 {
		t.Fatalf("new consent %+v %v", r, err)
	}
	if g, err := st.GetSharedGoal(b.ID, end.Add(3*time.Second)); err != nil || g.Progress == nil || g.Progress.TotalMinutes != 0 || g.Timezone != "America/New_York" {
		t.Fatalf("old window leak %+v %v", g, err)
	}

	// Cooling withdraws goal consent atomically, even if unbind is canceled.
	if _, err = st.RequestUnbind(a.ID, false); err != nil {
		t.Fatal(err)
	}
	if _, err = st.GetSharedGoal(b.ID, end); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("cooling read %v", err)
	}
	if _, err = st.ApplySharedGoal(a.ID, confirm2, goalTestClock(end)); !errors.Is(err, ErrForbidden) {
		t.Fatalf("cooling receipt %v", err)
	}
	if _, err := st.GetSharedGoalReceipt(a.ID, cp.ID, proposal.RequestID); !errors.Is(err, ErrForbidden) {
		t.Fatalf("cooling read receipt %v", err)
	}

	if _, err = st.CancelUnbind(a.ID); err != nil {
		t.Fatal(err)
	}
	if g, err := st.GetSharedGoal(b.ID, end); err != nil || g.State != "paused" || g.Revision != 6 || g.Progress != nil || g.ActiveFrom != nil {
		t.Fatalf("cancelunbinding revived consent %+v %v", g, err)
	}
	if _, err = st.RequestUnbind(b.ID, true); err != nil {
		t.Fatal(err)
	}
	if _, err = st.GetSharedGoal(a.ID, end); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("archived goal %v", err)
	}
	cp2, _, err := st.AdoptAndCreateCouple(a.ID, "新猫", "calico")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err = st.PairByInviteCode(outsider.ID, cp2.InviteCode); err != nil {
		t.Fatal(err)
	}
	if g, err := st.GetSharedGoal(a.ID, end); err != nil || g.CoupleID != cp2.ID || g.State != "none" || g.Progress != nil || g.Revision != 0 {
		t.Fatalf("archived household contribution leak %+v %v", g, err)
	}
	if _, err := st.GetSharedGoalReceipt(a.ID, cp.ID, proposal.RequestID); !errors.Is(err, ErrForbidden) {
		t.Fatalf("archived receipt access %v", err)
	}
	if _, err := st.GetSharedGoalReceipt(a.ID, cp2.ID, proposal.RequestID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("receipt leaked into new household %v", err)
	}

	if _, err = st.ApplySharedGoal(a.ID, proposal, goalTestClock(end)); !errors.Is(err, ErrForbidden) {
		t.Fatalf("old couple command %v", err)
	}
}

func TestSharedGoalCalendarAndConsentWindow(t *testing.T) {
	zone, err := goalLocation("America/New_York")
	if err != nil {
		t.Fatal(err)
	}
	// Autumn transition: overlapping wall-clock hours still form one calendar
	// date; completion timestamps are absolute instants, not local offsets.
	consent := time.Date(2026, 11, 1, 4, 0, 0, 0, time.UTC)
	now := time.Date(2026, 11, 2, 4, 30, 0, 0, time.UTC) // Nov 1 23:30 New York
	g := SharedGoalView{CoupleID: 1, Revision: 2, State: "active", TargetMinutes: 30, Timezone: zone.String(), ProposedBy: 1, ActiveFrom: &consent}
	partner := int64(2)
	cp := domain.Couple{ID: 1, UserAID: 1, UserBID: &partner, Status: "active"}
	progress, loc, _, err := makeGoalProgress(g, now)
	if err != nil || progress.Date != "2026-11-01" {
		t.Fatalf("shared date %+v %v", progress, err)
	}
	add := func(uid, home int64, start, end time.Time, status string, minutes int) {
		s := domain.FocusSession{UserID: uid, CoupleID: &home, StartedAt: start, EndedAt: &end, Status: status, ActualMinutes: minutes}
		addGoalSession(progress, g, cp, 1, loc, s, now)
	}
	add(1, 1, consent.Add(-time.Minute), consent.Add(10*time.Minute), "completed", 10) // no retrospective consent
	add(1, 1, time.Date(2026, 11, 1, 5, 0, 0, 0, time.UTC), time.Date(2026, 11, 1, 5, 25, 0, 0, time.UTC), "completed", 25)
	add(2, 1, time.Date(2026, 11, 1, 6, 0, 0, 0, time.UTC), time.Date(2026, 11, 1, 6, 10, 0, 0, time.UTC), "completed", 10)
	add(2, 1, now.Add(-10*time.Minute), now.Add(time.Minute), "completed", 10) // future
	add(3, 1, consent, consent.Add(15*time.Minute), "completed", 15)           // outsider
	add(2, 2, consent, consent.Add(15*time.Minute), "completed", 15)           // other household
	add(2, 1, consent, consent.Add(15*time.Minute), "aborted", 15)
	if progress.TotalMinutes != 35 || progress.SelfMinutes != 25 || !progress.Reached {
		t.Fatalf("DST/consent filter %+v", progress)
	}
	next, _, _, err := makeGoalProgress(g, now.Add(time.Hour))
	if err != nil || next.Date != "2026-11-02" || next.TotalMinutes != 0 {
		t.Fatalf("new day %+v %v", next, err)
	}
}

func TestMemoryGoalCompetingProposals(t *testing.T) { testGoalCompetingProposals(t, NewMemoryStore()) }
func TestPostgresGoalCompetingProposals(t *testing.T) {
	testGoalCompetingProposals(t, openTestPostgresStore(t))
}
func testGoalCompetingProposals(t *testing.T, st Store) {
	t.Helper()
	suffix := fmt.Sprintf("%d", time.Now().UnixNano())
	a, err := st.LoginOrCreateUser("goal_race_a_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	b, err := st.LoginOrCreateUser("goal_race_b_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	cp, _, err := st.AdoptAndCreateCouple(a.ID, "猫", "orange")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err = st.PairByInviteCode(b.ID, cp.InviteCode); err != nil {
		t.Fatal(err)
	}
	type result struct {
		uid int64
		r   SharedGoalReceipt
		err error
	}
	out := make(chan result, 2)
	gate := make(chan struct{})
	for i, uid := range []int64{a.ID, b.ID} {
		cmd := SharedGoalCommand{RequestID: fmt.Sprintf("goal-race-proposal-%d", i), CoupleID: cp.ID, ExpectedRevision: 0, Action: "propose", TargetMinutes: 20 + i*10, Timezone: "Asia/Shanghai"}
		go func(uid int64, cmd SharedGoalCommand) {
			<-gate
			r, err := st.ApplySharedGoal(uid, cmd, nil)
			out <- result{uid, r, err}
		}(uid, cmd)
	}
	close(gate)
	x, y := <-out, <-out
	if x.err != nil || y.err != nil || ((x.r.Outcome == "applied") == (y.r.Outcome == "applied")) {
		t.Fatalf("competing proposals %+v %+v", x, y)
	}
	winner := x
	if y.r.Outcome == "applied" {
		winner = y
	}
	g, err := st.GetSharedGoal(a.ID, time.Now().UTC())
	if err != nil || g.Revision != 1 || g.State != "proposed" || g.Progress != nil || g.ProposedBy != winner.uid {
		t.Fatalf("wrong winning proposal %+v %v", g, err)
	}
}
