# P1 shared goal over authenticated HTTPS (API candidate)

This candidate extends the server-only #46 foundation. It is not a production
deployment and does not yet connect an application UI. Migration 010 must be
present. The existing nickname/JWT router does not register any goal endpoint
or advertise a capability. Only the secure account router, with trusted TLS
and a current Bearer access token, advertises `shared_goal: "v1"` in /healthz.
No query token, spoofed user ID, forwarded HTTPS header, or legacy fallback.
No new notification or reward event is sent by a command.

## Contract

Base: `/api/v1/couples/shared-goal`. Every response uses `Cache-Control:
no-store`. No query parameters on these routes.

- GET base: fresh view of the caller's active two-member household. Fields:
  `couple_id`, `revision`, `state` (none/proposed/active/paused);
  `target_minutes`, `timezone` when configured; `proposed_by_self` only on
  a proposal. No extra personal user ID. Only active state has `active_from`
  and `progress` with date, total_minutes, self_minutes, reached.
- POST base + `/command`: JSON object, max 4,096 bytes, exact keys.
  Required: `request_id`, `couple_id`, `expected_revision` (including
  explicit 0 on first proposal), `action` (propose, confirm, pause).
  Propose also requires target_minutes (10–180), timezone (IANA); for confirm
  and pause these two keys must be absent. Null, duplicate, unknown,
  case-variant keys, trailing values, non-JSON and malformed values are denied.
  No client-injected user ID or clock: store evaluates trusted server clock
  under household lock. A command returns status 200 with the immutable
  `{request_id,outcome,revision}` receipt (outcome applied, conflict,
  not_allowed), not the current view. An old acknowledgement cannot reactivate
  consent or recreate history.
- GET base + `/receipts/{coupleID}/{requestID}`: only the exact current
  household and authenticated actor; same minimal receipt, 404 if none.
  No state mutation. IDs must be canonical positive decimal for couple ID.

Stable errors: 401 unauthorized, 403 household_changed, 422
household_unavailable, 404 receipt_not_found, 400 invalid_goal_request or
unexpected_query, 413 goal_body_too_large, 415 json_required, 426 https_required,
503 goal_temporarily_unavailable. Legacy routes are absent (ordinary plain
404). Internal storage error strings are never sent to the app.

The route reconfirms the token after the body arrives and before returning a
shared view/receipt, and checks the current household ID before releasing the
response. A read knowingly admitted before a concurrent pause can still race
with it; a write admitted immediately before revocation can finish and later
be reconciled by its owner. This is not a claim of transaction-boundary
serialization with security session revocation. Future UI must discard old
responses when account or household changes, blank data on failed refresh or
background, revalidate on resume, and only re-send the exact original
persisted request after receipt lookup. No new writes on old backends.

## Verification

Real TLS fixture tests exercise current synthetic accounts, both sides of
consent, receipt/duplicate handling, disclosure minimum, personal history
isolation, revoking a token while reading the body and while a snapshot is
about to return, invalid input, cooling/cancel/archived/new home, old JWT and
plaintext rejection. Same core HTTP lifecycle also runs against actual local
CI PostgreSQL via TEST_DATABASE_URL. Production data, signing secrets, and
physical phones are not involved. P0 device acceptance remains open.
