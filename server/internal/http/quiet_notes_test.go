package apphttp

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func notePGFixture(t *testing.T, pair bool) goalFixture {
	t.Helper()
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL not set; skipping PostgreSQL TLS integration")
	}
	pg, err := store.NewPostgresStore(context.Background(), dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = pg.Close() })
	return newGoalFixtureWithStore(t, pair, pg)
}
func TestQuietNotesSecureHTTP(t *testing.T) { testQuietNotesSecureHTTP(t, newGoalFixture(t, false)) }
func TestPostgresQuietNotesSecureHTTP(t *testing.T) {
	testQuietNotesSecureHTTP(t, notePGFixture(t, false))
}
func testQuietNotesSecureHTTP(t *testing.T, f goalFixture) {
	t.Helper()
	timestamp := time.Date(2026, 12, 28, 5, 0, 0, 0, time.UTC)
	ts := httptest.NewTLSServer(NewSecureRouter(f.logger, f.st, realtime.NewHub(f.logger), f.svc, "note-fixture-instance", func() time.Time { return timestamp }))
	defer ts.Close()
	call := func(method, path, token, body string, status int) map[string]any {
		return goalCall(t, ts, method, path, token, body, "application/json", status)
	}
	get := func(token string, status int) map[string]any { return call("GET", quietNotesPath, token, "", status) }
	cp := f.coupleID
	cmd := func(n int, revision int64, action, body string) store.QuietNoteCommand {
		return store.QuietNoteCommand{
			RequestID: fmt.Sprintf("note-http-fixture-%03d", n), CoupleID: cp, ExpectedRevision: revision, Action: action, Body: body}
	}
	post := func(token string, r store.QuietNoteCommand, status int) map[string]any {
		data, _ := json.Marshal(r)
		return call("POST", quietNotesPath+"/command", token, string(data), status)
	}
	receiptPath := func(coupleID int64, id string) string {
		return fmt.Sprintf("%s/receipts/%d/%s", quietNotesPath, coupleID, id)
	}
	receipt := func(r map[string]any, id, outcome string, revision int64) {
		t.Helper()
		if len(r) != 3 || r["request_id"] != id || r["outcome"] != outcome || r["revision"] != float64(revision) {
			t.Fatalf("invalid receipt %+v", r)
		}
	}
	view := func(v map[string]any, revision int64, selfOn, partnerOn bool, self, partner string) {
		t.Helper()
		if v["couple_id"] != float64(cp) || v["revision"] != float64(revision) || v["self_enabled"] != selfOn || v["partner_enabled"] != partnerOn {
			t.Fatalf("wrong board metadata %+v", v)
		}
		count := 4
		for key, want := range map[string]string{"self": self, "partner": partner} {
			if want == "" {
				if _, ok := v[key]; ok {
					t.Fatalf("unexpected %s note", key)
				}
				continue
			}
			count++
			n, ok := v[key].(map[string]any)
			if !ok || len(n) != 2 || n["body"] != want || n["written_at"] != timestamp.Format(time.RFC3339) {
				t.Fatalf("wrong %s note", key)
			}
		}
		if len(v) != count {
			t.Fatalf("unexpected board fields %d", len(v))
		}
	}

	if h := call("GET", "/healthz", "", "", 200); h["quiet_notes"] != "v1" {
		t.Fatal("missing quiet notes capability")
	}
	get("", 401)
	legacy, err := httpx.SignToken(f.a, "fictional-legacy-key", time.Now(), time.Hour)
	if err != nil {
		t.Fatal(err)
	}
	get(legacy, 401)
	call("GET", quietNotesPath+"?token="+f.aToken, "", "", 401)
	call("GET", quietNotesPath+"?user_id=123", f.aToken, "", 400)
	get(f.aToken, 422)
	if _, _, err = f.st.PairByInviteCode(f.b, f.invite); err != nil {
		t.Fatal(err)
	}
	get(f.otherToken, 422)
	view(get(f.aToken, 200), 0, false, false, "", "")

	raw := fmt.Sprintf(`{"request_id":"note-http-invalid-001","couple_id":%d,"expected_revision":0,"action":"write","body":"你好"}`, cp)
	for _, body := range []string{
		raw + "{}",
		strings.Replace(raw, `"expected_revision":0,`, "", 1),
		strings.Replace(raw, `"expected_revision":0`, `"expected_revision":null`, 1),
		strings.Replace(raw, `"expected_revision":0`, `"expected_revision":0,"expected_revision":1`, 1),
		strings.Replace(raw, `"expected_revision":0`, `"expected_revision":0.2`, 1),
		strings.Replace(raw, `"body":"你好"`, `"body":"你好","Body":"x"`, 1),
		strings.Replace(raw, `"body":"你好"`, `"body":"你好","b\u006fdy":"x"`, 1),
		strings.Replace(raw, `"body":"你好"`, `"body":null`, 1),
		strings.Replace(raw, `"body":"你好"`, `"body":21`, 1),
		strings.Replace(raw, `,"body":"你好"`, "", 1),
		strings.Replace(raw, `"action":"write"`, `"action":"enable"`, 1),
		strings.Replace(raw, `"body":"你好"`, `"body":"\uD800"`, 1),
		strings.Replace(raw, `"body":"你好"`, `"body":"\uDC00"`, 1),
		strings.Replace(raw, `"body":"你好"`, `"body":"\uD800\u0041"`, 1),
		strings.Replace(raw, `"body":"你好"`, `"body":"A`+string([]byte{0xff})+`B"`, 1),
		strings.Replace(raw, `"body":"你好"`, `"body":"a","writer_id":1`, 1),
		strings.Replace(raw, `"body":"你好"`, `"body":"a","written_at":"2026-01-01T00:00:00Z"`, 1),
		strings.Replace(raw, `"body":"你好"`, `"body":"   "`, 1),
		`[]`, `null`,
	} {
		if v := call("POST", quietNotesPath+"/command", f.aToken, body, 400); v["error"] != "invalid_note_request" || len(v) != 1 {
			t.Fatal("wrong invalid response")
		}
	}
	goalCall(t, ts, "POST", quietNotesPath+"/command", f.aToken, raw, "text/plain", 415)
	goalCall(t, ts, "POST", quietNotesPath+"/command", f.aToken, raw, "application/json; charset=iso-8859-1", 415)
	call("POST", quietNotesPath+"/command", f.aToken, strings.Repeat("x", quietNoteBodyLimit+1), 413)
	view(get(f.aToken, 200), 0, false, false, "", "")
	before := cmd(1, 0, "write", "Nope")
	receipt(post(f.aToken, before, 200), before.RequestID, "not_allowed", 0)
	aOn := cmd(2, 0, "enable", "")
	receipt(post(f.aToken, aOn, 200), aOn.RequestID, "applied", 1)
	view(get(f.bToken, 200), 1, false, true, "", "")
	bOn := cmd(3, 1, "enable", "")
	receipt(post(f.bToken, bOn, 200), bOn.RequestID, "applied", 2)
	view(get(f.aToken, 200), 2, true, true, "", "")
	// A legitimate surrogate pair decodes to the same authored scalar and
	// exact retry payload as a literal emoji.
	textA := "早点休息🐱"
	writeA := cmd(4, 2, "write", textA)
	first := fmt.Sprintf(`{"request_id":"%s","couple_id":%d,"expected_revision":2,"action":"write","body":"早点休息\uD83D\uDC31"}`, writeA.RequestID, cp)
	receipt(call("POST", quietNotesPath+"/command", f.aToken, first, 200), writeA.RequestID, "applied", 3)
	receipt(post(f.aToken, writeA, 200), writeA.RequestID, "applied", 3)
	view(get(f.bToken, 200), 3, true, true, "", textA)
	view(get(f.aToken, 200), 3, true, true, textA, "")
	altered := writeA
	altered.Body = "different"
	post(f.aToken, altered, 400)
	receipt(call("GET", receiptPath(cp, writeA.RequestID), f.aToken, "", 200), writeA.RequestID, "applied", 3)
	if v := call("GET", receiptPath(cp, writeA.RequestID), f.bToken, "", 404); v["error"] != "receipt_not_found" {
		t.Fatal("partner receipt exposed")
	}
	call("GET", receiptPath(cp, writeA.RequestID), f.otherToken, "", 422)
	call("GET", quietNotesPath+"/receipts/0/note-http-fixture-004", f.aToken, "", 400)
	call("GET", quietNotesPath+"/receipts/01/note-http-fixture-004", f.aToken, "", 400)

	writeB := cmd(5, 3, "write", "我也在")
	receipt(post(f.bToken, writeB, 200), writeB.RequestID, "applied", 4)
	view(get(f.aToken, 200), 4, true, true, textA, writeB.Body)
	retract := cmd(6, 4, "retract", "")
	receipt(post(f.bToken, retract, 200), retract.RequestID, "applied", 5)
	view(get(f.aToken, 200), 5, true, true, textA, "")
	disable := cmd(7, 5, "disable", "")
	receipt(post(f.bToken, disable, 200), disable.RequestID, "applied", 6)
	view(get(f.aToken, 200), 6, false, false, "", "")
	receipt(post(f.bToken, bOn, 200), bOn.RequestID, "applied", 2)
	view(get(f.aToken, 200), 6, false, false, "", "")
	receipt(post(f.aToken, before, 200), before.RequestID, "not_allowed", 0)
	aOn2 := cmd(8, 6, "enable", "")
	post(f.aToken, aOn2, 200)
	bOn2 := cmd(9, 7, "enable", "")
	post(f.bToken, bOn2, 200)
	view(get(f.bToken, 200), 8, true, true, "", "")
	writeA2 := cmd(10, 8, "write", "新的便签")
	post(f.aToken, writeA2, 200)
	call("POST", "/api/v1/couples/unbind", f.bToken, `{"immediate":false}`, 200)
	get(f.aToken, 422)
	call("GET", receiptPath(cp, writeA2.RequestID), f.aToken, "", 403)
	post(f.bToken, cmd(11, 9, "write", "冷静期"), 403)
	call("POST", "/api/v1/couples/unbind/cancel", f.aToken, `{}`, 200)
	view(get(f.aToken, 200), 10, false, false, "", "")
	call("POST", "/api/v1/couples/unbind", f.aToken, `{"immediate":true}`, 200)
	cp2, _, err := f.st.AdoptAndCreateCouple(f.a, "新猫", "calico")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err = f.st.PairByInviteCode(f.other, cp2.InviteCode); err != nil {
		t.Fatal(err)
	}
	cp = cp2.ID
	view(get(f.aToken, 200), 0, false, false, "", "")
	post(f.aToken, writeA2, 403)
	call("GET", receiptPath(writeA2.CoupleID, writeA2.RequestID), f.aToken, "", 403)
	call("GET", receiptPath(cp, writeA2.RequestID), f.aToken, "", 404)
	call("POST", "/api/v1/auth/account/logout", f.aToken, "", 204)
	get(f.aToken, 401)
}

