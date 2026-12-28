package apphttp

import (
	"encoding/json"
	"fmt"
	"github.com/wynxing/meow-focus/server/internal/domain"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestRecoverableFocusHTTP(t *testing.T) {
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	st := store.NewMemoryStore()
	hub := realtime.NewHub(logger)
	now := time.Now().UTC()
	ts := httptest.NewServer(NewRouterWithClock(logger, st, hub, "test-secret", func() time.Time { return now }))
	defer ts.Close()
	type login struct {
		Token string `json:"token"`
	}
	a := mustPost[login](t, ts.URL+"/api/v1/auth/login", "", map[string]any{"nickname": "recovery_owner"})
	b := mustPost[login](t, ts.URL+"/api/v1/auth/login", "", map[string]any{"nickname": "recovery_other"})
	type receipt struct {
		Session domain.FocusSession `json:"session"`
	}
	key := "mobile-request-12345"
	body := map[string]any{"tag": "学习", "mode": "countdown", "target_minutes": 10, "request_id": key}
	path := ts.URL + "/api/v1/focus/start-recoverable"
	first := mustPost[receipt](t, path, a.Token, body)
	retry := mustPost[receipt](t, path, a.Token, body)
	if first.Session.ID != retry.Session.ID || !first.Session.StartedAt.Equal(retry.Session.StartedAt) {
		t.Fatalf("retry changed session: %+v %+v", first, retry)
	}
	get := func(path, token string, status int) receipt {
		t.Helper()
		req, _ := http.NewRequest(http.MethodGet, ts.URL+path, nil)
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		if resp.StatusCode != status {
			t.Fatalf("GET %s got %d want %d", path, resp.StatusCode, status)
		}
		var out receipt
		if status == 200 {
			if err := json.NewDecoder(resp.Body).Decode(&out); err != nil {
				t.Fatal(err)
			}
		}
		return out
	}
	lookup := fmt.Sprintf("/api/v1/focus/session/%d", first.Session.ID)
	if got := get("/api/v1/focus/request/"+key, a.Token, 200); got.Session.ID != first.Session.ID {
		t.Fatal(got)
	}
	get(lookup, b.Token, 404)
	get("/api/v1/focus/request/"+key, b.Token, 404)
	get(lookup, "", 401)
	now = first.Session.StartedAt.Add(10 * time.Minute)
	mustPost[receipt](t, ts.URL+"/api/v1/focus/finish", a.Token, map[string]any{"session_id": first.Session.ID})
	if got := get(lookup, a.Token, 200); got.Session.Status != "completed" || got.Session.CoinsEarned != 10 {
		t.Fatalf("receipt: %+v", got)
	}
}
