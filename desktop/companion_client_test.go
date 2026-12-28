package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

const fixtureInstance = "companion-fixture-id"
const fixtureSessionID = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

func fixtureToken(n byte) string { return base64.RawURLEncoding.EncodeToString(bytesOf(n, 32)) }
func bytesOf(n byte, count int) []byte {
	b := make([]byte, count)
	for i := range b {
		b[i] = n
	}
	return b
}
func sessionJSON(access, refresh string, absolute time.Time) map[string]any {
	return map[string]any{"user_id": 1, "session_id": fixtureSessionID, "access_token": access, "refresh_token": refresh,
		"access_expires_at": time.Now().UTC().Add(15 * time.Minute), "absolute_expires_at": absolute}
}

type companionFixture struct {
	mu                                        sync.Mutex
	id, snapshotID, redirectPath, redirectURL string
	capable                                   bool
	refreshFail                               bool
	calls                                     map[string]int
	access, refresh                           string
	absolute                                  time.Time
	srv                                       *httptest.Server
}

func newCompanionFixture(t *testing.T) *companionFixture {
	t.Helper()
	f := &companionFixture{id: fixtureInstance, capable: true, calls: map[string]int{}, access: fixtureToken(1), refresh: fixtureToken(2), absolute: time.Now().UTC().Add(72 * time.Hour)}
	f.srv = httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		f.mu.Lock()
		defer f.mu.Unlock()
		f.calls[r.URL.Path]++
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Content-Type", "application/json")
		w.Header().Set("X-MeowFocus-Server-ID", f.id)
		if f.redirectPath == r.URL.Path {
			http.Redirect(w, r, f.redirectURL, http.StatusTemporaryRedirect)
			return
		}
		reply := func(v any) {
			if err := json.NewEncoder(w).Encode(v); err != nil {
				t.Error("fixture encode failure")
			}
		}
		switch r.URL.Path {
		case "/healthz":
			if r.Method != "GET" || r.Header.Get("Authorization") != "" {
				t.Error("health received credentials")
			}
			capability := "v1"
			if !f.capable {
				capability = "old"
			}
			reply(map[string]any{"status": "ok", "auth_mode": "account", "server_id": f.id, "companion_snapshot": capability})
		case "/api/v1/auth/account/login":
			var in map[string]string
			if r.Method != "POST" || json.NewDecoder(r.Body).Decode(&in) != nil || len(in) != 2 || in["login"] != "fixture-user" || in["password"] != "fictional test password" || r.Header.Get("Authorization") != "" {
				t.Error("wrong explicit login fixture")
			}
			reply(sessionJSON(f.access, f.refresh, f.absolute))
		case "/api/v1/auth/account/refresh":
			var in map[string]string
			if r.Method != "POST" || json.NewDecoder(r.Body).Decode(&in) != nil || len(in) != 1 || in["refresh_token"] != f.refresh {
				t.Error("wrong refresh fixture")
			}
			if f.refreshFail {
				w.WriteHeader(500)
				reply(map[string]string{"error": "fixture partial failure"})
				return
			}
			f.access = fixtureToken(3)
			f.refresh = fixtureToken(4)
			reply(sessionJSON(f.access, f.refresh, f.absolute))
		case "/api/v1/companion/snapshot":
			if r.Method != "GET" || r.Header.Get("Authorization") != "Bearer "+f.access || r.URL.RawQuery != "" {
				t.Error("wrong read-only request")
			}
			if f.snapshotID != "" {
				w.Header().Set("X-MeowFocus-Server-ID", f.snapshotID)
			}
			now := time.Now().UTC()
			reply(map[string]any{"schema": 1, "breed": "calico", "vibe": "playful", "observed_at_ms": now.UnixMilli(), "focus_deadline_ms": now.Add(25 * time.Minute).UnixMilli()})
		case "/api/v1/auth/account/logout":
			if r.Method != "POST" || r.Header.Get("Authorization") != "Bearer "+f.access {
				t.Error("wrong logout fixture")
			}
			w.WriteHeader(http.StatusNoContent)
		default:
			t.Error("unexpected endpoint called")
			w.WriteHeader(404)
		}
	}))
	t.Cleanup(f.srv.Close)
	return f
}
func (f *companionFixture) endpoint(t *testing.T) *companionEndpoint {
	t.Helper()
	e, err := probeCompanionWithHTTP(context.Background(), f.srv.URL, "", companionHTTPWithTransport(f.srv.Client().Transport))
	if err != nil {
		t.Fatal(err)
	}
	if e.serverID != fixtureInstance {
		t.Fatal("identity not detected")
	}
	return e
}
func (f *companionFixture) count(path string) int {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.calls[path]
}
func loginFixture(t *testing.T, f *companionFixture) *companionConnection {
	t.Helper()
	c, err := f.endpoint(t).login(context.Background(), fixtureInstance, "fixture-user", []byte("fictional test password"))
	if err != nil {
		t.Fatal(err)
	}
	return c
}

