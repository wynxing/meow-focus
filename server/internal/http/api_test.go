package apphttp

import (
	"bytes"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/wynxing/meow-focus/server/internal/domain"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func TestEndToEndCoupleLoop(t *testing.T) {
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	st := store.NewMemoryStore()
	hub := realtime.NewHub(logger)
	fakeNow := time.Now().UTC()
	ts := httptest.NewServer(NewRouterWithClock(logger, st, hub, "test-secret", func() time.Time {
		return fakeNow
	}))
	defer ts.Close()

	userA := mustPost[struct {
		Token string `json:"token"`
		User  struct {
			ID int64 `json:"id"`
		} `json:"user"`
	}](t, ts.URL+"/api/v1/auth/login", "", map[string]any{"nickname": "阿橘"})

	userB := mustPost[struct {
		Token string `json:"token"`
		User  struct {
			ID int64 `json:"id"`
		} `json:"user"`
	}](t, ts.URL+"/api/v1/auth/login", "", map[string]any{"nickname": "小丸子"})

	adopted := mustPost[struct {
		Couple struct {
			InviteCode string `json:"invite_code"`
		} `json:"couple"`
	}](t, ts.URL+"/api/v1/couples/adopt", userA.Token, map[string]any{
		"cat_name": "团子",
		"breed":    "orange",
	})

	_ = mustPost[map[string]any](t, ts.URL+"/api/v1/couples/pair", userB.Token, map[string]any{
		"invite_code": adopted.Couple.InviteCode,
	})

	started := mustPost[struct {
		Session struct {
			ID int64 `json:"id"`
		} `json:"session"`
	}](t, ts.URL+"/api/v1/focus/start", userA.Token, map[string]any{
		"tag":            "学习",
		"mode":           "countdown",
		"target_minutes": 25,
	})

	fakeNow = time.Now().UTC().Add(25 * time.Minute)
	finished := mustPost[struct {
		User struct {
			Coins int `json:"coins"`
		} `json:"user"`
		Cat struct {
			Satiety int `json:"satiety"`
		} `json:"cat"`
	}](t, ts.URL+"/api/v1/focus/finish", userA.Token, map[string]any{
		"session_id": started.Session.ID,
	})
	if finished.User.Coins != 25 || finished.Cat.Satiety != 68 {
		t.Fatalf("unexpected focus finish result: coins=%d satiety=%d", finished.User.Coins, finished.Cat.Satiety)
	}

	// A delayed cancellation must not rewrite the completed settlement.
	abortBody, _ := json.Marshal(map[string]any{"session_id": started.Session.ID})
	abortReq, _ := http.NewRequest(http.MethodPost, ts.URL+"/api/v1/focus/abort", bytes.NewReader(abortBody))
	abortReq.Header.Set("Content-Type", "application/json")
	abortReq.Header.Set("Authorization", "Bearer "+userA.Token)
	abortResp, err := http.DefaultClient.Do(abortReq)
	if err != nil {
		t.Fatal(err)
	}
	abortResp.Body.Close()
	if abortResp.StatusCode != http.StatusBadRequest {
		t.Fatalf("expected 400 on abort of completed focus, got %d", abortResp.StatusCode)
	}

	_ = mustPost[map[string]any](t, ts.URL+"/api/v1/shop/buy", userA.Token, map[string]any{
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
	}](t, ts.URL+"/api/v1/cat/feed", userA.Token, map[string]any{
		"item_id": "staple_basic",
		"note":    "留了小鱼干加油",
	})
	if fed.Cat.Satiety != 100 || fed.Log.Note != "留了小鱼干加油" {
		t.Fatalf("unexpected feed result: %+v", fed)
	}
}

