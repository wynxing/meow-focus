package apphttp

import (
	"bytes"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func TestEndToEndCoupleLoop(t *testing.T) {
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	st := store.NewMemoryStore()
	hub := realtime.NewHub(logger)
	ts := httptest.NewServer(NewRouter(logger, st, hub))
	defer ts.Close()

	userA := mustPost[struct {
		User struct {
			ID int64 `json:"id"`
		} `json:"user"`
	}](t, ts.URL+"/api/v1/auth/login", 0, map[string]any{"nickname": "阿橘"})

	userB := mustPost[struct {
		User struct {
			ID int64 `json:"id"`
		} `json:"user"`
	}](t, ts.URL+"/api/v1/auth/login", 0, map[string]any{"nickname": "小丸子"})

	adopted := mustPost[struct {
		Couple struct {
			InviteCode string `json:"invite_code"`
		} `json:"couple"`
	}](t, ts.URL+"/api/v1/couples/adopt", userA.User.ID, map[string]any{
		"cat_name": "团子",
		"breed":    "orange",
	})

	_ = mustPost[map[string]any](t, ts.URL+"/api/v1/couples/pair", userB.User.ID, map[string]any{
		"invite_code": adopted.Couple.InviteCode,
	})

	started := mustPost[struct {
		Session struct {
			ID int64 `json:"id"`
		} `json:"session"`
	}](t, ts.URL+"/api/v1/focus/start", userA.User.ID, map[string]any{
		"tag":            "学习",
		"mode":           "countdown",
		"target_minutes": 25,
	})
	finished := mustPost[struct {
		User struct {
			Coins int `json:"coins"`
		} `json:"user"`
		Cat struct {
			Satiety int `json:"satiety"`
		} `json:"cat"`
	}](t, ts.URL+"/api/v1/focus/finish", userA.User.ID, map[string]any{
		"session_id": started.Session.ID,
	})
	if finished.User.Coins != 25 || finished.Cat.Satiety != 68 {
		t.Fatalf("unexpected focus finish result: coins=%d satiety=%d", finished.User.Coins, finished.Cat.Satiety)
	}

	_ = mustPost[map[string]any](t, ts.URL+"/api/v1/shop/buy", userA.User.ID, map[string]any{
		"item_id":  "staple_basic",
		"quantity": 1,
	})
	fed := mustPost[struct {
		Cat struct {
			Satiety int `json:"satiety"`
		} `json:"cat"`
		Log struct {
			Note string `json:"note"`
		} `json:"log"`
	}](t, ts.URL+"/api/v1/cat/feed", userA.User.ID, map[string]any{
		"item_id": "staple_basic",
		"note":    "留了小鱼干加油",
	})
	if fed.Cat.Satiety != 100 || fed.Log.Note != "留了小鱼干加油" {
		t.Fatalf("unexpected feed result: %+v", fed)
	}
}

func mustPost[T any](t *testing.T, url string, userID int64, body any) T {
	t.Helper()
	raw, _ := json.Marshal(body)
	req, _ := http.NewRequest(http.MethodPost, url, bytes.NewReader(raw))
	req.Header.Set("Content-Type", "application/json")
	if userID > 0 {
		req.Header.Set("X-User-ID", jsonNumber(userID))
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("POST %s failed: %v", url, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 400 {
		b, _ := io.ReadAll(resp.Body)
		t.Fatalf("POST %s status %d: %s", url, resp.StatusCode, string(b))
	}
	var out T
	if err := json.NewDecoder(resp.Body).Decode(&out); err != nil {
		t.Fatalf("decode %s failed: %v", url, err)
	}
	return out
}

func jsonNumber(v int64) string {
	b, _ := json.Marshal(v)
	return string(b)
}
