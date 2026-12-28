package store

import (
	"context"
	"database/sql"
)

// DB-persisted cutover guard for this and later binaries. The deployment
// operator must stop all older binaries before activating secure mode.
func (p *PostgresStore) ActivateAccountMode(serverID string) error {
	ctx := context.Background()
	return p.withTx(ctx, func(tx *sql.Tx) error {
		if _, e := tx.ExecContext(ctx, "INSERT INTO account_security_mode(singleton,server_id) VALUES(TRUE,$1) ON CONFLICT(singleton) DO NOTHING", serverID); e != nil {
			return e
		}
		var actual string
		if e := tx.QueryRowContext(ctx, "SELECT server_id FROM account_security_mode WHERE singleton=TRUE FOR UPDATE").Scan(&actual); e != nil {
			return e
		}
		if actual != serverID {
			return ErrAccountConflict
		}
		return nil
	})
}
func (p *PostgresStore) EnsureLegacyAccountMode() error {
	var enabled bool
	e := p.db.QueryRow("SELECT EXISTS(SELECT 1 FROM account_security_mode) OR EXISTS(SELECT 1 FROM account_credentials)").Scan(&enabled)
	if e != nil {
		return e
	}
	if enabled {
		return ErrAccountUnavailable
	}
	return nil
}
