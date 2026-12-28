//go:build companion_fixture

// Test-only loopback HTTPS fixture for the separately built Windows client.
// All identities are fictional, state is in MemoryStore, and closing stdin
// stops the server. Not part of the production binary or release.
package main

import (
	"context"
	"crypto/tls"
	"encoding/json"
	"io"
	"log/slog"
	"net"
	"net/http"
	"os"
	"time"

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
	leaf, cert, err := ephemeralFixtureTLS(time.Now().UTC())
	if err != nil {
		return err
	}
	listener, err := net.Listen("tcp4", "127.0.0.1:0")
	if err != nil {
		return err
	}
	server := &http.Server{Handler: apphttp.NewSecureRouter(logger, st, realtime.NewHub(logger), svc, fixtureServer, nil),
		TLSConfig:         &tls.Config{MinVersion: tls.VersionTLS12, Certificates: []tls.Certificate{leaf}},
		ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second, WriteTimeout: 10 * time.Second, IdleTimeout: 30 * time.Second,
	}
	defer listener.Close()
	defer server.Close()
	failures := make(chan error, 1)
	go func() { failures <- server.Serve(tls.NewListener(listener, server.TLSConfig)) }()
	url := "https://" + listener.Addr().String()
	// Pipe output only; synthetic short-lived tokens never written to a file.
	if err = json.NewEncoder(os.Stdout).Encode(map[string]string{"url": url, "cert": string(cert), "phone_a": tokenA, "phone_b": tokenB, "server_id": fixtureServer}); err != nil {
		return err
	}
	eof := make(chan error, 1)
	go func() { _, err := io.Copy(io.Discard, os.Stdin); eof <- err }()
	select {
	case err := <-eof:
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		defer cancel()
		_ = server.Shutdown(ctx)
		return err
	case err := <-failures:
		return err
	}
}