func TestQuietNotesNoLegacyOrPlaintextRoute(t *testing.T) {
	f := newGoalFixture(t, true)
	legacy := httptest.NewServer(NewRouter(f.logger, f.st, realtime.NewHub(f.logger), "fictional-legacy-key"))
	defer legacy.Close()
	plain := httptest.NewServer(NewSecureRouter(f.logger, f.st, realtime.NewHub(f.logger), f.svc, "note-fixture-plain", nil))
	defer plain.Close()
	old, err := httpx.SignToken(f.a, "fictional-legacy-key", time.Now(), time.Hour)
	if err != nil {
		t.Fatal(err)
	}
	for _, route := range []struct{ method, path string }{{"GET", quietNotesPath}, {"POST", quietNotesPath + "/command"}, {"GET", quietNotesPath + "/receipts/1/note-fixture-1234"}} {
		for _, test := range []struct {
			ts     *httptest.Server
			token  string
			status int
		}{{legacy, old, 404}, {plain, f.aToken, 426}} {
			req, _ := http.NewRequest(route.method, test.ts.URL+route.path, strings.NewReader("{}"))
			req.Header.Set("Content-Type", "application/json")
			req.Header.Set("Authorization", "Bearer "+test.token)
			req.Header.Set("X-Forwarded-Proto", "https")
			resp, err := test.ts.Client().Do(req)
			if err != nil {
				t.Fatal(err)
			}
			resp.Body.Close()
			if resp.StatusCode != test.status {
				t.Fatalf("wrong route status %d want %d", resp.StatusCode, test.status)
			}
		}
	}
	resp, err := legacy.Client().Get(legacy.URL + "/healthz")
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	var health map[string]any
	if err = json.NewDecoder(resp.Body).Decode(&health); err != nil {
		t.Fatal(err)
	}
	if _, ok := health["quiet_notes"]; ok {
		t.Fatal("legacy advertises secure feature")
	}
}

