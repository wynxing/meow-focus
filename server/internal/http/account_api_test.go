package apphttp

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/wynxing/meow-focus/server/internal/account"
	"github.com/wynxing/meow-focus/server/internal/httpx"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func TestSecureAccountHTTP(t *testing.T) {
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	st := store.NewMemoryStore()
	hub := realtime.NewHub(logger)
	a, err := st.LoginOrCreateUser("test-old-user")
	if err != nil {
		t.Fatal(err)
	}
	b, err := st.LoginOrCreateUser("test-partner")
	if err != nil {
		t.Fatal(err)
	}
	couple, _, err := st.AdoptAndCreateCouple(a.ID, "猫", "orange")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err = st.PairByInviteCode(b.ID, couple.InviteCode); err != nil {
		t.Fatal(err)
	}
	svc := account.New(st, nil)
	invite, err := svc.IssueClaim(a.ID)
	if err != nil {
		t.Fatal(err)
	}
	router := NewSecureRouter(logger, st, hub, svc, "fixture-instance-123", nil)
	s := httptest.NewTLSServer(router)
	defer s.Close()
	client := s.Client()
	client.Timeout = 8 * time.Second
	call := func(method, path, token string, data any, expected int) map[string]any {
		t.Helper()
		var body io.Reader
		if data != nil {
			bin, e := json.Marshal(data)
			if e != nil {
				t.Fatal(e)
			}
			body = bytes.NewReader(bin)
		}
		req, e := http.NewRequest(method, s.URL+path, body)
		if e != nil {
			t.Fatal(e)
		}
		req.Header.Set("X-User-ID", "1")
		if data != nil {
			req.Header.Set("Content-Type", "application/json")
		}
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		resp, e := client.Do(req)
		if e != nil {
			t.Fatal(e)
		}
		defer resp.Body.Close()
		if resp.StatusCode != expected {
			b, _ := io.ReadAll(resp.Body)
			t.Fatalf("%s %s status=%d want=%d body=%s", method, path, resp.StatusCode, expected, b)
		}
		if resp.Header.Get("Cache-Control") != "no-store" {
			t.Fatal("missing no-store")
		}
		if expected == http.StatusNoContent {
			return nil
		}
		var out map[string]any
		if e = json.NewDecoder(resp.Body).Decode(&out); e != nil {
			t.Fatal(e)
		}
		return out
	}
	health := call("GET", "/healthz", "", nil, 200)
	if health["auth_mode"] != "account" || health["server_id"] != "fixture-instance-123" {
		t.Fatal("invalid capability")
	}
	plain := httptest.NewServer(router)
	defer plain.Close()
	req, _ := http.NewRequest("GET", plain.URL+"/healthz", nil)
	req.Header.Set("X-Forwarded-Proto", "https")
	resp, e := plain.Client().Do(req)
	if e != nil {
		t.Fatal(e)
	}
	resp.Body.Close()
	if resp.StatusCode != 426 {
		t.Fatal("plaintext/proxy bypass")
	}
	call("POST", "/api/v1/auth/login", "", map[string]string{"nickname": a.Nickname}, 426)
	oldToken, e := httpx.SignToken(a.ID, "fixture-only-signing-key", time.Now(), time.Hour)
	if e != nil {
		t.Fatal(e)
	}
	call("GET", "/api/v1/auth/me", oldToken, nil, 401)
	call("GET", "/api/v1/couples/dashboard", oldToken, nil, 401)
	call("GET", "/api/v1/auth/me", "", nil, 401)

	pass := "fictional long test password 1!"
	replacement := "fictional long reset password 2!"
	call("POST", "/api/v1/auth/account/claim", "", map[string]string{"code": couple.InviteCode, "login": "test-login", "password": pass}, 401)
	en := call("POST", "/api/v1/auth/account/claim", "", map[string]string{"code": invite.Code, "login": "test-login", "password": pass}, 201)
	if int64(en["user_id"].(float64)) != a.ID {
		t.Fatal("old UID replaced")
	}
	recoverCode := en["recovery_code"].(string)
	call("POST", "/api/v1/auth/account/login", "", map[string]string{"login": "test-login", "password": "wrong"}, 401)
	call("POST", "/api/v1/auth/account/login", "", map[string]string{"login": "no-such-login", "password": pass}, 401)
	login := call("POST", "/api/v1/auth/account/login", "", map[string]string{"login": "test-login", "password": pass}, 200)
	token := login["access_token"].(string)
	refresh := login["refresh_token"].(string)
	me := call("GET", "/api/v1/auth/me", token, nil, 200)
	if int64(me["user"].(map[string]any)["id"].(float64)) != a.ID {
		t.Fatal("not original user")
	}
	call("GET", "/api/v1/couples/dashboard", token, nil, 200)
	call("GET", "/api/v1/realtime/stream?token="+token, "", nil, 401)
	rotated := call("POST", "/api/v1/auth/account/refresh", "", map[string]string{"refresh_token": refresh}, 200)
	call("GET", "/api/v1/auth/me", token, nil, 401)
	call("POST", "/api/v1/auth/account/refresh", "", map[string]string{"refresh_token": refresh}, 401)
	token = rotated["access_token"].(string)
	// Verify real HTTPS SSE: see an event while valid, then revoke and
	// send another event. A revoked stream must close without delivering it.
	ctx, cancel := context.WithTimeout(context.Background(), 7*time.Second)
	defer cancel()
	streamReq, _ := http.NewRequestWithContext(ctx, "GET", s.URL+"/api/v1/realtime/stream", nil)
	streamReq.Header.Set("Authorization", "Bearer "+token)
	stream, e := client.Do(streamReq)
	if e != nil {
		t.Fatal(e)
	}
	defer stream.Body.Close()
	if stream.StatusCode != 200 {
		t.Fatal("SSE denied")
	}
	reader := bufio.NewReader(stream.Body)
	hub.NotifyCouple(couple.ID, "test-visible", nil)
	line, e := reader.ReadString('\n')
	if e != nil || !strings.Contains(line, "test-visible") {
		t.Fatalf("missing SSE event: %q %v", line, e)
	}
	// Consume remainder of this event before logout.
	for {
		line, e = reader.ReadString('\n')
		if e != nil {
			t.Fatal(e)
		}
		if line == "\n" {
			break
		}
	}
	call("POST", "/api/v1/auth/account/logout", token, nil, 204)
	hub.NotifyCouple(couple.ID, "must-not-deliver", nil)
	body, e := io.ReadAll(reader)
	if e != nil {
		t.Fatal(e)
	}
	if strings.Contains(string(body), "must-not-deliver") {
		t.Fatal("revoked stream leaked event")
	}
	call("GET", "/api/v1/auth/me", token, nil, 401)
	call("POST", "/api/v1/auth/account/recover", "", map[string]string{"login": "test-login", "recovery_code": recoverCode, "password": replacement}, 200)
	call("POST", "/api/v1/auth/account/recover", "", map[string]string{"login": "test-login", "recovery_code": recoverCode, "password": replacement}, 401)
	call("POST", "/api/v1/auth/account/login", "", map[string]string{"login": "test-login", "password": replacement}, 200)
}