func TestCompanionHTTPSProbeAndExplicitLogin(t *testing.T) {
	f := newCompanionFixture(t)
	e := f.endpoint(t)
	if f.count("/api/v1/auth/account/login") != 0 {
		t.Fatal("probe logged in")
	}
	if _, err := e.login(context.Background(), "wrong-confirmation", "fixture-user", []byte("fictional test password")); !errors.Is(err, errDifferentServer) {
		t.Fatal("unconfirmed login accepted", err)
	}
	if f.count("/api/v1/auth/account/login") != 0 {
		t.Fatal("unconfirmed credential sent")
	}
	c, err := e.login(context.Background(), fixtureInstance, "fixture-user", []byte("fictional test password"))
	if err != nil {
		t.Fatal(err)
	}
	if strings.Contains(fmt.Sprintf("%+v %#v", c, c.session), c.session.access) || strings.Contains(fmt.Sprintf("%+v %#v", c, c.session), c.session.refresh) {
		t.Fatal("credentials surfaced in formatting")
	}
	v, err := c.poll(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	d, ok := v.display(time.Now())
	if !ok || d.Breed != "calico" || d.Vibe != "playful" || !d.HasCountdown || d.RemainingSeconds < 1498 || d.RemainingSeconds > 1500 {
		t.Fatalf("unexpected read model %+v", d)
	}
	if err = c.logout(context.Background()); err != nil {
		t.Fatal(err)
	}
	if _, err = c.poll(context.Background()); !errors.Is(err, errCompanionLogin) {
		t.Fatalf("logged out poll %v", err)
	}
	if f.count("/api/v1/auth/account/logout") != 1 || f.count("/api/v1/companion/snapshot") != 1 {
		t.Fatal("wrong network actions")
	}
}

func TestCompanionEndpointRejectsInsecureOrUntrusted(t *testing.T) {
	f := newCompanionFixture(t)
	for _, raw := range []string{"http://localhost", "https://a:b@localhost", "https://localhost?token=a", "https://localhost#", "https://localhost/foo", "https://localhost/api%2Fv1", "//localhost", "https://"} {
		if _, err := secureCompanionOrigin(raw); !errors.Is(err, errSecureEndpoint) {
			t.Fatalf("accepted bad URL %s", raw)
		}
	}
	for _, raw := range []string{"https://example.invalid", "https://example.invalid/api/v1/", "https://example.invalid:8443/"} {
		if _, err := secureCompanionOrigin(raw); err != nil {
			t.Fatal("valid endpoint", err)
		}
	}
	// An untrusted local test certificate is not accepted by production roots.
	if _, err := probeCompanion(context.Background(), f.srv.URL, ""); err == nil {
		t.Fatal("untrusted TLS accepted")
	}
	if f.count("/api/v1/auth/account/login") != 0 {
		t.Fatal("untrusted TLS obtained credentials")
	}
	f.mu.Lock()
	f.capable = false
	f.mu.Unlock()
	if _, err := probeCompanionWithHTTP(context.Background(), f.srv.URL, "", companionHTTPWithTransport(f.srv.Client().Transport)); !errors.Is(err, errCompanionUnsupported) {
		t.Fatal("unsupported capability accepted", err)
	}
}

func TestCompanionRefusesRedirectAndInstanceChange(t *testing.T) {
	f := newCompanionFixture(t)
	e := f.endpoint(t)
	var redirected atomic.Int32
	target := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { redirected.Add(1) }))
	defer target.Close()
	f.mu.Lock()
	f.redirectPath = "/api/v1/auth/account/login"
	f.redirectURL = target.URL
	f.mu.Unlock()
	if _, err := e.login(context.Background(), fixtureInstance, "fixture-user", []byte("fictional test password")); err == nil {
		t.Fatal("redirect accepted")
	}
	if redirected.Load() != 0 {
		t.Fatal("redirect followed")
	}
	f.mu.Lock()
	f.redirectPath = ""
	f.id = "different-companion-instance"
	f.mu.Unlock()
	count := f.count("/api/v1/auth/account/login")
	if _, err := e.login(context.Background(), fixtureInstance, "fixture-user", []byte("fictional test password")); !errors.Is(err, errDifferentServer) {
		t.Fatal("instance change accepted", err)
	}
	if f.count("/api/v1/auth/account/login") != count {
		t.Fatal("credentials sent to different instance")
	}
	f.mu.Lock()
	f.id = fixtureInstance
	f.mu.Unlock()
	c := loginFixture(t, f)
	f.mu.Lock()
	f.snapshotID = "different-companion-instance"
	f.mu.Unlock()
	if _, err := c.poll(context.Background()); !errors.Is(err, errDifferentServer) {
		t.Fatal("response from changed instance accepted", err)
	}
	if _, err := c.poll(context.Background()); !errors.Is(err, errCompanionLogin) {
		t.Fatal("old session survived instance change", err)
	}
}

