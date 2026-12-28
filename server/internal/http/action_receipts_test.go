package apphttp

import (
	"encoding/json"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
	"io"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"
)

func TestActionReceiptHTTP(t *testing.T) {
	st := store.NewMemoryStore()
	a, _ := st.LoginOrCreateUser("action-http-a")
	_, cat, err := st.AdoptAndCreateCouple(a.ID, "猫猫", "orange")
	if err != nil {
		t.Fatal(err)
	}
	sess, err := st.StartFocus(a.ID, "学习", "countdown", 25)
	if err != nil {
		t.Fatal(err)
	}
	if _, _, _, err = st.FinishFocus(a.ID, sess.ID, sess.StartedAt.Add(25*time.Minute)); err != nil {
		t.Fatal(err)
	}
	l := slog.New(slog.NewTextHandler(io.Discard, nil))
	ts := httptest.NewServer(NewRouter(l, st, realtime.NewHub(l), "test-secret"))
	defer ts.Close()
	type login struct {
		Token string `json:"token"`
	}
	owner := mustPost[login](t, ts.URL+"/api/v1/auth/login", "", map[string]any{"nickname": "action-http-a"})
	other := mustPost[login](t, ts.URL+"/api/v1/auth/login", "", map[string]any{"nickname": "action-http-b"})
	req := store.ActionRequest{RequestID: "http-action-key-0001", Action: "buy", CatID: cat.ID, ItemID: "staple_basic", Quantity: 1}
	first := mustPost[store.ActionReceipt](t, ts.URL+"/api/v1/actions", owner.Token, req)
	retry := mustPost[store.ActionReceipt](t, ts.URL+"/api/v1/actions", owner.Token, req)
	if first != retry || first.Outcome != "applied" {
		t.Fatalf("%+v %+v", first, retry)
	}
	for _, c := range []struct {
		token  string
		status int
	}{{owner.Token, 200}, {other.Token, 404}, {"", 401}} {
		q, _ := http.NewRequest("GET", ts.URL+"/api/v1/actions/"+req.RequestID, nil)
		if c.token != "" {
			q.Header.Set("Authorization", "Bearer "+c.token)
		}
		resp, err := http.DefaultClient.Do(q)
		if err != nil {
			t.Fatal(err)
		}
		if resp.StatusCode != c.status {
			resp.Body.Close()
			t.Fatalf("got %d want %d", resp.StatusCode, c.status)
		}
		if c.status == 200 {
			var r store.ActionReceipt
			if err = json.NewDecoder(resp.Body).Decode(&r); err != nil || r != first {
				t.Fatalf("%+v %v", r, err)
			}
		}
		resp.Body.Close()
	}
}