func TestAuthRejectionSelfPairAndAntiCheat(t *testing.T) {
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	st := store.NewMemoryStore()
	hub := realtime.NewHub(logger)
	ts := httptest.NewServer(NewRouter(logger, st, hub, "test-secret"))
	defer ts.Close()

	// 1. Spoofing X-User-ID without signed Bearer token must return 401.
	req, _ := http.NewRequest(http.MethodGet, ts.URL+"/api/v1/auth/me", nil)
	req.Header.Set("X-User-ID", "1")
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatalf("GET /auth/me failed: %v", err)
	}
	resp.Body.Close()
	if resp.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401 without bearer token, got %d", resp.StatusCode)
	}

	// 2. Tampered token must return 401.
	reqBad, _ := http.NewRequest(http.MethodGet, ts.URL+"/api/v1/auth/me", nil)
	reqBad.Header.Set("Authorization", "Bearer invalid.sig")
	respBad, err := http.DefaultClient.Do(reqBad)
	if err != nil {
		t.Fatalf("GET /auth/me bad token failed: %v", err)
	}
	respBad.Body.Close()
	if respBad.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401 on invalid token, got %d", respBad.StatusCode)
	}

	// 2b. Query ?token= must only work on SSE /realtime/stream, never on REST endpoints.
	login := mustPost[struct {
		Token string `json:"token"`
	}](t, ts.URL+"/api/v1/auth/login", "", map[string]any{"nickname": "防刷测试"})

	reqQuery, _ := http.NewRequest(http.MethodGet, ts.URL+"/api/v1/auth/me?token="+login.Token, nil)
	respQuery, err := http.DefaultClient.Do(reqQuery)
	if err != nil {
		t.Fatalf("GET /auth/me query token failed: %v", err)
	}
	respQuery.Body.Close()
	if respQuery.StatusCode != http.StatusUnauthorized {
		t.Fatalf("expected 401 when passing ?token= to REST endpoint, got %d", respQuery.StatusCode)
	}

	adopted := mustPost[struct {
		Couple struct {
			InviteCode string `json:"invite_code"`
		} `json:"couple"`
	}](t, ts.URL+"/api/v1/couples/adopt", login.Token, map[string]any{
		"cat_name": "团子",
		"breed":    "orange",
	})

	// 3. Pairing with own invite code must fail with 400.
	selfPairBody, _ := json.Marshal(map[string]any{"invite_code": adopted.Couple.InviteCode})
	selfReq, _ := http.NewRequest(http.MethodPost, ts.URL+"/api/v1/couples/pair", bytes.NewReader(selfPairBody))
	selfReq.Header.Set("Content-Type", "application/json")
	selfReq.Header.Set("Authorization", "Bearer "+login.Token)
	selfResp, err := http.DefaultClient.Do(selfReq)
	if err != nil {
		t.Fatalf("self pair request failed: %v", err)
	}
	selfResp.Body.Close()
	if selfResp.StatusCode != http.StatusBadRequest {
		t.Fatalf("expected 400 on self pair, got %d", selfResp.StatusCode)
	}

	// 4. Instant focus finish (< 1m elapsed) must grant 0 coins and 0 drain.
	started := mustPost[struct {
		Session struct {
			ID int64 `json:"id"`
		} `json:"session"`
	}](t, ts.URL+"/api/v1/focus/start", login.Token, map[string]any{
		"tag":            "学习",
		"mode":           "countdown",
		"target_minutes": 25,
	})
	finished := mustPost[struct {
		Session struct {
			ActualMinutes int `json:"actual_minutes"`
			CoinsEarned   int `json:"coins_earned"`
			SatietyDrain  int `json:"satiety_drain"`
		} `json:"session"`
	}](t, ts.URL+"/api/v1/focus/finish", login.Token, map[string]any{
		"session_id": started.Session.ID,
	})
	if finished.Session.ActualMinutes != 0 || finished.Session.CoinsEarned != 0 || finished.Session.SatietyDrain != 0 {
		t.Fatalf("expected 0 rewards on instant finish, got %+v", finished.Session)
	}
}

