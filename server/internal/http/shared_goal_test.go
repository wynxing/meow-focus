package apphttp

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/wynxing/meow-focus/server/internal/account"
	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

type goalTestStore interface {
	store.Store
	store.AccountStore
}

type goalFixture struct {
	st                         goalTestStore
	svc                        *account.Service
	logger                     *slog.Logger
	a, b, other                int64
	aToken, bToken, otherToken string
	coupleID                   int64
	invite                     string
}

func newGoalFixture(t *testing.T, pair bool) goalFixture {
	t.Helper()
	return newGoalFixtureWithStore(t, pair, store.NewMemoryStore())
}
func newGoalFixtureWithStore(t *testing.T, pair bool, st goalTestStore) goalFixture {
	t.Helper()
	f := goalFixture{st: st, logger: slog.New(slog.NewTextHandler(io.Discard, nil))}
	suffix := fmt.Sprintf("-%d", time.Now().UnixNano())
	f.svc = account.New(f.st, nil)
	enroll := func(name string) (int64, string) {
		t.Helper()
		user, err := f.st.LoginOrCreateUser(name + suffix)
		if err != nil {
			t.Fatal(err)
		}
		invite, err := f.svc.IssueClaim(user.ID)
		if err != nil {
			t.Fatal(err)
		}
		const password = "fictional shared goal test password 1!"
		en, err := f.svc.Claim(invite.Code, name+suffix, password)
		if err != nil || en.UserID != user.ID {
			t.Fatalf("synthetic enrollment failure: %v", err)
		}
		login, err := f.svc.Login(name+suffix, password)
		if err != nil {
			t.Fatal(err)
		}
		return user.ID, login.AccessToken
	}
	f.a, f.aToken = enroll("goal-fixture-a")
	f.b, f.bToken = enroll("goal-fixture-b")
	f.other, f.otherToken = enroll("goal-fixture-other")
	cp, _, err := f.st.AdoptAndCreateCouple(f.a, "奶糖", "orange")
	if err != nil {
		t.Fatal(err)
	}
	f.coupleID = cp.ID
	f.invite = cp.InviteCode
	if pair {
		if _, _, err = f.st.PairByInviteCode(f.b, f.invite); err != nil {
			t.Fatal(err)
		}
	}
	return f
}

func goalCall(t *testing.T, ts *httptest.Server, method, path, token, body, contentType string, status int) map[string]any {
	t.Helper()
	req, err := http.NewRequest(method, ts.URL+path, strings.NewReader(body))
	if err != nil {
		t.Fatal(err)
	}
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
	}
	if contentType != "" {
		req.Header.Set("Content-Type", contentType)
	}
	req.Header.Set("X-User-ID", "999999") // must never control identity
	client := ts.Client()
	client.Timeout = 10 * time.Second
	resp, err := client.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != status {
		raw, _ := io.ReadAll(resp.Body)
		t.Fatalf("%s %s status %d want %d body %s", method, strings.Split(path, "?")[0], resp.StatusCode, status, raw)
	}
	if resp.Header.Get("Cache-Control") != "no-store" {
		t.Fatal("missing no-store")
	}
	if status == 204 {
		return nil
	}
	var result map[string]any
	if err = json.NewDecoder(resp.Body).Decode(&result); err != nil {
		t.Fatal(err)
	}
	return result
}

