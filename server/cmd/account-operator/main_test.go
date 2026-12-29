package main

import (
	"bytes"
	"context"
	"database/sql"
	"fmt"
	"net/url"
	"strings"
	"time"

	"github.com/lib/pq"
	"github.com/wynxing/meow-focus/server/internal/account"
	"github.com/wynxing/meow-focus/server/internal/store"
	"os"
	"path/filepath"
	"runtime"
	"testing"
)

func TestPrivateOutput(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("Linux-only deployment")
	}
	dir := t.TempDir()
	if err := os.Chmod(dir, 0700); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(dir, "claim")
	f, err := privateFile(path)
	if err != nil {
		t.Fatal(err)
	}
	f.Close()
	info, err := os.Stat(path)
	if err != nil || info.Mode().Perm() != 0600 {
		t.Fatal("claim file not private")
	}
	if f, err = privateFile(path); err == nil {
		f.Close()
		t.Fatal("overwrote existing file")
	}
	link := filepath.Join(dir, "link")
	if err := os.Symlink(path, link); err != nil {
		t.Fatal(err)
	}
	if f, err = privateFile(link); err == nil {
		f.Close()
		t.Fatal("accepted symlink")
	}
	if err := os.Chmod(dir, 0755); err != nil {
		t.Fatal(err)
	}
	if f, err = privateFile(filepath.Join(dir, "other")); err == nil {
		f.Close()
		t.Fatal("accepted public directory")
	}
}
func TestOperatorArgumentGuards(t *testing.T) {
	t.Setenv("DATABASE_URL", "")
	for _, args := range [][]string{
		{}, {"-database", "fixture", "-server-id", "fixture-server-identity"},
		{"-database", "fixture", "-server-id", "fixture-server-identity", "-check", "-confirm-ownership"},
		{"-database", "fixture", "-server-id", "fixture-server-identity", "-user-id", "1", "-output", "/nonexistent/code"},
		{"-database", "fixture", "-server-id", "fixture-server-identity", "-user-id", "1", "-expected-nickname", "test", "-invite-nickname", "x", "-confirm-ownership", "-output", "/nonexistent/code"},
		{"-database", "fixture", "-server-id", "fixture-server-identity", "-user-id", "1", "-expected-nickname", "test", "-confirm-ownership", "-revoke", "-output", "/nonexistent/code"},
	} {
		var out bytes.Buffer
		if err := run(args, &out); err == nil || out.Len() != 0 {
			t.Fatal("invalid invocation or unexpected output")
		}
	}
}

// Exercise the actual CLI entry function with a new, isolated real database.
// The test DB URL is explicitly supplied by CI, never a production DSN.
func TestOperatorCommandPostgres(t *testing.T) {
	if runtime.GOOS != "linux" {
		t.Skip("Linux-only operator")
	}
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL not set")
	}
	u, err := url.Parse(dsn)
	if err != nil || (u.Scheme != "postgres" && u.Scheme != "postgresql") {
		t.Skip("requires test PostgreSQL URL")
	}
	ok := func(e error) {
		t.Helper()
		if e != nil {
			t.Fatal(e)
		}
	}
	admin, err := sql.Open("postgres", dsn)
	ok(err)
	defer admin.Close()
	db := fmt.Sprintf("meow_operator_test_%d", time.Now().UnixNano())
	_, err = admin.Exec("CREATE DATABASE " + pq.QuoteIdentifier(db))
	ok(err)
	defer func() { _, e := admin.Exec("DROP DATABASE " + pq.QuoteIdentifier(db)); ok(e) }()
	u.Path = "/" + db
	t.Setenv("DATABASE_URL", u.String())
	st, err := store.NewPostgresStore(context.Background(), u.String())
	ok(err)
	defer st.Close()
	user, err := st.LoginOrCreateUser("verified-fixture")
	ok(err)
	serverID := "command-fixture-instance"
	target := []string{"-database", db, "-server-id", serverID}
	var output bytes.Buffer
	if run(append(target, "-check"), &output) == nil {
		t.Fatal("legacy db accepted")
	}
	ok(st.ActivateAccountMode(serverID))
	ok(run(append(target, "-check"), &output))
	dir := t.TempDir()
	ok(os.Chmod(dir, 0700))
	path := filepath.Join(dir, "code")
	args := append(target, "-user-id", fmt.Sprint(user.ID), "-expected-nickname", "verified-fixture", "-confirm-ownership", "-output", path)
	ok(run(args, &output))
	data, err := os.ReadFile(path)
	ok(err)
	var code string
	for _, line := range strings.Split(string(data), "\n") {
		if strings.HasPrefix(line, "claim_code=") {
			code = strings.TrimPrefix(line, "claim_code=")
		}
	}
	if len(code) != 43 || strings.Contains(output.String(), code) || strings.Contains(output.String(), "claim_code=") {
		t.Fatal("secret not confined to private file")
	}
	if e := run(args, &output); e == nil {
		t.Fatal("reused output file")
	}
	// The attempted reuse must not have invalidated the first valid claim.
	enrollment, err := account.New(st, nil).Claim(code, "fixture_login", "fixture-uncommon-long-pass")
	ok(err)
	if enrollment.UserID != user.ID {
		t.Fatal("legacy identity changed")
	}
	path2 := filepath.Join(dir, "second-code")
	args[len(args)-1] = path2
	if e := run(args, &output); e == nil {
		t.Fatal("overwrote already-claimed account")
	}
	if _, err := os.Stat(path2); !os.IsNotExist(err) {
		t.Fatal("failed issuance left output file")
	}
}