func TestUnbindCancelAndUniqueDecorEquip(t *testing.T) {
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	st := store.NewMemoryStore()
	hub := realtime.NewHub(logger)
	fakeNow := time.Now().UTC()
	ts := httptest.NewServer(NewRouterWithClock(logger, st, hub, "test-secret", func() time.Time {
		return fakeNow
	}))
	defer ts.Close()

	userA := mustPost[struct {
		Token string `json:"token"`
	}](t, ts.URL+"/api/v1/auth/login", "", map[string]any{"nickname": "解绑测试A"})
	userB := mustPost[struct {
		Token string `json:"token"`
	}](t, ts.URL+"/api/v1/auth/login", "", map[string]any{"nickname": "解绑测试B"})

	adopted := mustPost[struct {
		Couple struct {
			InviteCode string `json:"invite_code"`
		} `json:"couple"`
	}](t, ts.URL+"/api/v1/couples/adopt", userA.Token, map[string]any{
		"cat_name": "麻薯",
		"breed":    "calico",
	})
	_ = mustPost[map[string]any](t, ts.URL+"/api/v1/couples/pair", userB.Token, map[string]any{
		"invite_code": adopted.Couple.InviteCode,
	})

	// Request unbind -> enters cooling
	cooling := mustPost[struct {
		Couple struct {
			Status string `json:"status"`
		} `json:"couple"`
	}](t, ts.URL+"/api/v1/couples/unbind", userA.Token, map[string]any{"immediate": false})
	if cooling.Couple.Status != "cooling" {
		t.Fatalf("expected cooling status, got %s", cooling.Couple.Status)
	}

	// Cancel unbind -> restores active (works for either partner)
	canceled := mustPost[struct {
		Couple struct {
			Status string `json:"status"`
		} `json:"couple"`
	}](t, ts.URL+"/api/v1/couples/unbind/cancel", userB.Token, map[string]any{})
	if canceled.Couple.Status != "active" {
		t.Fatalf("expected active status after cancel, got %s", canceled.Couple.Status)
	}

	// Second cancel while active must return 409
	cancelAgainReq, _ := http.NewRequest(http.MethodPost, ts.URL+"/api/v1/couples/unbind/cancel", bytes.NewReader([]byte("{}")))
	cancelAgainReq.Header.Set("Authorization", "Bearer "+userA.Token)
	cancelAgainResp, err := http.DefaultClient.Do(cancelAgainReq)
	if err != nil {
		t.Fatalf("second cancel failed: %v", err)
	}
	cancelAgainResp.Body.Close()
	if cancelAgainResp.StatusCode != http.StatusConflict {
		t.Fatalf("expected 409 on cancel outside cooling, got %d", cancelAgainResp.StatusCode)
	}

	// Earn 120m+ coins (3x45m = 135 coins) and buy/equip toy_feather; second buy must return 409
	for i := 0; i < 3; i++ {
		stSess := mustPost[struct {
			Session struct {
				ID int64 `json:"id"`
			} `json:"session"`
		}](t, ts.URL+"/api/v1/focus/start", userA.Token, map[string]any{
			"tag": "学习", "mode": "countdown", "target_minutes": 45,
		})
		fakeNow = fakeNow.Add(45 * time.Minute)
		_ = mustPost[map[string]any](t, ts.URL+"/api/v1/focus/finish", userA.Token, map[string]any{
			"session_id": stSess.Session.ID,
		})
	}

	_ = mustPost[map[string]any](t, ts.URL+"/api/v1/shop/buy", userA.Token, map[string]any{
		"item_id": "toy_feather", "quantity": 1,
	})
	dupBody, _ := json.Marshal(map[string]any{"item_id": "toy_feather", "quantity": 1})
	dupReq, _ := http.NewRequest(http.MethodPost, ts.URL+"/api/v1/shop/buy", bytes.NewReader(dupBody))
	dupReq.Header.Set("Content-Type", "application/json")
	dupReq.Header.Set("Authorization", "Bearer "+userA.Token)
	dupResp, err := http.DefaultClient.Do(dupReq)
	if err != nil {
		t.Fatalf("duplicate toy buy failed: %v", err)
	}
	dupResp.Body.Close()
	if dupResp.StatusCode != http.StatusConflict {
		t.Fatalf("expected 409 on duplicate toy buy, got %d", dupResp.StatusCode)
	}

	equipped := mustPost[struct {
		Inventory struct {
			IsEquipped bool `json:"is_equipped"`
		} `json:"inventory"`
	}](t, ts.URL+"/api/v1/shop/decor/equip", userA.Token, map[string]any{
		"item_id": "toy_feather", "equipped": false,
	})
	if equipped.Inventory.IsEquipped {
		t.Fatalf("expected toy_feather to unequip cleanly")
	}
}