func TestSharedGoalSecureHTTP(t *testing.T) {
	testSharedGoalSecureHTTP(t, newGoalFixture(t, false))
}
func TestPostgresSharedGoalSecureHTTP(t *testing.T) {
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL not set; skipping PostgreSQL TLS integration")
	}
	pg, err := store.NewPostgresStore(context.Background(), dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = pg.Close() })
	testSharedGoalSecureHTTP(t, newGoalFixtureWithStore(t, false, pg))
}
func testSharedGoalSecureHTTP(t *testing.T, f goalFixture) {
	t.Helper()
	var now atomic.Int64
	now.Store(time.Now().UTC().UnixNano())
	clock := func() time.Time { return time.Unix(0, now.Load()).UTC() }
	ts := httptest.NewTLSServer(NewSecureRouter(f.logger, f.st, realtime.NewHub(f.logger), f.svc, "goal-fixture-instance-123", clock))
	defer ts.Close()
	call := func(method, path, token, body string, status int) map[string]any {
		return goalCall(t, ts, method, path, token, body, "application/json", status)
	}
	get := func(token string, status int) map[string]any { return call("GET", sharedGoalPath, token, "", status) }
	post := func(token string, cmd store.SharedGoalCommand, status int) map[string]any {
		b, _ := json.Marshal(cmd)
		return call("POST", sharedGoalPath+"/command", token, string(b), status)
	}
	receiptPath := func(id string, cp int64) string { return fmt.Sprintf("%s/receipts/%d/%s", sharedGoalPath, cp, id) }
	requireAbsentProgress := func(v map[string]any) {
		if _, ok := v["progress"]; ok {
			t.Fatalf("progress before consent: %+v", v)
		}
		if _, ok := v["proposed_by"]; ok {
			t.Fatal("raw personal ID exposed")
		}
	}
	health := call("GET", "/healthz", "", "", 200)
	if health["shared_goal"] != "v1" {
		t.Fatal("missing capability")
	}
	get("", 401)
	oldToken, err := httpx.SignToken(f.a, "fictional-legacy-key", time.Now(), time.Hour)
	if err != nil {
		t.Fatal(err)
	}
	get(oldToken, 401)
	// Query and X-User-ID cannot authorize a request.
	call("GET", sharedGoalPath+"?token="+f.aToken, "", "", 401)
	call("GET", sharedGoalPath+"?user_id=2", f.aToken, "", 400)
	get(f.aToken, 422) // not yet paired
	if _, _, err = f.st.PairByInviteCode(f.b, f.invite); err != nil {
		t.Fatal(err)
	}
	get(f.otherToken, 422)
	none := get(f.aToken, 200)
	if none["state"] != "none" || none["revision"] != float64(0) || none["couple_id"] != float64(f.coupleID) {
		t.Fatalf("empty goal %+v", none)
	}
	requireAbsentProgress(none)
	// Future clients must explicitly send 0 for the initial revision.
	cp := f.coupleID
	valid := fmt.Sprintf(`{"request_id":"fixture-propose-00001","couple_id":%d,"expected_revision":0,"action":"propose","target_minutes":30,"timezone":"Asia/Shanghai"}`, cp)
	for _, body := range []string{
		valid + `{}`,
		strings.Replace(valid, `"expected_revision":0,`, "", 1),
		strings.Replace(valid, `"expected_revision":0`, `"expected_revision":null`, 1),
		strings.Replace(valid, `"expected_revision":0`, `"expected_revision":0,"expected_revision":1`, 1),
		strings.Replace(valid, `"action":"propose"`, `"action":"propose","Action":"pause"`, 1),
		strings.Replace(valid, `"action":"propose"`, `"action":"propose","now":"2026-01-01T00:00:00Z"`, 1),
		strings.Replace(valid, `"action":"propose"`, `"action":"propose","user_id":1`, 1),
		strings.Replace(valid, `"target_minutes":30`, `"target_minutes":3.5`, 1),
		strings.Replace(valid, `,"timezone":"Asia/Shanghai"`, "", 1),
		strings.Replace(valid, `"target_minutes":30,`, "", 1),
		strings.Replace(valid, `"action":"propose"`, `"action":"confirm"`, 1),
		strings.Replace(valid, `"timezone":"Asia/Shanghai"`, `"timezone":"../Local"`, 1),
		`[]`, `null`,
	} {
		call("POST", sharedGoalPath+"/command", f.aToken, body, 400)
	}
	goalCall(t, ts, "POST", sharedGoalPath+"/command", f.aToken, valid, "text/plain", 415)
	call("POST", sharedGoalPath+"/command", f.aToken, strings.Repeat("x", sharedGoalBodyLimit+1), 413)
	if g := get(f.aToken, 200); g["state"] != "none" {
		t.Fatalf("invalid requests changed goal %+v", g)
	}
	// A completed pre-consent session remains private history.
	old, err := f.st.StartFocus(f.a, "学习", "countdown", 10)
	if err != nil {
		t.Fatal(err)
	}
	if _, _, _, err = f.st.FinishFocus(f.a, old.ID, old.StartedAt.Add(10*time.Minute)); err != nil {
		t.Fatal(err)
	}
	now.Store(time.Now().UTC().UnixNano())
	proposal := store.SharedGoalCommand{RequestID: "fixture-propose-00001", CoupleID: cp, ExpectedRevision: 0, Action: "propose", TargetMinutes: 30, Timezone: "Asia/Shanghai"}
	proposedReceipt := post(f.aToken, proposal, 200)
	if proposedReceipt["outcome"] != "applied" || proposedReceipt["revision"] != float64(1) || len(proposedReceipt) != 3 {
		t.Fatalf("unexpected receipt %+v", proposedReceipt)
	}
	retry := post(f.aToken, proposal, 200)
	if retry["revision"] != proposedReceipt["revision"] || retry["outcome"] != "applied" {
		t.Fatal("duplicate proposal")
	}
	altered := proposal
	altered.TargetMinutes = 40
	post(f.aToken, altered, 400)
	got := call("GET", receiptPath(proposal.RequestID, cp), f.aToken, "", 200)
	if got["revision"] != proposedReceipt["revision"] || got["outcome"] != "applied" || len(got) != 3 {
		t.Fatal("receipt response changed")
	}
	call("GET", receiptPath(proposal.RequestID, cp), f.bToken, "", 404)
	call("GET", receiptPath(proposal.RequestID, cp), f.otherToken, "", 422)
	call("GET", receiptPath(proposal.RequestID, 0), f.aToken, "", 400)
	for _, p := range []struct {
		token string
		mine  bool
	}{{f.aToken, true}, {f.bToken, false}} {
		view := get(p.token, 200)
		requireAbsentProgress(view)
		if view["state"] != "proposed" || view["proposed_by_self"] != p.mine || view["target_minutes"] != float64(30) || view["timezone"] != "Asia/Shanghai" {
			t.Fatalf("proposal view %+v", view)
		}
	}
	confirm := store.SharedGoalCommand{RequestID: "fixture-confirm-00001", CoupleID: cp, ExpectedRevision: 1, Action: "confirm"}
	if r := post(f.aToken, confirm, 200); r["outcome"] != "not_allowed" || r["revision"] != float64(1) {
		t.Fatalf("self-confirm %+v", r)
	}
	now.Store(time.Now().UTC().UnixNano())
	if r := post(f.bToken, confirm, 200); r["outcome"] != "applied" || r["revision"] != float64(2) {
		t.Fatalf("mutual consent %+v", r)
	}
	// A proposal is not retrospective authorization.
	now.Store(time.Now().Add(time.Hour).UnixNano())
	if g := get(f.aToken, 200); g["state"] != "active" || g["progress"].(map[string]any)["total_minutes"] != float64(0) {
		t.Fatalf("preconsent leak %+v", g)
	}
	time.Sleep(2 * time.Millisecond)
	sa, err := f.st.StartFocus(f.a, "学习", "countdown", 25)
	if err != nil {
		t.Fatal(err)
	}
	sb, err := f.st.StartFocus(f.b, "阅读", "countdown", 10)
	if err != nil {
		t.Fatal(err)
	}
	end := sb.StartedAt.Add(25 * time.Minute)
	if _, _, _, err = f.st.FinishFocus(f.a, sa.ID, end); err != nil {
		t.Fatal(err)
	}
	if _, _, _, err = f.st.FinishFocus(f.b, sb.ID, end); err != nil {
		t.Fatal(err)
	}
	now.Store(end.Add(time.Second).UnixNano())
	for _, p := range []struct {
		token   string
		minutes float64
	}{{f.aToken, 25}, {f.bToken, 10}} {
		g := get(p.token, 200)
		progress := g["progress"].(map[string]any)
		if len(progress) != 4 || progress["total_minutes"] != float64(35) || progress["self_minutes"] != p.minutes || progress["reached"] != true {
			t.Fatalf("wrong current consented progress %+v", g)
		}
		if _, ok := g["proposed_by_self"]; ok {
			t.Fatal("unnecessary personal information")
		}
	}
	pause := store.SharedGoalCommand{RequestID: "fixture-pause-000001", CoupleID: cp, ExpectedRevision: 2, Action: "pause"}
	if r := post(f.bToken, pause, 200); r["outcome"] != "applied" || r["revision"] != float64(3) {
		t.Fatalf("pause %+v", r)
	}
	if g := get(f.aToken, 200); g["state"] != "paused" {
		t.Fatalf("not paused %+v", g)
	} else {
		requireAbsentProgress(g)
	}
	// A delayed retry of old confirmation only recovers its receipt.
	if r := post(f.bToken, confirm, 200); r["revision"] != float64(2) {
		t.Fatal("old receipt changed")
	}
	if g := get(f.aToken, 200); g["state"] != "paused" {
		t.Fatal("old confirmation reactivated goal")
	}
	proposal2 := store.SharedGoalCommand{RequestID: "fixture-propose-00002", CoupleID: cp, ExpectedRevision: 3, Action: "propose", TargetMinutes: 50, Timezone: "America/New_York"}
	post(f.bToken, proposal2, 200)
	confirm2 := store.SharedGoalCommand{RequestID: "fixture-confirm-00002", CoupleID: cp, ExpectedRevision: 4, Action: "confirm"}
	post(f.aToken, confirm2, 200)
	if g := get(f.bToken, 200); g["state"] != "active" || g["progress"].(map[string]any)["total_minutes"] != float64(0) || g["timezone"] != "America/New_York" {
		t.Fatalf("prior consent window leaked %+v", g)
	}
	call("POST", "/api/v1/couples/unbind", f.aToken, `{"immediate":false}`, 200)
	get(f.bToken, 422)
	call("GET", receiptPath(proposal.RequestID, cp), f.aToken, "", 403)
	call("POST", "/api/v1/couples/unbind/cancel", f.aToken, `{}`, 200)
	g := get(f.bToken, 200)
	if g["state"] != "paused" || g["revision"] != float64(6) {
		t.Fatalf("cancel unbind revived sharing %+v", g)
	}
	requireAbsentProgress(g)
	call("POST", "/api/v1/couples/unbind", f.aToken, `{"immediate":true}`, 200)
	get(f.bToken, 422)
	cp2, _, err := f.st.AdoptAndCreateCouple(f.a, "新猫", "calico")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err = f.st.PairByInviteCode(f.other, cp2.InviteCode); err != nil {
		t.Fatal(err)
	}
	g = get(f.aToken, 200)
	if g["state"] != "none" || g["couple_id"] != float64(cp2.ID) {
		t.Fatalf("old household goal leaked %+v", g)
	}
	requireAbsentProgress(g)
	post(f.aToken, proposal, 403)
	call("GET", receiptPath(proposal.RequestID, cp), f.aToken, "", 403)
	call("GET", receiptPath(proposal.RequestID, cp2.ID), f.aToken, "", 404)
	call("POST", "/api/v1/auth/account/logout", f.aToken, "", 204)
	get(f.aToken, 401)
}

