# Personal seven-day focus report dates

The online personal report now requests the Android device's IANA timezone
(e.g. Asia/Shanghai or America/New_York). No location permission or geolocation
is used; Android's configured system timezone is sufficient. Reopening or
refreshing the report reads the configured zone again. Non-Android devices
without that native bridge and unsupported identifiers use UTC.

The server continues to authorize by the authenticated account, retrieves
completed positive-duration sessions only, and bins each actual completion
instant into its local calendar date. It uses IANA tzdata (embedded for images
without system tzdata), calendar-date stepping, and actual timezone conversion,
not a fixed present-day offset or relabeling UTC aggregates. This handles
DST-length days. Aborted/running sessions, future records and other users'
sessions are excluded; seven dates are returned even if they have no history.

`GET /api/v1/focus/weekly?timezone=Asia%2FShanghai` returns `timezone` and seven
buckets. Without the query the response remains UTC for previous clients.
Unsupported timezone or ambiguous duplicate parameter returns an explicit
400. New clients accept the exact requested timezone, or UTC if an older server
ignores the parameter or explicitly rejects the identifier. They show the
actual date basis and a fallback message rather than presenting UTC as local.

Daily coin caps, daily feeding counters, and reward reset policy remain UTC.
Only the personal seven-day report changes; it does not increase rewards or
share more partner data. Local demo history remains labeled UTC because its
old buckets do not contain individual completion instants. It is never mixed
with online history or relabeled as local. If a saved online account is offline,
the report waits for reconnection rather than substituting demo history.

Regression tests cover Shanghai midnight, New York spring DST, UTC default,
Memory and PostgreSQL, HTTP validation / isolation, old server fallback,
and mobile model protection. No database migration is needed for this change.