func TestSecureAccountBodyValidation(t *testing.T) {
	log := slog.New(slog.NewTextHandler(io.Discard, nil))
	st := store.NewMemoryStore()
	ts := httptest.NewTLSServer(NewSecureRouter(log, st, realtime.NewHub(log), account.New(st, nil), "fixture-instance-456", nil))
	defer ts.Close()
	for _, tt := range []struct {
		body, content string
		status        int
	}{
		{`{"login":"a","password":"x"} {}`, "application/json", 400},
		{`{"nickname":"a"}`, "application/json", 400},
		{strings.Repeat("x", 20<<10), "application/json", 400},
		{`{}`, "text/plain", 415},
	} {
		req, _ := http.NewRequest("POST", ts.URL+"/api/v1/auth/account/login", strings.NewReader(tt.body))
		req.Header.Set("Content-Type", tt.content)
		resp, e := ts.Client().Do(req)
		if e != nil {
			t.Fatal(e)
		}
		resp.Body.Close()
		if resp.StatusCode != tt.status {
			t.Fatalf("status %d want %d", resp.StatusCode, tt.status)
		}
	}
}

func TestPasswordPolicyV2OverHTTPS(t *testing.T) {
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	st := store.NewMemoryStore()
	svc := account.New(st, nil)
	invite, e := svc.InviteNew("fixture")
	if e != nil {
		t.Fatal(e)
	}
	s := httptest.NewTLSServer(NewSecureRouter(logger, st, realtime.NewHub(logger), svc, "fixture-instance-123", nil))
	defer s.Close()
	client := s.Client()
	resp, e := client.Get(s.URL + "/healthz")
	if e != nil {
		t.Fatal(e)
	}
	var health map[string]string
	e = json.NewDecoder(resp.Body).Decode(&health)
	resp.Body.Close()
	if e != nil || health["password_policy"] != "v2" {
		t.Fatal("policy capability missing")
	}
	post := func(path string, payload map[string]string, want int) map[string]any {
		t.Helper()
		data, e := json.Marshal(payload)
		if e != nil {
			t.Fatal(e)
		}
		resp, e := client.Post(s.URL+path, "application/json", bytes.NewReader(data))
		if e != nil {
			t.Fatal(e)
		}
		defer resp.Body.Close()
		var out map[string]any
		if e = json.NewDecoder(resp.Body).Decode(&out); e != nil {
			t.Fatal(e)
		}
		if resp.StatusCode != want {
			t.Fatalf("unexpected status: %d, want %d", resp.StatusCode, want)
		}
		return out
	}
	claim := "/api/v1/auth/account/claim"
	for _, tc := range []struct{ p, r string }{
		{"a1short", "too_short"}, {"lettersOnly", "missing_digit"}, {"87654321", "missing_letter"}, {"Password123", "common"},
	} {
		out := post(claim, map[string]string{"code": invite.Code, "login": "fixture_a", "password": tc.p}, 400)
		if out["error"] != "password_policy" || out["reason"] != tc.r || len(out) != 2 {
			t.Fatalf("incorrect reason %s", tc.r)
		}
	}
	// A valid 8-character password succeeds after failed validation without
	// consuming/reissuing the invitation or requiring an uppercase letter.
	en := post(claim, map[string]string{"code": invite.Code, "login": "fixture_a", "password": "luna7cat"}, 201)
	if int64(en["user_id"].(float64)) != invite.UserID {
		t.Fatal("wrong enrollment")
	}
	post("/api/v1/auth/account/login", map[string]string{"login": "fixture_a", "password": "luna7cat"}, 200)
	// Failed sign-in still returns no password-policy information.
	out := post("/api/v1/auth/account/login", map[string]string{"login": "fixture_a", "password": "short"}, 401)
	if out["reason"] != nil {
		t.Fatal("policy leaked during login")
	}
}