func TestWeeklyFocusAuthAndOwnHistory(t *testing.T) {
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	st := store.NewMemoryStore()
	hub := realtime.NewHub(logger)
	now := time.Now().UTC()
	ts := httptest.NewServer(NewRouterWithClock(logger, st, hub, "test-secret", func() time.Time { return now }))
	defer ts.Close()

	login := func(nickname string) string {
		return mustPost[struct {
			Token string `json:"token"`
		}](t, ts.URL+"/api/v1/auth/login", "", map[string]any{"nickname": nickname}).Token
	}
	own, other := login("周报本人"), login("周报另一人")
	settle := func(token string, minutes int) {
		start := mustPost[struct {
			Session domain.FocusSession `json:"session"`
		}](t, ts.URL+"/api/v1/focus/start", token, map[string]any{"target_minutes": minutes, "mode": "countdown"})
		now = start.Session.StartedAt.Add(time.Duration(minutes) * time.Minute)
		_ = mustPost[map[string]any](t, ts.URL+"/api/v1/focus/finish", token, map[string]any{"session_id": start.Session.ID})
	}
	settle(own, 25)
	settle(other, 45)
	req, _ := http.NewRequest(http.MethodGet, ts.URL+"/api/v1/focus/weekly", nil)
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	res.Body.Close()
	if res.StatusCode != http.StatusUnauthorized {
		t.Fatalf("unauthorized weekly report status %d", res.StatusCode)
	}
	req, _ = http.NewRequest(http.MethodGet, ts.URL+"/api/v1/focus/weekly", nil)
	req.Header.Set("Authorization", "Bearer "+own)
	res, err = http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		t.Fatalf("weekly report status %d", res.StatusCode)
	}
	var week domain.FocusWeek
	if err := json.NewDecoder(res.Body).Decode(&week); err != nil {
		t.Fatal(err)
	}
	minutes, sessions, coins := 0, 0, 0
	for _, day := range week.Days {
		minutes += day.Minutes
		sessions += day.Sessions
		coins += day.Coins
	}
	if len(week.Days) != 7 || minutes != 25 || sessions != 1 || coins != 25 {
		t.Fatalf("weekly report includes incorrect or another user's data: %+v", week)
	}
	if week.Timezone != "UTC" {
		t.Fatalf("old client default changed: %s", week.Timezone)
	}
	for _, query := range []string{"?timezone=Asia%2FShanghai", "?timezone=America%2FNew_York", "?timezone=Local", "?timezone=..%2Fzoneinfo", "?timezone=UTC&timezone=UTC", "?timezone=NoSuch%2FZone"} {
		req, _ := http.NewRequest(http.MethodGet, ts.URL+"/api/v1/focus/weekly"+query, nil)
		req.Header.Set("Authorization", "Bearer "+own)
		response, err := http.DefaultClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		if query == "?timezone=Asia%2FShanghai" || query == "?timezone=America%2FNew_York" {
			var local domain.FocusWeek
			if response.StatusCode != 200 {
				t.Fatalf("valid zone %s: %d", query, response.StatusCode)
			}
			if err := json.NewDecoder(response.Body).Decode(&local); err != nil {
				t.Fatal(err)
			}
			zone, err := time.LoadLocation(req.URL.Query().Get("timezone"))
			if err != nil {
				t.Fatal(err)
			}
			if local.Timezone != zone.String() || local.Days[6].Date != now.In(zone).Format("2006-01-02") {
				t.Fatalf("wrong zone report %+v", local)
			}
			count := 0
			for _, day := range local.Days {
				count += day.Sessions
			}
			if count != 1 {
				t.Fatalf("personal isolation %+v", local)
			}
		} else if response.StatusCode != 400 {
			t.Fatalf("invalid query %s: %d", query, response.StatusCode)
		}
		response.Body.Close()
	}

}

func mustPost[T any](t *testing.T, url, token string, body any) T {
	t.Helper()
	raw, _ := json.Marshal(body)
	req, _ := http.NewRequest(http.MethodPost, url, bytes.NewReader(raw))
	req.Header.Set("Content-Type", "application/json")
	if token != "" {
		req.Header.Set("Authorization", "Bearer "+token)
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