type blockedNoteReadStore struct {
	store.Store
	admitted, release chan struct{}
}

func (s *blockedNoteReadStore) GetQuietNotes(uid int64) (store.QuietNoteView, error) {
	v, err := s.Store.GetQuietNotes(uid)
	close(s.admitted)
	<-s.release
	return v, err
}
func TestQuietNotesWithdrawalBeforeResponse(t *testing.T) {
	for _, action := range []string{"disable", "retract", "logout", "cooling"} {
		t.Run(action, func(t *testing.T) { testQuietNotesWithdrawalBeforeResponse(t, newGoalFixture(t, true), action) })
	}
}
func TestPostgresQuietNotesWithdrawalBeforeResponse(t *testing.T) {
	testQuietNotesWithdrawalBeforeResponse(t, notePGFixture(t, true), "disable")
}
func testQuietNotesWithdrawalBeforeResponse(t *testing.T, f goalFixture, action string) {
	t.Helper()
	for i, uid := range []int64{f.a, f.b} {
		r, err := f.st.ApplyQuietNote(uid, store.QuietNoteCommand{RequestID: fmt.Sprintf("note-gate-enable-%d", i), CoupleID: f.coupleID, ExpectedRevision: int64(i), Action: "enable"}, nil)
		if err != nil || r.Outcome != "applied" {
			t.Fatalf("enable %+v %v", r, err)
		}
	}
	const secret = "fictional private note"
	r, err := f.st.ApplyQuietNote(f.b, store.QuietNoteCommand{RequestID: "note-gate-write-000", CoupleID: f.coupleID, ExpectedRevision: 2, Action: "write", Body: secret}, nil)
	if err != nil || r.Outcome != "applied" {
		t.Fatal("fixture write failed")
	}
	st := &blockedNoteReadStore{Store: f.st, admitted: make(chan struct{}), release: make(chan struct{})}
	ts := httptest.NewTLSServer(NewSecureRouter(f.logger, st, realtime.NewHub(f.logger), f.svc, "note-fixture-gate", nil))
	defer ts.Close()
	req, _ := http.NewRequest("GET", ts.URL+quietNotesPath, nil)
	req.Header.Set("Authorization", "Bearer "+f.aToken)
	type answer struct {
		resp *http.Response
		err  error
	}
	out := make(chan answer, 1)
	client := ts.Client()
	client.Timeout = 10 * time.Second
	go func() { resp, err := client.Do(req); out <- answer{resp, err} }()
	select {
	case <-st.admitted:
	case <-time.After(4 * time.Second):
		close(st.release)
		t.Fatal("request not admitted")
	}
	want := 409
	switch action {
	case "disable", "retract":
		r, err = f.st.ApplyQuietNote(f.b, store.QuietNoteCommand{RequestID: "note-gate-withdraw-01", CoupleID: f.coupleID, ExpectedRevision: 3, Action: action}, nil)
		if err == nil && r.Outcome != "applied" {
			err = fmt.Errorf("withdrawal not applied")
		}
	case "logout":
		err = f.svc.Logout(f.aToken)
		want = 401
	case "cooling":
		_, err = f.st.RequestUnbind(f.b, false)
		want = 403
	}
	close(st.release)
	if err != nil {
		t.Fatal(err)
	}
	res := <-out
	if res.err != nil {
		t.Fatal(res.err)
	}
	defer res.resp.Body.Close()
	body, err := io.ReadAll(res.resp.Body)
	if err != nil {
		t.Fatal(err)
	}
	if res.resp.StatusCode != want || bytes.Contains(body, []byte(secret)) || bytes.Contains(body, []byte("couple_id")) {
		t.Fatalf("stale snapshot status %d want %d", res.resp.StatusCode, want)
	}
}