func TestCompanionRefreshNoRetryAfterLostResponse(t *testing.T) {
	f := newCompanionFixture(t)
	c := loginFixture(t, f)
	c.session.accessExpiry = time.Now().Add(20 * time.Second)
	if _, err := c.poll(context.Background()); err != nil {
		t.Fatal(err)
	}
	if !validCompanionToken(c.session.access) || c.session.access != fixtureToken(3) || f.count("/api/v1/auth/account/refresh") != 1 {
		t.Fatal("session did not rotate")
	}
	c.session.accessExpiry = time.Now().Add(20 * time.Second)
	f.mu.Lock()
	f.refreshFail = true
	f.mu.Unlock()
	if _, err := c.poll(context.Background()); !errors.Is(err, errCompanionLogin) {
		t.Fatal("uncertain refresh not invalidated", err)
	}
	if _, err := c.poll(context.Background()); !errors.Is(err, errCompanionLogin) {
		t.Fatal("uncertain session reused", err)
	}
	if f.count("/api/v1/auth/account/refresh") != 2 || f.count("/api/v1/companion/snapshot") != 1 {
		t.Fatal("refresh was retried or snapshot used uncertain token")
	}
}

func TestCompanionStrictSnapshotAndFreshness(t *testing.T) {
	now := time.Date(2026, 12, 28, 10, 0, 0, 0, time.UTC)
	good := fmt.Sprintf(`{"schema":1,"breed":"orange","vibe":"resting","observed_at_ms":%d,"focus_deadline_ms":%d}`, now.UnixMilli(), now.Add(10*time.Minute).UnixMilli())
	v, e := parseCompanionObservation([]byte(good), now.Add(-time.Second), now)
	if e != nil {
		t.Fatal(e)
	}
	d, ok := v.display(now.Add(10 * time.Second))
	if !ok || d.RemainingSeconds != 589 {
		t.Fatalf("bad conservative remaining %v", d)
	}
	if _, ok = v.display(now.Add(46 * time.Second)); ok {
		t.Fatal("stale display survived")
	}
	if _, ok = v.display(now.Add(-time.Second)); ok {
		t.Fatal("wall rollback survived")
	}
	aged := strings.Replace(good, fmt.Sprint(now.UnixMilli()), fmt.Sprint(now.Add(-20*time.Second).UnixMilli()), 1)
	av, err := parseCompanionObservation([]byte(aged), now.Add(-time.Second), now)
	if err != nil {
		t.Fatal(err)
	}
	ad, ok := av.display(now)
	if !ok || ad.RemainingSeconds != 600 {
		t.Fatalf("apparent age extended deadline %+v", ad)
	}
	if _, ok = av.display(now.Add(26 * time.Second)); ok {
		t.Fatal("server-aged result displayed beyond freshness limit")
	}
	overdue := strings.Replace(good, fmt.Sprint(now.Add(10*time.Minute).UnixMilli()), fmt.Sprint(now.Add(-time.Minute).UnixMilli()), 1)
	due, e := parseCompanionObservation([]byte(overdue), now, now)
	if e != nil {
		t.Fatal(e)
	}
	d, ok = due.display(now)
	if !ok || !d.AwaitingPhone || d.RemainingSeconds != 0 {
		t.Fatal("overdue falsely running")
	}
	for _, bad := range []string{
		good + "{}", strings.Replace(good, `"schema":1`, `"schema":1,"schema":1`, 1),
		strings.Replace(good, `"breed":"orange"`, `"breed":"unknown"`, 1), strings.Replace(good, `"vibe":"resting"`, `"vibe":"private note"`, 1),
		strings.Replace(good, `"focus_deadline_ms":`, `"private_id":`, 1),
		strings.Replace(good, fmt.Sprint(now.Add(10*time.Minute).UnixMilli()), "null", 1),
		strings.Replace(good, fmt.Sprint(now.Add(10*time.Minute).UnixMilli()), fmt.Sprint(now.Add(121*time.Minute).UnixMilli()), 1),
		strings.Replace(good, fmt.Sprint(now.UnixMilli()), fmt.Sprint(now.Add(-31*time.Second).UnixMilli()), 1),
		strings.Replace(good, fmt.Sprint(now.UnixMilli()), fmt.Sprint(now.Add(11*time.Second).UnixMilli()), 1),
	} {
		if _, err := parseCompanionObservation([]byte(bad), now, now); err == nil {
			t.Fatal("malformed response accepted", bad)
		}
	}
}

