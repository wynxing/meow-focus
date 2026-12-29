package main

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"testing"
	"time"

	"github.com/wynxing/meow-focus/desktop/internal/companionfixture"
)

func TestIsolatedLauncherRealChildrenAndPhoneControls(t *testing.T) {
	path := os.Getenv("MEOW_COMPANION_FIXTURE_BIN")
	helper := os.Getenv("MEOW_COMPANION_PET_HELPER_BIN")
	if path == "" || helper == "" {
		t.Skip("optional isolated launcher binaries not provided")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 35*time.Second)
	defer cancel()
	server, ready, e := companionfixture.StartServer(ctx, path)
	if e != nil {
		t.Fatal(e)
	}
	defer server.Stop()
	// A second process must generate a different trust root/port, never
	// reuse a fixed testing key. The first transport cannot reach it.
	server2, ready2, e := companionfixture.StartServer(ctx, path)
	if e != nil {
		t.Fatal(e)
	}
	defer server2.Stop()
	if ready.Cert == ready2.Cert || ready.URL == ready2.URL {
		t.Fatal("fixture instance reused TLS identity or port")
	}
	client, e := ready.Offer.Client()
	if e != nil {
		t.Fatal(e)
	}
	if _, e = client.Get(ready2.URL + "/healthz"); e == nil {
		t.Fatal("fixture transport accepted another port")
	}
	cross := ready.Offer
	cross.URL = ready2.URL
	wrongRoot, e := cross.Client()
	if e != nil {
		t.Fatal(e)
	}
	if _, e = wrongRoot.Get(cross.URL + "/healthz"); e == nil {
		t.Fatal("fixture trusted another ephemeral CA")
	}
	server2.Stop()
	// The headless helper exercises the same bounded offer and EOF protocol
	// as the Windows GUI. It does not receive the fake phone capability.
	pet, e := companionfixture.StartPet(ctx, helper, ready.Offer)
	if e != nil {
		t.Fatal(e)
	}
	defer pet.Stop()
	select {
	case <-pet.Done:
		t.Fatal("helper unexpectedly stopped", pet.Err())
	case <-time.After(120 * time.Millisecond):
	}
	pet.Stop()
	if e = pet.Err(); e != nil {
		t.Fatal("helper did not exit cleanly on pipe EOF", e)
	}
	endpoint, e := probeCompanionWithHTTP(ctx, ready.URL, ready.ServerID, client)
	if e != nil {
		t.Fatal(e)
	}
	c, e := endpoint.login(ctx, ready.ServerID, companionfixture.LoginA, []byte(companionfixture.Password))
	if e != nil {
		t.Fatal(e)
	}
	phone, e := companionfixture.NewPhone(ready)
	if e != nil {
		t.Fatal(e)
	}
	poll := func(want bool) companionObservation {
		t.Helper()
		v, e := c.poll(ctx)
		if e != nil {
			t.Fatal(e)
		}
		d, ok := v.display(time.Now())
		if !ok || d.HasCountdown != want || d.Breed != "ragdoll" {
			t.Fatalf("wrong display %+v", d)
		}
		return v
	}
	act := func(k string) {
		t.Helper()
		if _, e := phone.Action(ctx, k); e != nil {
			t.Fatal(e)
		}
	}
	poll(false)
	act("3")
	poll(false)
	act("1")
	deadline := poll(true).deadlineMS
	if deadline <= 0 || poll(true).deadlineMS != deadline {
		t.Fatal("original fixture deadline not stable")
	}
	act("2")
	poll(false)
	act("5")
	if _, e = c.poll(ctx); !errors.Is(e, errCompanionHouse) {
		t.Fatal("cooling did not clear trusted scope", e)
	}
	act("6")
	poll(false)
	act("4")
	if e = c.logout(ctx); e != nil {
		t.Fatal(e)
	}
	server.Stop()
	if e = server.Err(); e != nil {
		t.Fatal("server did not exit cleanly on EOF", e)
	}
	if _, e = client.Get(ready.URL + "/healthz"); e == nil {
		t.Fatal("stopped server still responding")
	}
}

func TestFixtureHandshakeRejectsMalformedInput(t *testing.T) {
	for _, data := range []string{
		`{"url":"https://example.invalid:443","cert":"x","server_id":"meowfocus-isolated-fixture"}`,
		`{"url":"https://127.0.0.1:12345","cert":"x","server_id":"meowfocus-isolated-fixture"}`,
		`{"url":"https://127.0.0.1:12345","cert":"x","server_id":"foo","server_id":"meowfocus-isolated-fixture"}`,
		`{"url":"https://127.0.0.1:12345","cert":"x","server_id":"meowfocus-isolated-fixture","phone_a":"fake"}`,
		`{"url":null,"cert":"x","server_id":"meowfocus-isolated-fixture"}`,
	} {
		if _, e := companionfixture.ParseOffer([]byte(data)); e == nil {
			t.Fatal("malformed fixture accepted")
		}
	}
	// The child manifest never includes the launcher-only fake bearers.
	encoded, e := json.Marshal(companionfixture.Offer{URL: "test", Cert: "test", ServerID: "test"})
	if e != nil {
		t.Fatal(e)
	}
	var m map[string]any
	if json.Unmarshal(encoded, &m) != nil || len(m) != 3 || m["phone_a"] != nil || m["phone_b"] != nil {
		t.Fatal("GUI manifest contains phone tokens")
	}
}