func TestSharedGoalNoLegacyOrPlaintextRoute(t *testing.T) {
	f := newGoalFixture(t, true)
	legacy := httptest.NewServer(NewRouter(f.logger, f.st, realtime.NewHub(f.logger), "fictional-legacy-key"))
	defer legacy.Close()
	plain := httptest.NewServer(NewSecureRouter(f.logger, f.st, realtime.NewHub(f.logger), f.svc, "goal-fixture-instance-456", nil))
	defer plain.Close()
	old, err := httpx.SignToken(f.a, "fictional-legacy-key", time.Now(), time.Hour)
	if err != nil {
		t.Fatal(err)
	}
	for _, route := range []struct{ method, path string }{{"GET", sharedGoalPath}, {"POST", sharedGoalPath + "/command"}, {"GET", sharedGoalPath + "/receipts/1/fixture-propose-00001"}} {
		for _, p := range []struct {
			ts     *httptest.Server
			token  string
			status int
		}{{legacy, old, 404}, {plain, f.aToken, 426}} {
			req, _ := http.NewRequest(route.method, p.ts.URL+route.path, strings.NewReader("{}"))
			req.Header.Set("Content-Type", "application/json")
			req.Header.Set("Authorization", "Bearer "+p.token)
			req.Header.Set("X-Forwarded-Proto", "https")
			resp, err := p.ts.Client().Do(req)
			if err != nil {
				t.Fatal(err)
			}
			resp.Body.Close()
			if resp.StatusCode != p.status {
				t.Fatalf("route leaked %s got %d want %d", route.path, resp.StatusCode, p.status)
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
	if _, ok := health["shared_goal"]; ok {
		t.Fatal("legacy server falsely advertises secure feature")
	}
}

type blockedGoalReadStore struct {
	store.Store
	admitted chan struct{}
	release  chan struct{}
}

func (s *blockedGoalReadStore) GetSharedGoal(uid int64, now time.Time) (store.SharedGoalView, error) {
	g, err := s.Store.GetSharedGoal(uid, now)
	close(s.admitted)
	<-s.release
	return g, err
}
func TestSharedGoalRevokedBeforeResponseDoesNotRevealSnapshot(t *testing.T) {
	f := newGoalFixture(t, true)
	clock := time.Now
	proposal := store.SharedGoalCommand{RequestID: "fixture-revoke-prop-001", CoupleID: f.coupleID, Action: "propose", TargetMinutes: 25, Timezone: "Asia/Shanghai"}
	if r, err := f.st.ApplySharedGoal(f.a, proposal, clock); err != nil || r.Outcome != "applied" {
		t.Fatal("fixture proposal")
	}
	confirm := store.SharedGoalCommand{RequestID: "fixture-revoke-confirm-1", CoupleID: f.coupleID, ExpectedRevision: 1, Action: "confirm"}
	if r, err := f.st.ApplySharedGoal(f.b, confirm, clock); err != nil || r.Outcome != "applied" {
		t.Fatal("fixture consent")
	}
	st := &blockedGoalReadStore{Store: f.st, admitted: make(chan struct{}), release: make(chan struct{})}
	ts := httptest.NewTLSServer(NewSecureRouter(f.logger, st, realtime.NewHub(f.logger), f.svc, "goal-fixture-instance-revoke", clock))
	defer ts.Close()
	req, _ := http.NewRequest("GET", ts.URL+sharedGoalPath, nil)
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
	err := f.svc.Logout(f.aToken)
	close(st.release)
	if err != nil {
		t.Fatal(err)
	}
	received := <-out
	if received.err != nil {
		t.Fatal(received.err)
	}
	defer received.resp.Body.Close()
	body, err := io.ReadAll(received.resp.Body)
	if err != nil {
		t.Fatal(err)
	}
	if received.resp.StatusCode != 401 || bytes.Contains(body, []byte("progress")) || bytes.Contains(body, []byte("couple_id")) {
		t.Fatalf("revoked snapshot leaked status=%d body=%s", received.resp.StatusCode, body)
	}
}

type failingGoalStore struct{ store.Store }

func (s failingGoalStore) GetSharedGoal(int64, time.Time) (store.SharedGoalView, error) {
	return store.SharedGoalView{}, errors.New("synthetic-private-storage-detail")
}
func TestSharedGoalInternalErrorDoesNotExposeStorageDetails(t *testing.T) {
	f := newGoalFixture(t, true)
	st := failingGoalStore{Store: f.st}
	ts := httptest.NewTLSServer(NewSecureRouter(f.logger, st, realtime.NewHub(f.logger), f.svc, "goal-fixture-instance-errors", nil))
	defer ts.Close()
	result := goalCall(t, ts, "GET", sharedGoalPath, f.aToken, "", "", 503)
	if result["error"] != "goal_temporarily_unavailable" || len(result) != 1 {
		t.Fatalf("internal error exposed %+v", result)
	}
}

// Gate only the first body read after the secure router admitted the request.
// This uses a real TLS server; the synchronized wrapper merely makes the
// revoke-while-reading ordering deterministic.
type gateGoalBody struct {
	io.ReadCloser
	entered, release chan struct{}
	once             sync.Once
}

func (b *gateGoalBody) Read(p []byte) (int, error) {
	b.once.Do(func() { close(b.entered); <-b.release })
	return b.ReadCloser.Read(p)
}
func TestSharedGoalRevokedDuringBodyCannotWrite(t *testing.T) {
	f := newGoalFixture(t, true)
	entered, release := make(chan struct{}), make(chan struct{})
	router := NewSecureRouter(f.logger, f.st, realtime.NewHub(f.logger), f.svc, "goal-fixture-instance-body", nil)
	ts := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		r.Body = &gateGoalBody{ReadCloser: r.Body, entered: entered, release: release}
		router.ServeHTTP(w, r)
	}))
	defer ts.Close()
	cmd := store.SharedGoalCommand{RequestID: "fixture-delayed-body-001", CoupleID: f.coupleID, ExpectedRevision: 0, Action: "propose", TargetMinutes: 40, Timezone: "Asia/Shanghai"}
	data, _ := json.Marshal(cmd)
	req, _ := http.NewRequest("POST", ts.URL+sharedGoalPath+"/command", bytes.NewReader(data))
	req.Header.Set("Content-Type", "application/json")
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
	case <-entered:
	case <-time.After(4 * time.Second):
		close(release)
		t.Fatal("request did not reach body read")
	}
	err := f.svc.Logout(f.aToken)
	close(release)
	if err != nil {
		t.Fatal(err)
	}
	received := <-out
	if received.err != nil {
		t.Fatal(received.err)
	}
	received.resp.Body.Close()
	if received.resp.StatusCode != 401 {
		t.Fatalf("revoked request status %d", received.resp.StatusCode)
	}
	g, err := f.st.GetSharedGoal(f.b, time.Now())
	if err != nil || g.State != "none" || g.Revision != 0 {
		t.Fatalf("revoked command mutated goal %+v %v", g, err)
	}
}