func TestQuietNotesRevokedDuringBodyCannotWrite(t *testing.T) {
	f := newGoalFixture(t, true)
	for i, uid := range []int64{f.a, f.b} {
		r, err := f.st.ApplyQuietNote(uid, store.QuietNoteCommand{RequestID: fmt.Sprintf("note-revoke-enable-%d", i), CoupleID: f.coupleID, ExpectedRevision: int64(i), Action: "enable"}, nil)
		if err != nil || r.Outcome != "applied" {
			t.Fatal("fixture enable")
		}
	}
	entered, release := make(chan struct{}), make(chan struct{})
	router := NewSecureRouter(f.logger, f.st, realtime.NewHub(f.logger), f.svc, "note-fixture-revoke-body", nil)
	ts := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		r.Body = &gateGoalBody{ReadCloser: r.Body, entered: entered, release: release}
		router.ServeHTTP(w, r)
	}))
	defer ts.Close()
	cmd := store.QuietNoteCommand{RequestID: "note-revoke-delayed-001", CoupleID: f.coupleID, ExpectedRevision: 2, Action: "write", Body: "should not reach store"}
	data, _ := json.Marshal(cmd)
	req, _ := http.NewRequest("POST", ts.URL+quietNotesPath+"/command", bytes.NewReader(data))
	req.Header.Set("Authorization", "Bearer "+f.aToken)
	req.Header.Set("Content-Type", "application/json")
	type answer struct {
		resp *http.Response
		err  error
	}
	out := make(chan answer, 1)
	client := ts.Client()
	client.Timeout = 10 * time.Second
	go func() { resp, err := client.Do(req); out <- answer{resp, err} }()
	select {
	case <-entered:
	case <-time.After(4 * time.Second):
		close(release)
		t.Fatal("did not read body")
	}
	err := f.svc.Logout(f.aToken)
	close(release)
	if err != nil {
		t.Fatal(err)
	}
	res := <-out
	if res.err != nil {
		t.Fatal(res.err)
	}
	res.resp.Body.Close()
	if res.resp.StatusCode != 401 {
		t.Fatalf("revoked request status %d", res.resp.StatusCode)
	}
	v, err := f.st.GetQuietNotes(f.b)
	if err != nil || v.Revision != 2 || v.Partner != nil {
		t.Fatal("revoked write changed note")
	}
}

