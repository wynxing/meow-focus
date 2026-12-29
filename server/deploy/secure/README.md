# Isolated secure deployment templates (Linux with Docker Compose and systemd)

These are opt-in templates, not an automated install or live cutover. Do not
apply them to an existing server without a reviewed maintenance window, backup,
restore, and endpoint validation. See [operator and cutover gates](../../../docs/PRODUCTION_ACCOUNT_OPERATOR.md).

## Stage the new target, never share the legacy volume

* Choose a free loopback PostgreSQL port, a free loopback HTTPS staging port
  (e.g. 18443), and a separate Compose project and new volume. The named volume
  in this template must not already exist on initial deployment. Verify that the
  pinned image and PostgreSQL major version match the existing DB. The new
  database is `meow_focus_secure`; its role is `meow`.
* Create a private random hexadecimal PostgreSQL password file on the host with
  permissions 0600; do not print it. Root operates the Compose project; use a
  pinned image digest via the protected Compose environment file, e.g.
  `POSTGRES_IMAGE=postgres@sha256:<verified-image-digest>`,
  `MEOW_DB_PASSWORD_FILE=/etc/meow-focus-secure/db-password`,
  `MEOW_PG_PORT=15434`. Keep this config outside Git. The old project and
  database remain untouched by this template.
* After approval and stopping old writes, take a custom-format logical dump with
  `pg_dump --format=custom --no-owner --no-acl`. Keep it root-only (0700
  directory, 0600 files); verify the checksum and inspect the archive list.
  Restore to the new **empty** database using
  `pg_restore --no-owner --no-acl --exit-on-error` with the new role. Do not
  enable `--clean`, `--create`, or restore into the original database.
  Before activating the new API, compare counts and SHA-256 of ordered JSON
  rows of each existing table in the old and copied DB. Perform these comparisons
  on-host only; never return raw rows, the dump, or credentials into chat or CI.
  Verify serial sequence positions and original migration set as well.
* Use only the verified official API executable for the chosen release at
  `/opt/meow-focus-secure/bin/meow-focus-api` (root-owned, not service-writable).
  Keep the operator executable separate. Systemd runs the API as a dynamic
  unprivileged user and gives it only the credential files it needs.
* Create a root-owned 0600 `/etc/meow-focus-secure/api.env` containing
  `STORE_DRIVER=postgres`, `ACCOUNT_AUTH_MODE=secure`, a stable independently
  generated `ACCOUNT_SERVER_ID` (16–128 permitted characters), an explicit
  `DATABASE_URL` referencing the new loopback DB and secret, and
  `SERVER_ADDR=127.0.0.1:18443` during staging. Do not quote or log the real DSN.
  Set the TLS source files `/etc/meow-focus-secure/tls/{fullchain.pem,privkey.pem}`
  to root-controlled files or symlinks to the trusted, managed cert location.
  The source cert must include the actual public IP SAN, be valid and chain to
  a trusted CA. Keep private keys root-readable only. The systemd
  `LoadCredential` directive copies them into a runtime directory only the
  service can read. Keep the unit name `meow-focus-secure.service` because
  the credential paths explicitly reference that unit (transient systemd
  property assignments do not expand the `%d` specifier on the tested OS). Install a real maintained password blocklist at
  `/etc/meow-focus-secure/password-blocklist.txt`; never use synthetic test lists.
* First run on the loopback staging port with trusted TLS and test /healthz,
  exact server ID, rejection of unauthenticated requests and plaintext, and
  execute the private operator's read-only check. On real accounts do not issue
  claims before ownership and secure delivery are independently verified.
  Do not use the old nickname login, test-only account-admin, or a legacy API on
  the activated copy.
* Once approved and staged health verified, switch only the new API's bind to
  the approved public HTTPS port and verify externally with strict TLS. Confirm
  that the legacy HTTP listener is no longer reachable and that unrelated
  services remain unchanged. If unable to validate external access, stop before
  opening new paths or allowing real writes. Use the exact HTTPS API base ending
  in `/api/v1` in the mobile or desktop app.

## Certificate renewal

Install and enable the certificate check timer only after the final secure
service is working. Set the private `/etc/meow-focus-secure/tls-check.env` to
`MEOW_TLS_VERIFY_IP=<actual IP>`, `MEOW_TLS_CHECK_PORT=<actual local port>`,
and `MEOW_TLS_EXPECTED_SERVER_ID=<exact server ID>`. The check validates the
renewed source's CA/IP, expiry and matching key before restarting **only**
`meow-focus-secure.service` if the certificate changes. A deliberately stopped
service stays stopped. It verifies the newly served certificate and strict
HTTPS /healthz. Failed checks need investigation; don't ignore the logs.
A periodic test with a synthetic trust chain and a real renewal rehearsal are
required before relying on it in production.

If the approved cutover fails before any meaningful new writes, preserve the
new volume and logs privately while restoring service with only the original,
untouched legacy database/configuration. Once a user has created secure-side
writes, compare and reconcile with an approved plan rather than rolling back
to an older DB and losing progress. The old API must never access the activated
database.
