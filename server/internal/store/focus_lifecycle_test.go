package store

import (
	"errors"
	"fmt"
	"testing"
	"time"
)

func TestMemoryFocusAbortPreservesFinalizedSession(t *testing.T) {
	testFocusAbortPreservesFinalizedSession(t, NewMemoryStore())
}

func TestPostgresFocusAbortPreservesFinalizedSession(t *testing.T) {
	testFocusAbortPreservesFinalizedSession(t, openTestPostgresStore(t))
}

func testFocusAbortPreservesFinalizedSession(t *testing.T, st Store) {
	t.Helper()
	user, err := st.LoginOrCreateUser(fmt.Sprintf("focus_state_%d", time.Now().UnixNano()))
	if err != nil {
		t.Fatal(err)
	}
	other, err := st.LoginOrCreateUser(fmt.Sprintf("focus_other_%d", time.Now().UnixNano()))
	if err != nil {
		t.Fatal(err)
	}

	couple, _, err := st.AdoptAndCreateCouple(user.ID, "团子", "orange")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err := st.PairByInviteCode(other.ID, couple.InviteCode); err != nil {
		t.Fatal(err)
	}

	started, err := st.StartFocus(user.ID, "学习", "countdown", 25)
	if err != nil {
		t.Fatal(err)
	}
	partnerSession, err := st.StartFocus(other.ID, "阅读", "countdown", 25)
	if err != nil {
		t.Fatal(err)
	}
	finishAt := partnerSession.StartedAt.Add(25 * time.Minute)
	completed, rewardedUser, _, err := st.FinishFocus(user.ID, started.ID, finishAt)
	if err != nil || completed.Status != "completed" || completed.CoinsEarned != 37 || !completed.IsDualSync {
		t.Fatalf("finish: session=%+v err=%v", completed, err)
	}
	if _, err := st.AbortFocus(other.ID, started.ID); !errors.Is(err, ErrForbidden) {
		t.Fatalf("unexpected other-user abort error: %v", err)
	}
	if _, err := st.AbortFocus(user.ID, started.ID); !errors.Is(err, ErrInvalidInput) {
		t.Fatalf("completed session must not be aborted: %v", err)
	}
	partnerFinished, _, _, err := st.FinishFocus(other.ID, partnerSession.ID, finishAt)
	if err != nil || partnerFinished.CoinsEarned != 37 || !partnerFinished.IsDualSync {
		t.Fatalf("late abort must preserve partner's overlap and bonus: session=%+v err=%v", partnerFinished, err)
	}
	if _, _, _, err := st.FinishFocus(user.ID, started.ID, started.StartedAt.Add(30*time.Minute)); !errors.Is(err, ErrInvalidInput) {
		t.Fatalf("duplicate finish must not award coins: %v", err)
	}
	after, err := st.GetUser(user.ID)
	if err != nil || after.Coins != rewardedUser.Coins || (after.DailyCoinDate == rewardedUser.DailyCoinDate && after.DailyFocusMinutes != rewardedUser.DailyFocusMinutes) {
		t.Fatalf("late request changed rewards: user=%+v err=%v", after, err)
	}

	next, err := st.StartFocus(user.ID, "学习", "countdown", 25)
	if err != nil {
		t.Fatal(err)
	}
	aborted, err := st.AbortFocus(user.ID, next.ID)
	if err != nil || aborted.Status != "aborted" || aborted.EndedAt == nil {
		t.Fatalf("abort: session=%+v err=%v", aborted, err)
	}
	again, err := st.AbortFocus(user.ID, next.ID)
	if err != nil || again.EndedAt == nil || !again.EndedAt.Equal(*aborted.EndedAt) || again.Status != "aborted" {
		t.Fatalf("repeated abort must preserve terminal state and original timestamp: session=%+v err=%v", again, err)
	}
	if _, _, _, err := st.FinishFocus(user.ID, next.ID, next.StartedAt.Add(25*time.Minute)); !errors.Is(err, ErrInvalidInput) {
		t.Fatalf("aborted session must not be rewarded: %v", err)
	}
}

func TestMemoryDelayedFocusSettlement(t *testing.T) {
	testDelayedFocusSettlement(t, NewMemoryStore())
}
func TestPostgresDelayedFocusSettlement(t *testing.T) {
	testDelayedFocusSettlement(t, openTestPostgresStore(t))
}
func testDelayedFocusSettlement(t *testing.T, st Store) {
	t.Helper()
	user, err := st.LoginOrCreateUser(fmt.Sprintf("focus_delay_%d", time.Now().UnixNano()))
	if err != nil {
		t.Fatal(err)
	}
	started, err := st.StartFocus(user.ID, "学习", "countdown", 15)
	if err != nil {
		t.Fatal(err)
	}
	ended := started.StartedAt.Add(95 * time.Minute)
	session, rewarded, _, err := st.FinishFocus(user.ID, started.ID, ended)
	if err != nil {
		t.Fatal(err)
	}
	if session.ActualMinutes != 15 || session.CoinsEarned != 15 || session.SatietyDrain != 7 || rewarded.Coins != 15 {
		t.Fatalf("late countdown overcredited: session=%+v user=%+v", session, rewarded)
	}
	if session.EndedAt == nil || session.EndedAt.Sub(ended).Abs() > time.Microsecond {
		t.Fatalf("settlement receipt timestamp lost: %+v", session)
	}
	week, err := st.GetFocusWeek(user.ID, ended.Add(time.Second))
	if err != nil {
		t.Fatal(err)
	}
	minutes, coins := 0, 0
	for _, day := range week.Days {
		minutes += day.Minutes
		coins += day.Coins
	}
	if minutes != 15 || coins != 15 {
		t.Fatalf("weekly stats overcredited: %+v", week)
	}
}

func TestMemoryFinishAbortRace(t *testing.T) {
	testFinishAbortRace(t, NewMemoryStore())
}

func TestPostgresFinishAbortRace(t *testing.T) {
	testFinishAbortRace(t, openTestPostgresStore(t))
}

func testFinishAbortRace(t *testing.T, st Store) {
	t.Helper()
	user, err := st.LoginOrCreateUser(fmt.Sprintf("focus_race_%d", time.Now().UnixNano()))
	if err != nil {
		t.Fatal(err)
	}
	started, err := st.StartFocus(user.ID, "学习", "countdown", 25)
	if err != nil {
		t.Fatal(err)
	}
	gate := make(chan struct{})
	finished := make(chan error, 1)
	aborted := make(chan error, 1)
	go func() {
		<-gate
		_, _, _, err := st.FinishFocus(user.ID, started.ID, started.StartedAt.Add(25*time.Minute))
		finished <- err
	}()
	go func() { <-gate; _, err := st.AbortFocus(user.ID, started.ID); aborted <- err }()
	close(gate)
	finishErr, abortErr := <-finished, <-aborted
	expectedCoins := 0
	switch {
	case finishErr == nil && errors.Is(abortErr, ErrInvalidInput):
		expectedCoins = 25
	case abortErr == nil && errors.Is(finishErr, ErrInvalidInput):
		expectedCoins = 0
	default:
		t.Fatalf("terminal transitions must be mutually exclusive: finish=%v abort=%v", finishErr, abortErr)
	}
	after, err := st.GetUser(user.ID)
	if err != nil || after.Coins != expectedCoins {
		t.Fatalf("unexpected race balance: %+v err=%v", after, err)
	}
}