type failingNoteStore struct{ store.Store }

func (s failingNoteStore) GetQuietNotes(int64) (store.QuietNoteView, error) {
	return store.QuietNoteView{}, errors.New("fictional sensitive SQL note")
}
func TestQuietNotesInternalErrorDoesNotLeak(t *testing.T) {
	f := newGoalFixture(t, true)
	ts := httptest.NewTLSServer(NewSecureRouter(f.logger, failingNoteStore{f.st}, realtime.NewHub(f.logger), f.svc, "note-fixture-failure", nil))
	defer ts.Close()
	v := goalCall(t, ts, "GET", quietNotesPath, f.aToken, "", "", 503)
	if len(v) != 1 || v["error"] != "notes_temporarily_unavailable" {
		t.Fatal("private storage error exposed")
	}
}

func TestValidNoteJSONUnicode(t *testing.T) {
	for _, test := range []struct {
		raw   string
		valid bool
	}{
		{`{"body":"\ud83d\udc31"}`, true},
		{`{"body":"猫🐱"}`, true},
		{`{"body":"\ud800"}`, false},
		{`{"body":"\udc00"}`, false},
		{`{"body":"\ud800\u0041"}`, false},
		{`{"body":"\ud800\\udc00"}`, false},
		{`{"body":"\\uD800"}`, true},
		{`{"body":"\"\uD800"}`, false},
		{`{"body":"\"\uD83D\uDC31"}`, true},
		{`{"body":"\ufffd"}`, true},
		{"{\"body\":\"" + string([]byte{0xc0, 0x80}) + "\"}", false},
		{`{"body":"\uD800`, false},
	} {
		if got := validNoteJSON([]byte(test.raw)); got != test.valid {
			t.Fatalf("Unicode JSON validation mismatch %q", test.raw)
		}
	}
}