type fakeCompanion struct {
	value            companionObservation
	err              error
	calls            atomic.Int32
	started, release chan struct{}
}

func (f *fakeCompanion) poll(_ context.Context) (companionObservation, error) {
	f.calls.Add(1)
	if f.started != nil {
		close(f.started)
		<-f.release
	}
	return f.value, f.err
}
func TestCompanionPollerVisibilityEpochAndLateResponse(t *testing.T) {
	now := time.Now()
	old := &fakeCompanion{value: companionObservation{breed: "orange", vibe: "resting", observedMS: now.UnixMilli(), received: now}, started: make(chan struct{}), release: make(chan struct{})}
	newC := &fakeCompanion{value: companionObservation{breed: "calico", vibe: "playful", observedMS: now.UnixMilli(), received: now}}
	p := &companionPoller{}
	p.attach(old)
	if attempted, _ := p.pollIfDue(context.Background(), now); attempted {
		t.Fatal("hidden poll")
	}
	p.setVisible(true)
	finished := make(chan struct{})
	go func() { p.pollIfDue(context.Background(), now); close(finished) }()
	<-old.started
	if attempted, _ := p.pollIfDue(context.Background(), now); attempted {
		t.Fatal("concurrent poll")
	}
	p.attach(newC)
	if _, ok := p.display(now); ok {
		t.Fatal("old view survived account switch")
	}
	close(old.release)
	<-finished
	if _, ok := p.display(now); ok {
		t.Fatal("late observation republished")
	}
	if attempted, e := p.pollIfDue(context.Background(), now); !attempted || e != nil {
		t.Fatalf("new poll %v %v", attempted, e)
	}
	d, ok := p.display(now)
	if !ok || d.Breed != "calico" {
		t.Fatal("wrong active account projection")
	}
	if attempted, _ := p.pollIfDue(context.Background(), now.Add(29*time.Second)); attempted {
		t.Fatal("frequent poll")
	}
	p.setVisible(false)
	if _, ok = p.display(now); ok {
		t.Fatal("hidden data survived")
	}
	p.setVisible(true)
	newC.err = errCompanionNetwork
	if attempted, e := p.pollIfDue(context.Background(), now.Add(1*time.Second)); !attempted || !errors.Is(e, errCompanionNetwork) {
		t.Fatal("expected network failure")
	}
	if _, ok = p.display(now.Add(time.Second)); ok {
		t.Fatal("offline stale data survived")
	}
	newC.err = nil
	newC.value.observedMS -= 1000
	if _, e := p.pollIfDue(context.Background(), now.Add(32*time.Second)); !errors.Is(e, errCompanionResponse) {
		t.Fatal("server clock rollback accepted", e)
	}
	p.disconnect()
	if p.due(now.Add(time.Hour)) {
		t.Fatal("disconnected poll")
	}
}
