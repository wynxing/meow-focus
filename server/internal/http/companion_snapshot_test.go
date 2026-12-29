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
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func TestCompanionSecureHTTP(t *testing.T) {
	testCompanionSecureHTTP(t, newGoalFixture(t, false))
}
func TestPostgresCompanionSecureHTTP(t *testing.T) {
	testCompanionSecureHTTP(t, notePGFixture(t, false))
}
func testCompanionSecureHTTP(t *testing.T, f goalFixture) {
	t.Helper()
	var observed atomic.Int64
	observed.Store(time.Now().UTC().UnixMilli())
	server := httptest.NewTLSServer(NewSecureRouter(f.logger, f.st, realtime.NewHub(f.logger), f.svc, "companion-fixture-instance", func() time.Time { return time.UnixMilli(observed.Load()).UTC() }))
	defer server.Close()
	call := func(method, path, token, body string, status int) map[string]any {
		return goalCall(t, server, method, path, token, body, "application/json", status)
	}
	get := func(token string, status int) map[string]any {
		return call("GET", companionSnapshotPath, token, "", status)
	}
	view := func(raw map[string]any, breed string, deadline *int64) {
		t.Helper()
		n := 4
		if deadline != nil {
			n++
		}
		if len(raw) != n || raw["schema"] != float64(1) || raw["breed"] != breed || raw["vibe"] != "resting" || raw["observed_at_ms"] != float64(observed.Load()) {
			t.Fatalf("unexpected display shape %+v", raw)
		}
		if deadline == nil {
			if _, ok := raw["focus_deadline_ms"]; ok {
				t.Fatal("unexpected own timer")
			}
		} else if raw["focus_deadline_ms"] != float64(*deadline) {
			t.Fatalf("incorrect original deadline %+v", raw)
		}
		for _, key := range []string{"couple_id", "user_id", "cat_id", "nickname", "tag", "partner", "self", "coins", "satiety", "mood", "note", "notes", "session_id", "request_id", "server_id", "access_token"} {
			if _, ok := raw[key]; ok {
				t.Fatal("private key", key)
			}
		}
	}
	h := call("GET", "/healthz", "", "", 200)
	if h["companion_snapshot"] != "v1" || h["auth_mode"] != "account" {
		t.Fatal("missing capability")
	}
	req, _ := http.NewRequest("GET", server.URL+"/healthz", nil)
	response, e := server.Client().Do(req)
	if e != nil {
		t.Fatal(e)
	}
	response.Body.Close()
	if response.Header.Get("X-MeowFocus-Server-ID") != "companion-fixture-instance" {
		t.Fatal("missing TLS instance header")
	}
	get("", 401)
	old, err := httpx.SignToken(f.a, "fictional-legacy-key", time.Now(), time.Hour)
	if err != nil {
		t.Fatal(err)
	}
	get(old, 401)
	call("GET", companionSnapshotPath+"?user_id=123", f.aToken, "", 400)
	call("GET", companionSnapshotPath, f.aToken, "{}", 400)
	get(f.aToken, 422)
	if _, _, err = f.st.PairByInviteCode(f.b, f.invite); err != nil {
		t.Fatal(err)
	}
	get(f.otherToken, 422)
	view(get(f.aToken, 200), "orange", nil)
	b, created, err := f.st.StartFocusRecoverable(f.b, "fixture partner private tag", "countdown", 40, "companion-http-b-0001")
	if err != nil || !created {
		t.Fatal(err)
	}
	observed.Store(b.StartedAt.Add(time.Second).UnixMilli())
	view(get(f.aToken, 200), "orange", nil)
	bDeadline := b.StartedAt.Add(40 * time.Minute).UnixMilli()
	view(get(f.bToken, 200), "orange", &bDeadline)
	a, created, err := f.st.StartFocusRecoverable(f.a, "fixture own private tag", "countdown", 25, "companion-http-a-0001")
	if err != nil || !created {
		t.Fatal(err)
	}
	aDeadline := a.StartedAt.Add(25 * time.Minute).UnixMilli()
	observed.Store(a.StartedAt.Add(time.Second).UnixMilli())
	view(get(f.aToken, 200), "orange", &aDeadline)
	observed.Store(a.StartedAt.Add(70 * time.Minute).UnixMilli())
	view(get(f.aToken, 200), "orange", &aDeadline)
	if sess, e := f.st.GetFocusSession(f.a, a.ID); e != nil || sess.Status != "running" || sess.CoinsEarned != 0 {
		t.Fatal("poll modified timer")
	}
	if _, err = f.st.AbortFocus(f.a, a.ID); err != nil {
		t.Fatal(err)
	}
	view(get(f.aToken, 200), "orange", nil)
	if _, err = f.st.RequestUnbind(f.b, false); err != nil {
		t.Fatal(err)
	}
	get(f.aToken, 422)
	get(f.bToken, 422)
	if err = f.svc.Logout(f.aToken); err != nil {
		t.Fatal(err)
	}
	get(f.aToken, 401)

	// Other methods have no read or mutation route. Go's implicit GET/HEAD
	// match is explicitly rejected; HEAD has no JSON body on the wire.
	for _, method := range []string{"POST", "PUT", "DELETE", "HEAD"} {
		req, _ := http.NewRequest(method, server.URL+companionSnapshotPath, nil)
		req.Header.Set("Authorization", "Bearer "+f.bToken)
		resp, e := server.Client().Do(req)
		if e != nil {
			t.Fatal(e)
		}
		resp.Body.Close()
		if resp.StatusCode != 405 || resp.Header.Get("Cache-Control") != "no-store" {
			t.Fatalf("%s returned %d", method, resp.StatusCode)
		}
	}
}

