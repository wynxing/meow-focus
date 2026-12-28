package store

import (
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"testing"
	"time"
)

func TestMemoryQuietNotesLifecycle(t *testing.T) { testQuietNotesLifecycle(t, NewMemoryStore()) }
func TestPostgresQuietNotesLifecycle(t *testing.T) {
	testQuietNotesLifecycle(t, openTestPostgresStore(t))
}
func testQuietNotesLifecycle(t *testing.T, st Store) {
	t.Helper()
	suffix := fmt.Sprint(time.Now().UnixNano())
	a, err := st.LoginOrCreateUser("note_a_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	b, err := st.LoginOrCreateUser("note_b_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	c, err := st.LoginOrCreateUser("note_c_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	cp, _, err := st.AdoptAndCreateCouple(a.ID, "猫", "orange")
	if err != nil {
		t.Fatal(err)
	}
	clock := goalTestClock(time.Date(2026, 12, 28, 0, 0, 0, 0, time.UTC))
	cmd := func(n int, rev int64, action, body string) QuietNoteCommand {
		return QuietNoteCommand{RequestID: fmt.Sprintf("quiet-note-test-%03d", n), CoupleID: cp.ID, ExpectedRevision: rev, Action: action, Body: body}
	}
	apply := func(uid int64, r QuietNoteCommand, outcome string, revision int64) QuietNoteReceipt {
		t.Helper()
		receipt, err := st.ApplyQuietNote(uid, r, clock)
		if err != nil || receipt.RequestID != r.RequestID || receipt.Outcome != outcome || receipt.Revision != revision {
			t.Fatalf("command %s %+v %v; want %s %d", r.Action, receipt, err, outcome, revision)
		}
		return receipt
	}
	view := func(uid int64, revision int64, selfEnabled, partnerEnabled bool, self, partner string) {
		t.Helper()
		v, err := st.GetQuietNotes(uid)
		if err != nil || v.CoupleID != cp.ID || v.Revision != revision || v.SelfEnabled != selfEnabled || v.PartnerEnabled != partnerEnabled {
			t.Fatalf("view %+v %v", v, err)
		}
		check := func(n *QuietNote, want string) {
			t.Helper()
			if want == "" {
				if n != nil {
					t.Fatal("unexpected note content")
				}
				return
			}
			if n == nil || n.Body != want || !n.WrittenAt.Equal(clock()) {
				t.Fatal("wrong note or timestamp")
			}
		}
		check(v.Self, self)
		check(v.Partner, partner)
	}
	if _, err = st.GetQuietNotes(a.ID); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("pending read %v", err)
	}
	if _, err = st.ApplyQuietNote(a.ID, cmd(1, 0, "enable", ""), clock); !errors.Is(err, ErrForbidden) {
		t.Fatalf("pending write %v", err)
	}
	if _, _, err = st.PairByInviteCode(b.ID, cp.InviteCode); err != nil {
		t.Fatal(err)
	}
	if _, err = st.GetQuietNotes(c.ID); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("outsider read %v", err)
	}
	if _, err = st.ApplyQuietNote(c.ID, cmd(1, 0, "enable", ""), clock); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("outsider write %v", err)
	}
	view(a.ID, 0, false, false, "", "")
	view(b.ID, 0, false, false, "", "")
	before, err := st.GetUser(a.ID)
	if err != nil {
		t.Fatal(err)
	}
	beforeB, err := st.GetUser(b.ID)
	if err != nil {
		t.Fatal(err)
	}
	catBefore, err := st.GetCatByUser(a.ID)
	if err != nil {
		t.Fatal(err)
	}
	for _, invalid := range []QuietNoteCommand{cmd(2, 0, "write", ""), cmd(2, 0, "write", " 早安"), cmd(2, 0, "write", strings.Repeat("猫", 61)), cmd(2, 0, "write", "Hi\nthere"), cmd(2, 0, "write", "\u200d"), cmd(2, 0, "write", "A\u202eB"), cmd(2, 0, "write", string([]byte{0xff})), cmd(2, 0, "disable", "bad")} {
		if _, err = st.ApplyQuietNote(a.ID, invalid, clock); !errors.Is(err, ErrInvalidInput) {
			t.Fatalf("validation: %v", err)
		}
	}
	denied := cmd(2, 0, "write", "今天辛苦啦")
	denyReceipt := apply(a.ID, denied, "not_allowed", 0)
	apply(a.ID, cmd(3, 0, "enable", ""), "applied", 1)
	view(a.ID, 1, true, false, "", "")
	view(b.ID, 1, false, true, "", "")
	apply(a.ID, cmd(4, 1, "write", "偷偷写"), "not_allowed", 1)
	enableB := cmd(5, 1, "enable", "")
	apply(b.ID, enableB, "applied", 2)
	view(a.ID, 2, true, true, "", "")
	apply(a.ID, denied, "not_allowed", 0)
	if r, err := st.GetQuietNoteReceipt(a.ID, cp.ID, denied.RequestID); err != nil || r != denyReceipt {
		t.Fatalf("denied receipt %+v %v", r, err)
	}
	writeA := cmd(6, 2, "write", "今天辛苦啦 🐱")
	// Simultaneous retransmission must return identical receipt, not a second write.
	type result struct {
		r   QuietNoteReceipt
		err error
	}
	out := make(chan result, 2)
	gate := make(chan struct{})
	for i := 0; i < 2; i++ {
		go func() { <-gate; r, e := st.ApplyQuietNote(a.ID, writeA, clock); out <- result{r, e} }()
	}
	close(gate)
	x, y := <-out, <-out
	if x.err != nil || y.err != nil || x.r != y.r || x.r.Outcome != "applied" || x.r.Revision != 3 {
		t.Fatalf("duplicate %+v %+v", x, y)
	}
	payload, _ := json.Marshal(x.r)
	if strings.Contains(string(payload), writeA.Body) {
		t.Fatal("receipt contains text")
	}
	if _, err = st.GetQuietNoteReceipt(b.ID, cp.ID, writeA.RequestID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("partner receipt %v", err)
	}
	changed := writeA
	changed.Body = "修改"
	if _, err = st.ApplyQuietNote(a.ID, changed, clock); !errors.Is(err, ErrInvalidInput) {
		t.Fatalf("altered request reused %v", err)
	}
	view(b.ID, 3, true, true, "", writeA.Body)
	writeB := cmd(7, 3, "write", strings.Repeat("🐾", 60))
	apply(b.ID, writeB, "applied", 4)
	view(a.ID, 4, true, true, writeA.Body, writeB.Body)
	apply(a.ID, cmd(8, 3, "write", "旧屏幕"), "conflict", 4)
	apply(a.ID, cmd(9, 4, "write", "早点休息"), "applied", 5)
	view(b.ID, 5, true, true, writeB.Body, "早点休息")
	apply(b.ID, cmd(10, 5, "retract", ""), "applied", 6)
	view(a.ID, 6, true, true, "早点休息", "")
	apply(b.ID, cmd(11, 6, "disable", ""), "applied", 7)
	view(a.ID, 7, false, false, "", "")
	view(b.ID, 7, false, false, "", "")
	apply(b.ID, enableB, "applied", 2) // old consent receipt is not current state
	view(a.ID, 7, false, false, "", "")
	// Same trusted clock deliberately reused: new window still excludes old text.
	apply(b.ID, cmd(12, 7, "enable", ""), "applied", 8)
	view(b.ID, 8, true, false, "", "")
	apply(a.ID, cmd(13, 8, "enable", ""), "applied", 9)
	view(a.ID, 9, true, true, "", "")
	apply(a.ID, writeA, "applied", 3)
	view(b.ID, 9, true, true, "", "")
	apply(a.ID, cmd(14, 9, "write", "新便签"), "applied", 10)
	if _, err = st.RequestUnbind(a.ID, false); err != nil {
		t.Fatal(err)
	}
	if _, err = st.GetQuietNotes(b.ID); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("cooling read %v", err)
	}
	if _, err = st.GetQuietNoteReceipt(a.ID, cp.ID, writeA.RequestID); !errors.Is(err, ErrForbidden) {
		t.Fatalf("cooling receipt %v", err)
	}
	if _, err = st.ApplyQuietNote(b.ID, cmd(15, 10, "write", "冷静期"), clock); !errors.Is(err, ErrForbidden) {
		t.Fatalf("cooling write %v", err)
	}
	if _, err = st.CancelUnbind(a.ID); err != nil {
		t.Fatal(err)
	}
	view(a.ID, 11, false, false, "", "")
	apply(a.ID, cmd(16, 11, "retract", ""), "applied", 12)
	apply(a.ID, cmd(17, 12, "enable", ""), "applied", 13)
	apply(b.ID, cmd(18, 13, "enable", ""), "applied", 14)
	view(b.ID, 14, true, true, "", "")
	// Verify no rewards or growth effects.
	nowA, err := st.GetUser(a.ID)
	if err != nil {
		t.Fatal(err)
	}
	nowB, err := st.GetUser(b.ID)
	if err != nil {
		t.Fatal(err)
	}
	catAfter, err := st.GetCatByUser(a.ID)
	if err != nil {
		t.Fatal(err)
	}
	if nowA.Coins != before.Coins || nowB.Coins != beforeB.Coins || catBefore.Exp != catAfter.Exp || catBefore.Level != catAfter.Level || catBefore.Mood != catAfter.Mood || catBefore.Satiety != catAfter.Satiety {
		t.Fatal("notes mutated economy or cat")
	}
	if _, err = st.RequestUnbind(b.ID, true); err != nil {
		t.Fatal(err)
	}
	if _, err = st.GetQuietNotes(a.ID); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("archived note read %v", err)
	}
	oldID := cp.ID
	cp, _, err = st.AdoptAndCreateCouple(a.ID, "新猫", "calico")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err = st.PairByInviteCode(c.ID, cp.InviteCode); err != nil {
		t.Fatal(err)
	}
	view(a.ID, 0, false, false, "", "")
	if _, err = st.GetQuietNoteReceipt(a.ID, oldID, writeA.RequestID); !errors.Is(err, ErrForbidden) {
		t.Fatalf("old household receipt %v", err)
	}
	if _, err = st.GetQuietNoteReceipt(a.ID, cp.ID, writeA.RequestID); !errors.Is(err, ErrNotFound) {
		t.Fatalf("new household receipt %v", err)
	}
	if _, err = st.ApplyQuietNote(a.ID, writeA, clock); !errors.Is(err, ErrForbidden) {
		t.Fatalf("old household write %v", err)
	}
}