// Even an absent receipt is only meaningful while the same active household
// and session are current. A client must not mistake an in-flight unbind for
// confirmation that replaying its old intent is safe.
type blockedMissingNoteReceipt struct {
	store.Store
	entered, release chan struct{}
}

func (s *blockedMissingNoteReceipt) GetQuietNoteReceipt(uid, cp int64, id string) (store.QuietNoteReceipt, error) {
	receipt, err := s.Store.GetQuietNoteReceipt(uid, cp, id)
	close(s.entered)
	<-s.release
	return receipt, err
}
func TestQuietNotesMissingReceiptAfterUnbindNotRetryable(t *testing.T) {
	f := newGoalFixture(t, true)
	st := &blockedMissingNoteReceipt{Store: f.st, entered: make(chan struct{}), release: make(chan struct{})}
	ts := httptest.NewTLSServer(NewSecureRouter(f.logger, st, realtime.NewHub(f.logger), f.svc, "notes-fixture-absent-receipt", nil))
	defer ts.Close()
	req, _ := http.NewRequest("GET", fmt.Sprintf("%s%s/receipts/%d/note-missing-fixture-001", ts.URL, quietNotesPath, f.coupleID), nil)
	req.Header.Set("Authorization", "Bearer "+f.aToken)
	type answer struct {
		resp *http.Response
		err  error
	}
	out := make(chan answer, 1)
	client := ts.Client()
	client.Timeout = 10 * time.Second
	go func() { resp, err := client.Do(req); out <- answer{resp, err} }()
	select {
	case <-st.entered:
	case <-time.After(4 * time.Second):
		close(st.release)
		t.Fatal("did not enter receipt lookup")
	}
	_, err := f.st.RequestUnbind(f.b, false)
	close(st.release)
	if err != nil {
		t.Fatal(err)
	}
	res := <-out
	if res.err != nil {
		t.Fatal(res.err)
	}
	defer res.resp.Body.Close()
	var body map[string]any
	if err = json.NewDecoder(res.resp.Body).Decode(&body); err != nil {
		t.Fatal(err)
	}
	if res.resp.StatusCode != 403 || body["error"] != "household_changed" {
		t.Fatalf("stale lookup returned retryable status %d", res.resp.StatusCode)
	}
}