func TestCompanionNoLegacyOrPlainHTTP(t *testing.T) {
	f := newGoalFixture(t, true)
	legacy := httptest.NewServer(NewRouter(f.logger, f.st, realtime.NewHub(f.logger), "fictional-legacy-key"))
	defer legacy.Close()
	plain := httptest.NewServer(NewSecureRouter(f.logger, f.st, realtime.NewHub(f.logger), f.svc, "companion-plain-fixture", nil))
	defer plain.Close()
	for _, v := range []struct {
		s      *httptest.Server
		status int
	}{{legacy, 404}, {plain, 426}} {
		req, _ := http.NewRequest("GET", v.s.URL+companionSnapshotPath, nil)
		req.Header.Set("Authorization", "Bearer "+f.aToken)
		req.Header.Set("X-Forwarded-Proto", "https")
		resp, err := v.s.Client().Do(req)
		if err != nil {
			t.Fatal(err)
		}
		resp.Body.Close()
		if resp.StatusCode != v.status {
			t.Fatalf("unsupported path status %d", resp.StatusCode)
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
	if _, ok := health["companion_snapshot"]; ok {
		t.Fatal("legacy incorrectly advertised companion")
	}
}

type gatedCompanionStore struct {
	store.Store
	once              sync.Once
	admitted, release chan struct{}
}

func (s *gatedCompanionStore) ObserveCompanion(ctx context.Context, uid int64, now time.Time) (store.CompanionObservation, error) {
	v, err := s.Store.ObserveCompanion(ctx, uid, now)
	s.once.Do(func() { close(s.admitted); <-s.release })
	return v, err
}
func TestCompanionWithdrawalDuringRead(t *testing.T) {
	for _, action := range []string{"logout", "cooling", "new_household", "abort"} {
		t.Run(action, func(t *testing.T) { testCompanionWithdrawalDuringRead(t, newGoalFixture(t, true), action) })
	}
}
func TestPostgresCompanionWithdrawalDuringRead(t *testing.T) {
	for _, action := range []string{"cooling", "abort"} {
		t.Run(action, func(t *testing.T) { testCompanionWithdrawalDuringRead(t, notePGFixture(t, true), action) })
	}
}
func testCompanionWithdrawalDuringRead(t *testing.T, f goalFixture, action string) {
	t.Helper()
	session, created, err := f.st.StartFocusRecoverable(f.a, "private label", "countdown", 25, "companion-gated-id-01")
	if err != nil || !created {
		t.Fatal(err)
	}
	st := &gatedCompanionStore{Store: f.st, admitted: make(chan struct{}), release: make(chan struct{})}
	srv := httptest.NewTLSServer(NewSecureRouter(f.logger, st, realtime.NewHub(f.logger), f.svc, "gate-companion-instance", nil))
	defer srv.Close()
	type result struct {
		response *http.Response
		err      error
	}
	answer := make(chan result, 1)
	req, _ := http.NewRequest("GET", srv.URL+companionSnapshotPath, nil)
	req.Header.Set("Authorization", "Bearer "+f.aToken)
	client := srv.Client()
	client.Timeout = 10 * time.Second
	go func() { resp, e := client.Do(req); answer <- result{resp, e} }()
	select {
	case <-st.admitted:
	case <-time.After(5 * time.Second):
		close(st.release)
		t.Fatal("read not admitted")
	}
	want := 403
	switch action {
	case "logout":
		err = f.svc.Logout(f.aToken)
		want = 401
	case "cooling":
		_, err = f.st.RequestUnbind(f.b, false)
	case "new_household":
		if _, err = f.st.RequestUnbind(f.b, true); err == nil {
			var invite string
			cp, _, e := f.st.AdoptAndCreateCouple(f.a, "other fixture", "calico")
			err = e
			invite = cp.InviteCode
			if err == nil {
				_, _, err = f.st.PairByInviteCode(f.other, invite)
			}
		}
	case "abort":
		_, err = f.st.AbortFocus(f.a, session.ID)
		want = 200
	}
	close(st.release)
	if err != nil {
		t.Fatal(err)
	}
	out := <-answer
	if out.err != nil {
		t.Fatal(out.err)
	}
	defer out.response.Body.Close()
	body, err := io.ReadAll(out.response.Body)
	if err != nil {
		t.Fatal(err)
	}
	if out.response.StatusCode != want || bytes.Contains(body, []byte("focus_deadline_ms")) || bytes.Contains(body, []byte("private label")) || bytes.Contains(body, []byte("couple_id")) {
		t.Fatalf("stale result %d want %d: %s", out.response.StatusCode, want, body)
	}
	if want != 200 && bytes.Contains(body, []byte("breed")) {
		t.Fatal("household leaked")
	}
	if want == 200 && !bytes.Contains(body, []byte("\"breed\":\"orange\"")) {
		t.Fatal("fresh cat missing")
	}
}

type brokenCompanionStore struct{ store.Store }

func (s brokenCompanionStore) ObserveCompanion(ctx context.Context, uid int64, now time.Time) (store.CompanionObservation, error) {
	return store.CompanionObservation{}, errors.New("fictional database private table")
}
func TestCompanionErrorsDoNotLeak(t *testing.T) {
	f := newGoalFixture(t, true)
	srv := httptest.NewTLSServer(NewSecureRouter(f.logger, brokenCompanionStore{f.st}, realtime.NewHub(f.logger), f.svc, "companion-broken-fixture", nil))
	defer srv.Close()
	raw := goalCall(t, srv, "GET", companionSnapshotPath, f.aToken, "", "", 503)
	if raw["error"] != "snapshot_unavailable" || len(raw) != 1 || strings.Contains(fmt.Sprint(raw), "private") {
		t.Fatalf("error leak %+v", raw)
	}
}
