//go:build companion_fixture

// Test-only loopback HTTPS fixture for the separately built Windows client.
// All identities are fictional, state is in MemoryStore, and closing stdin
// stops the server. Not part of the production binary or release.
package main

import (
	"encoding/json"
	"encoding/pem"
	"io"
	"log/slog"
	"net/http/httptest"
	"os"

	"github.com/wynxing/meow-focus/server/internal/account"
	apphttp "github.com/wynxing/meow-focus/server/internal/http"
	"github.com/wynxing/meow-focus/server/internal/realtime"
	"github.com/wynxing/meow-focus/server/internal/store"
)

const fixturePassword = "fixture-only companion test password 1!"
const fixtureServer = "meowfocus-isolated-fixture"

func main() {
	if err := run(); err != nil {
		// No raw credentials or fixture protocol in the terminal.
		os.Stderr.WriteString("companion fixture failed\n")
		os.Exit(1)
	}
}
func run() error {
	st := store.NewMemoryStore()
	svc := account.New(st, nil)
	enroll := func(login string) (int64, string, error) {
		u, err := st.LoginOrCreateUser(login)
		if err != nil {
			return 0, "", err
		}
		claim, err := svc.IssueClaim(u.ID)
		if err != nil {
			return 0, "", err
		}
		if _, err = svc.Claim(claim.Code, login, fixturePassword); err != nil {
			return 0, "", err
		}
		session, err := svc.Login(login, fixturePassword)
		return u.ID, session.AccessToken, err
	}
	a, tokenA, err := enroll("companion-fixture-a")
	if err != nil {
		return err
	}
	b, tokenB, err := enroll("companion-fixture-b")
	if err != nil {
		return err
	}
	cp, _, err := st.AdoptAndCreateCouple(a, "fixture cat", "ragdoll")
	if err != nil {
		return err
	}
	if _, _, err = st.PairByInviteCode(b, cp.InviteCode); err != nil {
		return err
	}
	logger := slog.New(slog.NewTextHandler(io.Discard, nil))
	srv := httptest.NewTLSServer(apphttp.NewSecureRouter(logger, st, realtime.NewHub(logger), svc, fixtureServer, nil))
	defer srv.Close()
	cert := pem.EncodeToMemory(&pem.Block{Type: "CERTIFICATE", Bytes: srv.Certificate().Raw})
	// Pipe output only; synthetic short-lived tokens never written to a file.
	if err = json.NewEncoder(os.Stdout).Encode(map[string]string{"url": srv.URL, "cert": string(cert), "phone_a": tokenA, "phone_b": tokenB, "server_id": fixtureServer}); err != nil {
		return err
	}
	_, err = io.Copy(io.Discard, os.Stdin)
	return err
}
