# P1: mutual daily shared-goal foundation (server-only candidate)

This is the backend/store slice of #35, not a shipped or publicly routed
feature. The existing P0 and read-only growth memories are unchanged. No
production migration, new UI, new rewards, streaks, pressure, reminders, or
partner session history. Migration 010 creates a per-household settings row,
minimal command receipts, and an index for completed session queries. No old
record is changed or copied.

## Consent and transitions

Only a current active two-person household can view a proposal or submit a
command. Pending pairing, cooling, archive, outsider, and mismatched household
IDs cannot grant access. A goal starts in `none` (revision zero). Either member
can propose a light daily total of 10–180 focus minutes and an explicit IANA
timezone (e.g. Asia/Shanghai). The other member must explicitly confirm the
exact same revision. Before confirmation, the response has no progress field
and neither store reads partner focus sessions for the goal.

- `propose`: replaces any previous proposal or active consent, creates new
  revision; awaiting agreement is not an active goal. Changing a goal while
  active pauses sharing of the old one until both agree to the new proposal.
- `confirm`: only the current member who did not propose, on the exact
  revision. Consent starts at the trusted server clock evaluated inside the
  household lock. Stale or same-person confirmation cannot enable a goal.
- `pause`: either member on the current revision, including a pending
  proposal. No penalty; progress becomes unavailable immediately. A conflict
  requires refreshing the new revision, not blind retries. Resuming means a
  new proposal and confirmation by the other member; progress starts fresh.
  Entering unbind cooling or immediate archive pauses the goal in the same
  transaction. Canceling unbind does not restore consent automatically.
- Each successful/rejected valid command has a minimal immutable receipt
  bound to account, household, request ID and exact request digest. Concurrent
  requests with the same revision cannot both apply; duplicate/lost-response
  requests return the original receipt without applying again. Changed payload
  or old household fails. A receipt contains no progress or partner history;
  obtain current state via a new authenticated read, never replay an old snapshot.
  A read-only receipt lookup is scoped to the current household and authenticated
  actor; after a membership change even an old receipt is inaccessible.

Before public routing, implement explicit HTTP errors/receipt and client
journal/scope binding, opt-in UI, no fallback that silently enables sharing,
and tests of account switch/late results. Store methods receive a trusted
server time/clock from the future handler, never from request JSON.

## Daily progress and privacy

One calendar timezone belongs to the proposal both users approved, not
whichever phone queried it. The date is derived from actual IANA timezone
rules (DST included). The progress only sums settled positive-duration
sessions belonging to the current household and its two present members,
started on/after that exact consent time, completed on the shared calendar
date, and not in the future. It uses actual credited focus minutes, not
targets or mutable daily counters. Old sessions, aborted or running attempts,
other households and personal-only sessions cannot enter the goal. No
historical activity is retroactively shared on pause/resume/change. We return
only the day's combined minutes and the viewer's own minutes after consent.
Both people see the same total; there is no individual tag, timeline, or
leaderboard. Daily reward reset policy stays unchanged.

MemoryStore serializes under the existing lock. PostgreSQL uses the existing
couple row lock for state, receipts, reads and unbind; the progress query
never runs before consent. Receipt and goal mutation commit atomically. A
read already admitted before a pause can finish with the previously authorized
snapshot; the client must clear it on state/identity changes and revalidate
on resume, just as for growth memories. No persistent sharing cache in the
future app. Do not roll back to an older server binary after activating these
features without reviewing compatibility of its pairing paths.

Tests cover both stores, pending/outsider/archived access, concurrent same
request and competing proposal, rejected future revisions, exact payload,
self-confirm denial, past/nonmember/running/aborted sessions, consent-window
reset, aggregate contribution, DST, no reward mutation, cooling/cancel and
fresh household isolation. CI uses isolated Postgres only. Physical Android
acceptance and real small-circle trial are still pending.
