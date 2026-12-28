package store

import (
	"errors"
	"fmt"
	"testing"
	"time"
)

func TestMemoryRecoverableFocus(t *testing.T)   { testRecoverableFocus(t, NewMemoryStore()) }
func TestPostgresRecoverableFocus(t *testing.T) { testRecoverableFocus(t, openTestPostgresStore(t)) }

func testRecoverableFocus(t *testing.T, st Store) {
	t.Helper()
	a, err := st.LoginOrCreateUser(fmt.Sprintf("recovery_a_%d", time.Now().UnixNano()))
	if err != nil {
		t.Fatal(err)
	}
	b, err := st.LoginOrCreateUser(fmt.Sprintf("recovery_b_%d", time.Now().UnixNano()))
	if err != nil {
		t.Fatal(err)
	}
	const key = "test-request-key-001"
	const another = "test-request-key-002"
	type result struct {
		id      int64
		created bool
		err     error
	}
	gate := make(chan struct{})
	out := make(chan result, 2)
	for i := 0; i < 2; i++ {
		go func() {
			<-gate
			s, created, err := st.StartFocusRecoverable(a.ID, "学习", "countdown", 25, key)
			out <- result{s.ID, created, err}
		}()
	}
	close(gate)
	first, second := <-out, <-out
	if first.err != nil || second.err != nil || first.id != second.id || first.created == second.created {
		t.Fatalf("concurrent retry: %+v %+v", first, second)
	}
	original, err := st.GetFocusByRequest(a.ID, key)
	if err != nil || original.ID != first.id || original.Status != "running" {
		t.Fatalf("lookup: %+v %v", original, err)
	}
	if _, _, err := st.StartFocusRecoverable(a.ID, "阅读", "countdown", 25, key); !errors.Is(err, ErrInvalidInput) {
		t.Fatalf("changed request: %v", err)
	}
	if _, _, err := st.StartFocusRecoverable(a.ID, "学习", "countdown", 25, another); !errors.Is(err, ErrFocusRunning) {
		t.Fatalf("must not abort existing session: %v", err)
	}
	if _, err := st.GetFocusSession(b.ID, original.ID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("cross-account session lookup: %v", err)
	}
	if _, err := st.GetFocusByRequest(b.ID, key); !errors.Is(err, ErrNotFound) {
		t.Fatalf("cross-account request lookup: %v", err)
	}
	if _, _, err := st.StartFocusRecoverable(b.ID, "学习", "countdown", 25, key); err != nil {
		t.Fatal(err)
	} // request namespaces are account-scoped
	if _, _, _, err := st.FinishFocus(a.ID, original.ID, original.StartedAt.Add(24*time.Minute)); !errors.Is(err, ErrFocusNotDue) {
		t.Fatalf("early finish: %v", err)
	}
	finished, user, _, err := st.FinishFocus(a.ID, original.ID, original.StartedAt.Add(25*time.Minute))
	if err != nil || finished.CoinsEarned != 25 {
		t.Fatalf("finish: %+v %v", finished, err)
	}
	receipt, err := st.GetFocusSession(a.ID, original.ID)
	if err != nil || receipt.Status != "completed" || receipt.CoinsEarned != 25 {
		t.Fatalf("receipt: %+v %v", receipt, err)
	}
	fresh, created, err := st.StartFocusRecoverable(a.ID, "学习", "countdown", 25, another)
	if err != nil || !created || fresh.ID == original.ID {
		t.Fatalf("fresh: %+v %v", fresh, err)
	}
	stale, created, err := st.StartFocusRecoverable(a.ID, "学习", "countdown", 25, key)
	if err != nil || created || stale.ID != original.ID || stale.Status != "completed" {
		t.Fatalf("stale replay: %+v %v", stale, err)
	}
	ongoing, err := st.GetFocusSession(a.ID, fresh.ID)
	if err != nil || ongoing.Status != "running" {
		t.Fatalf("stale replay replaced current: %+v %v", ongoing, err)
	}
	after, err := st.GetUser(a.ID)
	if err != nil || after.Coins != user.Coins {
		t.Fatalf("replay changed balance: %+v %v", after, err)
	}
	if _, err := st.AbortFocus(a.ID, fresh.ID); err != nil {
		t.Fatal(err)
	}
	canceled, err := st.GetFocusByRequest(a.ID, another)
	if err != nil || canceled.Status != "aborted" {
		t.Fatalf("canceled receipt: %+v %v", canceled, err)
	}
}