func TestMemoryQuietNotesRace(t *testing.T)   { testQuietNotesRace(t, NewMemoryStore()) }
func TestPostgresQuietNotesRace(t *testing.T) { testQuietNotesRace(t, openTestPostgresStore(t)) }
func testQuietNotesRace(t *testing.T, st Store) {
	suffix := fmt.Sprint(time.Now().UnixNano())
	a, err := st.LoginOrCreateUser("race_note_a_" + suffix)
	if err != nil {
		t.Fatal(err)
	}
	b, err := st.LoginOrCreateUser("race_note_b_" + suffix)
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
	for i, uid := range []int64{a.ID, b.ID} {
		r, err := st.ApplyQuietNote(uid, QuietNoteCommand{RequestID: fmt.Sprintf("race-note-enable-%d", i), CoupleID: cp.ID, ExpectedRevision: int64(i), Action: "enable"}, nil)
		if err != nil || r.Outcome != "applied" {
			t.Fatalf("enable %+v %v", r, err)
		}
	}
	gate := make(chan struct{})
	ch := make(chan error, 2)
	go func() { <-gate; _, err := st.RequestUnbind(b.ID, false); ch <- err }()
	go func() {
		<-gate
		r, err := st.ApplyQuietNote(a.ID, QuietNoteCommand{RequestID: "race-note-write-01", CoupleID: cp.ID, ExpectedRevision: 2, Action: "write", Body: "不应重新出现"}, nil)
		if err == nil && r.Outcome != "applied" {
			err = fmt.Errorf("unexpected receipt %+v", r)
		}
		if errors.Is(err, ErrForbidden) {
			err = nil
		}
		ch <- err
	}()
	close(gate)
	for i := 0; i < 2; i++ {
		if err := <-ch; err != nil {
			t.Fatal(err)
		}
	}
	if _, err := st.GetQuietNotes(a.ID); !errors.Is(err, ErrNotPaired) {
		t.Fatalf("cooling board %v", err)
	}
	if _, err = st.CancelUnbind(b.ID); err != nil {
		t.Fatal(err)
	}
	v, err := st.GetQuietNotes(a.ID)
	if err != nil || v.SelfEnabled || v.PartnerEnabled || v.Self != nil || v.Partner != nil {
		t.Fatalf("revived after race %+v %v", v, err)
	}
}
