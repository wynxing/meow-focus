# P1 first slice: current-household growth memories

This is intentionally read-only while P0 still awaits actual Android device
acceptance. Open **我们 → 小屋成长回忆**. The existing authenticated
`GET /couples/dashboard` is the only data source. There is no new database,
write, economy change, milestone reward, extra personal history, notification,
or persistent cache.

- Growth stages follow exactly the existing level thresholds 1, 6, 16, 31.
  Show the stages already reached and the next one; historical unlock dates
  are unknown, so no invented dates or events.
- The existing aggregate is a count of settled same-frequency *focus session
  records*, not distinct overlap events: both partners can have one record for
  the same overlap. Label it accurately; no minutes, personal session tags,
  balance, or invite code included in the projection.
- Up to five actual recent feeding logs (existing shared scope), sorted by
  timestamp and ID, deduplicated by ID. Display recorded time in the device's
  locale; no artificial example logs or claim of lifetime first feeding.
- Data is only rendered for the current active two-person household and
  authenticated user/partner/cat identity. Mixed-household logs or changed
  identity invalidate the whole projection. Local demo, temporary disconnect,
  pending pairing, unauthorized/archived or cooling state show explicit
  unavailable views. On account/household state changes the sheet reloads,
  previous data is hidden on loading/error; on app background it hides the
  view, and revalidates on resume. While opened in foreground, recheck every
  30 seconds as a missed-event safety net (not instant remote revocation).
- Same tab-parent/modal Back semantics as v1.0.7. Scrollable sheet, wrapped
  stage chips, and no changes to the five cat artworks or animation rig.

Test both current members see the same actual dashboard facts, outsider and
archived access fail, a new household has no old data; client test rejects
wrong identities and late replies, no duplicate logs, no cached old result
after failed refresh, and small screen/large text plus Back. A physical Android
review, real network/offline behavior, and 7-day small-circle trial remain open.
Next P1 slice is opt-in shared goal with shared calendar/day boundary, pause,
and mutual confirmation; no rankings, punishment or reward changes.
