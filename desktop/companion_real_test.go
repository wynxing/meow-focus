package main

import (
	"bufio"
	"bytes"
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"fmt"
	"net/http"
	"os"
	"os/exec"
	"testing"
	"time"
)

// Cross-module integration: start the actual secure Go router in an isolated
// MemoryStore loopback fixture; exercise the *real desktop implementation*
// alongside a second synthetic phone client. No production credentials/data.
func TestRealServerCompanionClient(t *testing.T) {
	path := os.Getenv("MEOW_COMPANION_FIXTURE_BIN")
	if path == "" {
		t.Skip("optional isolated companion fixture binary not provided")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 35*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, path)
	stdin, err := cmd.StdinPipe()
	if err != nil {
		t.Fatal(err)
	}
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		t.Fatal(err)
	}
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	if err = cmd.Start(); err != nil {
		t.Fatal(err)
	}
	defer func() {
		stdin.Close()
		if e := cmd.Wait(); e != nil {
			t.Errorf("fixture shutdown: %v", e)
		}
	}()
	initial := bufio.NewScanner(stdout)
	if !initial.Scan() {
		t.Fatal("fixture readiness unavailable")
	}
	var data map[string]string
	if err = json.Unmarshal(initial.Bytes(), &data); err != nil {
		t.Fatal("invalid fixture readiness")
	}
	roots := x509.NewCertPool()
	if !roots.AppendCertsFromPEM([]byte(data["cert"])) {
		t.Fatal("fixture CA invalid")
	}
	transport := http.DefaultTransport.(*http.Transport).Clone()
	transport.TLSClientConfig = &tls.Config{RootCAs: roots, MinVersion: tls.VersionTLS12}
	httpClient := companionHTTPWithTransport(transport)
	endpoint, err := probeCompanionWithHTTP(ctx, data["url"], data["server_id"], httpClient)
	if err != nil {
		t.Fatal(err)
	}
	c, err := endpoint.login(ctx, data["server_id"], "companion-fixture-a", []byte("fixture-only companion test password 1!"))
	if err != nil {
		t.Fatal(err)
	}
	poll := func(want bool) companionObservation {
		t.Helper()
		v, err := c.poll(ctx)
		if err != nil {
			t.Fatal(err)
		}
		d, ok := v.display(time.Now())
		if !ok || d.HasCountdown != want || d.Breed != "ragdoll" {
			t.Fatalf("wrong real display %+v", d)
		}
		return v
	}
	type sessionResponse struct {
		Session struct {
			ID            int64
			StartedAt     time.Time `json:"started_at"`
			TargetMinutes int       `json:"target_minutes"`
		} `json:"session"`
	}
	phone := func(token, path string, body any, want int) []byte {
		t.Helper()
		raw, err := json.Marshal(body)
		if err != nil {
			t.Fatal(err)
		}
		req, err := http.NewRequestWithContext(ctx, "POST", data["url"]+path, bytes.NewReader(raw))
		if err != nil {
			t.Fatal(err)
		}
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("Authorization", "Bearer "+token)
		resp, err := httpClient.Do(req)
		if err != nil {
			t.Fatal(err)
		}
		defer resp.Body.Close()
		if resp.StatusCode != want {
			t.Fatalf("synthetic phone HTTP status %d want %d", resp.StatusCode, want)
		}
		var chunks bytes.Buffer
		chunks.ReadFrom(resp.Body)
		return chunks.Bytes()
	}
	start := func(token, key string, target int) sessionResponse {
		var r sessionResponse
		raw := phone(token, "/api/v1/focus/start-recoverable", map[string]any{"tag": "fixture private phone tag", "mode": "countdown", "target_minutes": target, "request_id": key}, 201)
		if err = json.Unmarshal(raw, &r); err != nil || r.Session.ID <= 0 {
			t.Fatal("fixture start failed")
		}
		return r
	}
	poll(false)
	start(data["phone_b"], "companion-fixture-partner-01", 40)
	poll(false) // partner start must never mint own timer
	own := start(data["phone_a"], "companion-fixture-own-0001", 25)
	v := poll(true)
	want := own.Session.StartedAt.Add(25 * time.Minute).UnixMilli()
	if v.deadlineMS != want || poll(true).deadlineMS != want {
		t.Fatal("desktop changed original server deadline")
	}
	phone(data["phone_a"], "/api/v1/focus/abort", map[string]any{"session_id": own.Session.ID}, 200)
	poll(false)
	phone(data["phone_b"], "/api/v1/couples/unbind", map[string]any{"immediate": false}, 200)
	if _, err = c.poll(ctx); err != errCompanionHouse {
		t.Fatal("desktop did not clear cooling household", err)
	}
	if err = c.logout(ctx); err != nil {
		t.Fatal(err)
	}
	if _, err = c.poll(ctx); err != errCompanionLogin {
		t.Fatal("logout stale session", err)
	}
	fmt.Fprintln(os.Stdout, "Isolated real secure router: companion account, partner isolation, original phone deadline, abort/cooling/logout all passed.")
}
