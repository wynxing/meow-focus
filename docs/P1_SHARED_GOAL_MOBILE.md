# P1 shared-goal mobile candidate

Open **我们 → 一起的小目标**. Only the verified current active two-person home
under a secure HTTPS account can fetch or propose a goal. The goal view is
read-only until an explicit button action; a demo, nickname/JWT connection,
pending/cooling/changed household, or server without the v1 goal API shows an
unavailable state, never a fabricated progress bar or legacy write.

- Proposal: choose 10–180 joint minutes, and an explicit shared IANA timezone
  (configured device zone when available, Asia/Shanghai, UTC, or current
  proposal zone). Both partners must confirm the exact server revision; the
  proposer sees waiting, the other gets a consent dialog with target, time
  basis, limited data sharing and right to pause. Changes stop the old
  consent; resuming is a new proposal. No extra coins, cat penalty, ranking
  or reminders.
- The active view displays only current consent-window total and own minutes,
  goal completion and actual server calendar date. No fake history or
  locally recomputed partner contributions. Paused or pending shows no
  progress. Receipt acknowledgement never masquerades as a current snapshot:
  refresh after each explicit command.
- Dashboard verifies actual couple ID independently of cat ID with both
  members and account. Scope binds URL, secure server instance, account,
  current household, cat, partner, session ID, connection/household
  generations. Clearing/altering relationship (even cooling then canceling
  with the same household) invalidates older in-flight screen results.
  Foreground sheet refreshes every 30 seconds and on state change/resume;
  background, loading, error, identity change, and unresolved goal action
  hide progress rather than retaining a stale snapshot. While a consent or
  pause intent remains unconfirmed, do not fetch any new contribution snapshot.
- A distinct local write-ahead journal is scoped to the secure URL, server
  instance, UID, household, cat and partner. Stores only validated exact
  request ID/payload/revision, not credentials or progress. Persistence must
  succeed prior to sending. Rapid taps do not create two intentions. Explicit
  **确认或重试上一笔** reads the original receipt first; only the exact JSON
  receipt_not_found allows replaying that same intention. Plain 404/other
  failures do not replay or substitute legacy writes. Reconnect/restart/
  account switching do not trigger new writes. Never automatically enable a
  goal from local state; an offline pause is not considered confirmed until
  an authoritative receipt. Old household journals can't authorize a new
  household. SharedPreferences is best effort, not an fsync guarantee.
- Ordinary app navigation remains unchanged; actual modal Back returns to
  We, not the Android launcher.

Tests exercise strict view/receipt parsing, secure HTTP path/transport,
household identity/epoch and late responses, old service, durable loss/
explicit retry, other account/server/home, failed disk writes, repeat taps,
and small-screen large-text UI consent and pause. No production deployment,
release, physical Android/actual emulator evidence, or seven-day trial.
