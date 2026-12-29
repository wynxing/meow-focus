package store

import (
	"context"
	"database/sql"
	"fmt"
	"net/url"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/lib/pq"
)

func TestProductionOperatorPostgres(t *testing.T) {
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL not set; PostgreSQL operator test requires an isolated test database")
	}
	u, err := url.Parse(dsn)
	if err != nil || (u.Scheme != "postgres" && u.Scheme != "postgresql") {
		t.Skip("isolated operator test requires PostgreSQL URL")
	}
	ctx := context.Background()
	ok := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	admin, err := sql.Open("postgres", dsn)
	ok(err)
	defer admin.Close()
	var database string
	ok(admin.QueryRow("SELECT current_database()").Scan(&database))
	schema := fmt.Sprintf("operator_fixture_%d", time.Now().UnixNano())
	_, err = admin.Exec("CREATE SCHEMA " + pq.QuoteIdentifier(schema))
	ok(err)
	defer admin.Exec("DROP SCHEMA " + pq.QuoteIdentifier(schema) + " CASCADE")
	q := u.Query()
	q.Set("search_path", schema)
	u.RawQuery = q.Encode()
	legacy, err := sql.Open("postgres", u.String())
	ok(err)
	defer legacy.Close()
	// A fresh/legacy target must not get a migration table just by probing.
	serverID := "fixture-server-identity"
	_, err = openAccountOperator(ctx, u.String(), database, serverID, schema, 0, "")
	if err == nil {
		t.Fatal("unmigrated target accepted")
	}
	var tables int
	ok(admin.QueryRow("SELECT count(*) FROM pg_tables WHERE schemaname=$1", schema).Scan(&tables))
	if tables != 0 {
		t.Fatal("preflight created tables")
	}
	st, err := NewPostgresStore(ctx, u.String())
	ok(err)
	defer st.Close()
	open := func(db, sid string, id int64, nickname string) (*AccountOperator, error) {
		return openAccountOperator(ctx, u.String(), db, sid, schema, id, nickname)
	}
	deny := func(op *AccountOperator, err error) {
		t.Helper()
		if err == nil {
			op.Close()
			t.Fatal("incorrect target accepted")
		}
	}
	deny(open(database, serverID, 0, ""))
	ok(st.ActivateAccountMode(serverID))
	deny(open(database+"-wrong", serverID, 0, ""))
	deny(open(database, "wrong-server-identity", 0, ""))
	// A partial or future schema is rejected instead of modified.
	_, err = legacy.Exec("DELETE FROM schema_migrations WHERE filename='011_quiet_notes.sql'")
	ok(err)
	deny(open(database, serverID, 0, ""))
	ok(legacy.QueryRow("SELECT count(*) FROM schema_migrations").Scan(&tables))
	if tables != 10 {
		t.Fatal("operator performed implicit migrations")
	}
	_, err = legacy.Exec("INSERT INTO schema_migrations(filename) VALUES('011_quiet_notes.sql'),('012_unexpected.sql')")
	ok(err)
	deny(open(database, serverID, 0, ""))
	_, err = legacy.Exec("DELETE FROM schema_migrations WHERE filename='012_unexpected.sql'")
	ok(err)

	var uid int64
	ok(legacy.QueryRow("INSERT INTO users(nickname,coins) VALUES('verified-fixture',137) RETURNING id").Scan(&uid))
	now := time.Now().UTC()
	digest := func(c string) string { return strings.Repeat(c, 64) }
	bad, err := open(database, serverID, uid, "wrong-nickname")
	ok(err)
	if bad.IssueAccountClaim(uid, digest("a"), now.Add(time.Hour), now) == nil {
		t.Fatal("wrong nickname accepted")
	}
	bad.Close()
	op, err := open(database, serverID, uid, "verified-fixture")
	ok(err)
	defer op.Close()
	if op.IssueAccountClaim(uid+1, digest("a"), now.Add(time.Hour), now) == nil {
		t.Fatal("wrong user accepted")
	}
	if op.IssueAccountClaim(uid, digest("a"), now.Add(-time.Minute), now) == nil {
		t.Fatal("expired issuance accepted")
	}
	if _, err := op.CreatePendingAccount("unexpected", digest("a"), now.Add(time.Hour), now); err == nil {
		t.Fatal("existing-user operator created new account")
	}
	ok(op.IssueAccountClaim(uid, digest("a"), now.Add(time.Hour), now))
	// Recheck target inside write transaction, not only on constructor.
	_, err = legacy.Exec("UPDATE account_security_mode SET server_id='changed-server-identity'")
	ok(err)
	if op.IssueAccountClaim(uid, digest("b"), now.Add(time.Hour), now) == nil {
		t.Fatal("changed server accepted")
	}
	_, err = legacy.Exec("UPDATE account_security_mode SET server_id=$1", serverID)
	ok(err)
	ok(op.RevokeClaim(uid, now))
	if _, err := st.ClaimAccount(digest("a"), "fixture_login", "hash", digest("f"), now); err == nil {
		t.Fatal("revoked claim accepted")
	}
	ok(op.IssueAccountClaim(uid, digest("b"), now.Add(time.Minute), now))
	if _, err := st.ClaimAccount(digest("b"), "fixture_login", "hash", digest("f"), now.Add(2*time.Minute)); err == nil {
		t.Fatal("expired claim accepted")
	}
	// Reissue concurrently; DB user lock and partial unique index protect the pending row.
	op2, err := open(database, serverID, uid, "verified-fixture")
	ok(err)
	defer op2.Close()
	var wg sync.WaitGroup
	errs := make(chan error, 2)
	for index, o := range []*AccountOperator{op, op2} {
		wg.Add(1)
		go func(i int, o *AccountOperator) {
			defer wg.Done()
			errs <- o.IssueAccountClaim(uid, digest([]string{"c", "d"}[i]), now.Add(time.Hour), now)
		}(index, o)
	}
	wg.Wait()
	close(errs)
	for e := range errs {
		ok(e)
	}
	var pending, coins int
	ok(legacy.QueryRow("SELECT count(*) FROM account_claims WHERE user_id=$1 AND consumed_at IS NULL AND revoked_at IS NULL", uid).Scan(&pending))
	if pending != 1 {
		t.Fatal("multiple live claims")
	}
	var current string
	ok(legacy.QueryRow("SELECT digest FROM account_claims WHERE user_id=$1 AND consumed_at IS NULL AND revoked_at IS NULL", uid).Scan(&current))
	got, err := st.ClaimAccount(current, "fixture_login", "hash", digest("f"), now)
	ok(err)
	if got != uid {
		t.Fatal("claim replaced old user ID")
	}
	if _, err := st.ClaimAccount(current, "fixture_login_other", "hash", digest("e"), now); err == nil {
		t.Fatal("claim reusable")
	}
	if op.IssueAccountClaim(uid, digest("e"), now.Add(time.Hour), now) == nil {
		t.Fatal("already claimed user accepted")
	}
	ok(legacy.QueryRow("SELECT coins FROM users WHERE id=$1", uid).Scan(&coins))
	if coins != 137 {
		t.Fatal("existing business data changed")
	}
	fresh, err := open(database, serverID, 0, "")
	ok(err)
	defer fresh.Close()
	newID, err := fresh.CreatePendingAccount("new-fixture", digest("e"), now.Add(time.Hour), now)
	ok(err)
	if newID == uid || newID == 0 {
		t.Fatal("invite reused old identity")
	}
	if fresh.IssueAccountClaim(uid, digest("a"), now.Add(time.Hour), now) == nil {
		t.Fatal("new-invite operator issued existing user claim")
	}
}
