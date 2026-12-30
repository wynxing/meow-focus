package apphttp

import (
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"reflect"
	"testing"
	"time"

	"github.com/wynxing/meow-focus/server/internal/domain"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func TestCatSurprisesFromRealFocusHTTP(t *testing.T) {
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	st := store.NewMemoryStore()
	now := time.Now().UTC()
	ts := httptest.NewServer(NewRouterWithClock(logger, st, realtime.NewHub(logger), "test-secret", func() time.Time { return now }))
	defer ts.Close()
	type login struct {
		Token string `json:"token"`
	}
	loginAs := func(name string) string {
		return mustPost[login](t, ts.URL+"/api/v1/auth/login", "", map[string]any{"nickname": name}).Token
	}
	a, b, c := loginAs("album_a"), loginAs("album_b"), loginAs("album_c")
	adopted := mustPost[struct {
		Couple domain.Couple `json:"couple"`
	}](t, ts.URL+"/api/v1/couples/adopt", a, map[string]any{"cat_name": "奶糖", "breed": "orange"})
	mustPost[map[string]any](t, ts.URL+"/api/v1/couples/pair", b, map[string]any{"invite_code": adopted.Couple.InviteCode})
	get := func(token string, want int) []string {
		t.Helper()
		req, _ := http.NewRequest(http.MethodGet, ts.URL+"/api/v1/couples/dashboard", nil)
		if token != "" {
			req.Header.Set("Authorization", "Bearer "+token)
		}
		resp, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		if resp.StatusCode != want {
			t.Fatalf("dashboard status %d want %d", resp.StatusCode, want)
		}
		if want != http.StatusOK {
			return nil
		}
		var dash struct {
			CatSurprises []string `json:"cat_surprises"`
		}
		if err = json.NewDecoder(resp.Body).Decode(&dash); err != nil {
			t.Fatal(err)
		}
		return dash.CatSurprises
	}
	if got := get(a, 200); got == nil || len(got) != 0 {
		t.Fatalf("initial album %+v", got)
	}
	started := mustPost[struct {
		Session domain.FocusSession `json:"session"`
	}](t, ts.URL+"/api/v1/focus/start-recoverable", a, map[string]any{
		"request_id": "cat-surprise-real-focus", "tag": "阅读", "mode": "countdown", "target_minutes": 10,
	})
	now = started.Session.StartedAt.Add(10 * time.Minute)
	mustPost[map[string]any](t, ts.URL+"/api/v1/focus/finish", a, map[string]any{"session_id": started.Session.ID})
	found := get(a, 200)
	if len(found) != 1 || found[0] == domain.TogetherSurprise {
		t.Fatalf("unexpected gift %+v", found)
	}
	if got := get(b, 200); !reflect.DeepEqual(found, got) {
		t.Fatalf("different partner album %+v vs %+v", found, got)
	}
	get("", 401)
	get(c, 422)
}
