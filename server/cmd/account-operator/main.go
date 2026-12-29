// account-operator is for an already-activated production database. No HTTP
// endpoint, automatic schema migration, raw credential logging or password reset.
package main

import (
	"context"
	"flag"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"runtime"
	"time"

	"github.com/wynxing/meow-focus/server/internal/account"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func privateFile(path string) (*os.File, error) {
	// Linux deployment only: Go's Unix permission bits do not represent Windows ACLs.
	if runtime.GOOS != "linux" || !filepath.IsAbs(path) {
		return nil, fmt.Errorf("an absolute output path in a private Linux directory is required")
	}
	dir, e := os.Lstat(filepath.Dir(path))
	if e != nil || !dir.IsDir() || dir.Mode().Perm()&0077 != 0 {
		return nil, fmt.Errorf("output directory must be private (0700)")
	}
	f, e := os.OpenFile(path, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0600)
	if e != nil {
		return nil, fmt.Errorf("could not create exclusive private output file")
	}
	return f, nil
}

func run(args []string, out io.Writer) error {
	fs := flag.NewFlagSet("account-operator", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	db := fs.String("database", "", "exact database name")
	server := fs.String("server-id", "", "exact expected active server ID")
	check := fs.Bool("check", false, "read-only target/schema verification")
	id := fs.Int64("user-id", 0, "independently verified existing user ID")
	expected := fs.String("expected-nickname", "", "exact existing nickname checked in the claim transaction")
	nick := fs.String("invite-nickname", "", "new invited user display name")
	revoke := fs.Bool("revoke", false, "revoke pending claims for the verified existing user")
	confirm := fs.Bool("confirm-ownership", false, "operator independently verified ownership or new invitation recipient")
	output := fs.String("output", "", "new 0600 claim file within 0700 directory")
	if fs.Parse(args) != nil || fs.NArg() != 0 || *db == "" || *server == "" || *id < 0 {
		return fmt.Errorf("explicit database and server-id are required; use -check, -user-id with -expected-nickname, or -invite-nickname")
	}
	if *check {
		if *id != 0 || *expected != "" || *nick != "" || *revoke || *confirm || *output != "" {
			return fmt.Errorf("check is read-only and accepts only -database and -server-id")
		}
	} else if !*confirm || (*id > 0) == (*nick != "") ||
		(*id > 0) != (*expected != "") || (*revoke && (*id == 0 || *output != "")) ||
		(!*revoke && *output == "") {
		return fmt.Errorf("one verified enrollment target, confirmation and a new private output file are required (revoke needs no file)")
	}
	op, e := store.OpenAccountOperator(context.Background(), os.Getenv("DATABASE_URL"), *db, *server, *id, *expected)
	if e != nil {
		return fmt.Errorf("target check failed; no writes attempted")
	}
	defer op.Close()
	if *check {
		fmt.Fprintln(out, "secure database, server identity, and migration set verified")
		return nil
	}
	now := time.Now().UTC()
	if *revoke {
		if e := op.RevokeClaim(*id, now); e != nil {
			return fmt.Errorf("revocation failed; verify target and unclaimed user")
		}
		fmt.Fprintf(out, "action=revoke user_id=%d at=%s\n", *id, now.Format(time.RFC3339))
		return nil
	}
	f, e := privateFile(*output)
	if e != nil {
		return e
	}
	success := false
	defer func() {
		f.Close()
		if !success {
			os.Remove(*output)
		}
	}()
	var invite account.Invite
	action := "claim"
	if *id > 0 {
		invite, e = account.IssueClaim(op, *id, now)
	} else {
		action = "invite"
		invite, e = account.InviteNew(op, *nick, now)
	}
	if e != nil {
		return fmt.Errorf("enrollment failed; verify target and unclaimed user")
	}
	if _, e = fmt.Fprintf(f, "user_id=%d\nexpires_at=%s\nclaim_code=%s\n", invite.UserID, invite.ExpiresAt.Format(time.RFC3339), invite.Code); e != nil || f.Sync() != nil || f.Close() != nil {
		// Never reveal a code through stdout even on failure; an unclaimed user
		// can receive a replacement after ownership is reverified.
		return fmt.Errorf("enrollment may have committed; output failed; verify user and revoke or reissue privately")
	}
	success = true
	fmt.Fprintf(out, "action=%s user_id=%d at=%s expires_at=%s (code in private file)\n", action, invite.UserID, now.Format(time.RFC3339), invite.ExpiresAt.Format(time.RFC3339))
	return nil
}
func main() {
	if e := run(os.Args[1:], os.Stdout); e != nil {
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
}
