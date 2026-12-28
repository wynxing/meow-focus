// account-admin is a local administrative tool; it has no HTTP listener.
// It must be run only on an explicitly approved database, from a private terminal.
package main

import (
	"context"
	"flag"
	"fmt"
	"io"
	"os"

	"github.com/wynxing/meow-focus/server/internal/account"
	"github.com/wynxing/meow-focus/server/internal/store"
)

func run(args []string, out io.Writer) error {
	if len(args) == 0 {
		return fmt.Errorf("usage: account-admin -isolated-test -confirm-database (-user-id ID | -new-nickname NAME)")
	}
	fs := flag.NewFlagSet("account-admin", flag.ContinueOnError)
	fs.SetOutput(io.Discard)
	confirmed := fs.Bool("confirm-database", false, "operator confirmed the explicit target database")
	isolated := fs.Bool("isolated-test", false, "A1 tool may only operate on isolated test data")
	id := fs.Int64("user-id", 0, "existing independently verified user ID")
	nick := fs.String("new-nickname", "", "fresh invited user display name")
	if e := fs.Parse(args); e != nil {
		return fmt.Errorf("invalid arguments")
	}
	if !*isolated || !*confirmed || fs.NArg() != 0 || (*id > 0) == (*nick != "") || *id < 0 || os.Getenv("DATABASE_URL") == "" {
		return fmt.Errorf("isolated test target, explicit DATABASE_URL, confirmation and exactly one enrollment target required")
	}
	st, e := store.NewPostgresStore(context.Background(), os.Getenv("DATABASE_URL"))
	if e != nil {
		return fmt.Errorf("could not open confirmed database")
	}
	defer st.Close()
	svc := account.New(st, nil)
	var invitation account.Invite
	if *id > 0 {
		invitation, e = svc.IssueClaim(*id)
	} else {
		invitation, e = svc.InviteNew(*nick)
	}
	if e != nil {
		return fmt.Errorf("enrollment could not be issued")
	}
	// A single intentional output, never logged by the service. Hand over privately.
	fmt.Fprintf(out, "user_id=%d expires_at=%s\nclaim_code=%s\n", invitation.UserID, invitation.ExpiresAt.Format("2006-01-02T15:04:05Z"), invitation.Code)
	return nil
}
func main() {
	if e := run(os.Args[1:], os.Stdout); e != nil {
		fmt.Fprintln(os.Stderr, e)
		os.Exit(1)
	}
}
