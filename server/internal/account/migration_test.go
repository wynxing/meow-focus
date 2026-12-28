package account

import (
	"context"
	"database/sql"
	"fmt"
	"net/url"
	"os"
	"testing"
	"time"

	"github.com/wynxing/meow-focus/server/internal/store"
	"github.com/wynxing/meow-focus/server/migrations"
)

// Use a randomly named, isolated schema on the explicitly supplied test DB.
// Seed a pre-account schema with real legacy rows, then let the normal boot
// migration upgrade it. Never point TEST_DATABASE_URL at a live service.
func TestAccountMigrationPreservesOldSchema(t *testing.T) {
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL not set")
	}
	u, e := url.Parse(dsn)
	failIf(t, e)
	if u.Scheme != "postgres" && u.Scheme != "postgresql" {
		t.Skip("isolated migration test requires a PostgreSQL URL")
	}
	schema := fmt.Sprintf("account_fixture_%d", time.Now().UnixNano())
	db, e := sql.Open("postgres", dsn)
	failIf(t, e)
	defer db.Close()
	_, e = db.Exec("CREATE SCHEMA " + schema)
	failIf(t, e)
	defer func() {
		if _, err := db.Exec("DROP SCHEMA " + schema + " CASCADE"); err != nil {
			t.Errorf("cleanup isolated schema: %v", err)
		}
	}()
	q := u.Query()
	q.Set("search_path", schema)
	u.RawQuery = q.Encode()
	legacy, e := sql.Open("postgres", u.String())
	failIf(t, e)
	defer legacy.Close()
	_, e = legacy.Exec("CREATE TABLE schema_migrations (filename TEXT PRIMARY KEY, applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW())")
	failIf(t, e)
	for _, name := range []string{"001_init.sql", "002_seed_shop.sql", "003_sync_runtime_columns.sql", "004_focus_running_unique.sql", "005_focus_weekly_index.sql"} {
		data, e := migrations.Files.ReadFile(name)
		failIf(t, e)
		_, e = legacy.Exec(string(data))
		failIf(t, e)
		_, e = legacy.Exec("INSERT INTO schema_migrations(filename) VALUES($1)", name)
		failIf(t, e)
	}
	var a, b, c, cat, f int64
	failIf(t, legacy.QueryRow("INSERT INTO users(nickname,coins) VALUES('fixtureA',137) RETURNING id").Scan(&a))
	failIf(t, legacy.QueryRow("INSERT INTO users(nickname,coins) VALUES('fixtureB',48) RETURNING id").Scan(&b))
	failIf(t, legacy.QueryRow("INSERT INTO couples(user_a_id,user_b_id,invite_code,status) VALUES($1,$2,'fixture-code','active') RETURNING id", a, b).Scan(&c))
	failIf(t, legacy.QueryRow("INSERT INTO cats(couple_id,name,breed,stage,level,exp,satiety,mood) VALUES($1,'fixture','calico',2,4,80,66,75) RETURNING id", c).Scan(&cat))
	failIf(t, legacy.QueryRow("INSERT INTO focus_sessions(user_id,couple_id,target_minutes,actual_minutes,coins_earned,status,ended_at) VALUES($1,$2,25,25,25,'completed',NOW()) RETURNING id", a, c).Scan(&f))
	_, e = legacy.Exec("INSERT INTO couple_inventory(couple_id,item_id,quantity,purchased_by) VALUES($1,'staple_basic',2,$2)", c, b)
	failIf(t, e)

	st, e := store.NewPostgresStore(context.Background(), u.String())
	failIf(t, e)
	defer st.Close()
	failIf(t, st.Migrate(context.Background()))
	failIf(t, st.EnsureLegacyAccountMode())
	failIf(t, st.ActivateAccountMode("test-instance-identity"))
	failIf(t, st.ActivateAccountMode("test-instance-identity"))
	denied(t, st.ActivateAccountMode("other-instance-identity"))
	denied(t, st.EnsureLegacyAccountMode())
	now := time.Now().UTC()
	svc := New(st, func() time.Time { return now })
	invite, e := svc.IssueClaim(a)
	failIf(t, e)
	en, e := svc.Claim(invite.Code, "fixture_login", testPassword)
	failIf(t, e)
	if en.UserID != a {
		t.Fatal("old identity replaced")
	}
	var count int
	failIf(t, legacy.QueryRow("SELECT count(*) FROM users").Scan(&count))
	if count != 2 {
		t.Fatal("user rows changed")
	}
	var coins int
	failIf(t, legacy.QueryRow("SELECT coins FROM users WHERE id=$1", a).Scan(&coins))
	if coins != 137 {
		t.Fatal("coin count changed")
	}
	var owned int64
	failIf(t, legacy.QueryRow("SELECT user_b_id FROM couples WHERE id=$1 AND user_a_id=$2", c, a).Scan(&owned))
	if owned != b {
		t.Fatal("pair lost")
	}
	var exp, sat int
	failIf(t, legacy.QueryRow("SELECT exp,satiety FROM cats WHERE id=$1 AND couple_id=$2", cat, c).Scan(&exp, &sat))
	if exp != 80 || sat != 66 {
		t.Fatal("cat state changed")
	}
	var minutes int
	failIf(t, legacy.QueryRow("SELECT actual_minutes FROM focus_sessions WHERE id=$1 AND user_id=$2", f, a).Scan(&minutes))
	if minutes != 25 {
		t.Fatal("focus history lost")
	}
	var qty int
	failIf(t, legacy.QueryRow("SELECT quantity FROM couple_inventory WHERE couple_id=$1 AND item_id='staple_basic'", c).Scan(&qty))
	if qty != 2 {
		t.Fatal("inventory lost")
	}
}
