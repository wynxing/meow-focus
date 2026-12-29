# Production secure-account migration operator (candidate)

This is a separate Linux operator executable for v1.1.0's already-migrated,
already-activated secure PostgreSQL database. It is not the isolated-test-only
`account-admin` and never exposes a network endpoint, enables account mode,
runs migrations, reads account passwords or resets established credentials.
The v1.1.0 mobile and API binaries can remain unchanged.

## Before any live cutover

* Keep the old API running through preparation. Verify a maintained real password
  blocklist, a publicly trusted certificate and IP/DNS SAN plus certificate renewal.
  Store DB credentials and certificate private keys only on the authorized host.
* Approve a maintenance window. Stop every old API writer before a final consistent
  PostgreSQL dump, save the original compose/image/volume, and verify dump integrity.
* Restore into a separately named durable database/volume (never overwrite the
  old one). Compare record counts **and** in-host fingerprints of original user,
  pairing, cat, inventory and focus records before allowing writes. Keep the original
  old database disconnected from the new service. Backups and hashes stay private.
* Start the exact official server binary with `STORE_DRIVER=postgres`,
  explicit `DATABASE_URL`, `ACCOUNT_AUTH_MODE=secure`, stable unique
  `ACCOUNT_SERVER_ID`, `ACCOUNT_TLS_CERT_FILE`, `ACCOUNT_TLS_KEY_FILE`,
  `ACCOUNT_PASSWORD_BLOCKLIST_FILE` and `SERVER_ADDR`. Stage on a loopback-only
  port first; confirm database migration and HTTPS health with trusted TLS.
  The old v1.0.x API must not access the activated database, even during rollback.
* Verify certificate renewal and a targeted API restart on certificate change
  (do not restart unrelated services). Check public HTTPS from outside the host
  and refuse plaintext access. Close legacy HTTP access only after HTTPS passes.
* Until legitimate secure-side writes begin, rollback can return to the original
  untouched DB and old API if authorized. After any real write on the new side,
  reconcile data before rollback; never discard secure-side progress.

## Operator-only use

Build from the reviewed candidate with Go 1.22+, e.g. within `server/`:

    CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -o account-operator ./cmd/account-operator

Set the explicit `DATABASE_URL` in the local administrator's protected environment,
not in a command-line argument, shell history, CI log, or chat. Use the exact
database name and server ID obtained independently from the approved deployment
configuration (not only from the database being checked).

    ./account-operator -database DBNAME -server-id SERVERID -check

Preflight is read-only; it checks the exact database, already-active server ID,
fixed public schema and exact embedded set of applied migrations. Every write
rechecks the target within its transaction. If the database is older, legacy,
partially migrated, future, or unrelated, stop rather than forcing it.

Independently verify who owns the original legacy account using trusted
out-of-band evidence. The legacy nickname alone was never proof of ownership.
Use both the correct existing ID and exact stored nickname; no fuzzy lookup or
bulk enrollment. Use a private terminal (no recording/logging) and a verified
private output directory owned by the local operator.

    umask 077
    mkdir -m 700 "$HOME/meow-account-claims"
    ./account-operator -database DBNAME -server-id SERVERID \
      -user-id VERIFIED_ID -expected-nickname 'VERIFIED_NICKNAME' \
      -confirm-ownership -output "$HOME/meow-account-claims/claim-VERIFIED_ID.txt"

For a genuinely new user, replace the ID/nickname arguments with
`-invite-nickname 'NEW_NICKNAME'` (new ID, no legacy data inherited). For an
unconsumed claim that needs revocation, specify the independently verified
ID/nickname plus `-confirm-ownership -revoke`, without an output file.

The CLI emits only event type, user ID, time and expiry; the one-time 24-hour code
is written to a new mode-0600 file under a mode-0700 directory. Never send it in
public logs, repository, shared files, or screenshots; hand it privately to its
verified recipient. That user sets their own password in the official client and
stores their recovery code privately. Reissuing revokes older unconsumed codes;
already-claimed accounts cannot be overwritten by this tool. A failed output or
interrupted claim requires privately verifying the resulting account state and
revoking/reissuing if needed. Preserve only non-secret operator audit metadata.
