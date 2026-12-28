# P0: recoverable feeding and shop purchases

Candidate based on #41; no production deployment or release. The existing
`/cat/feed` and `/shop/buy` endpoints remain for older clients.

* `POST /api/v1/actions` accepts a random request_id, action (feed or buy),
  cat_id, item_id, note and quantity. The account comes from authentication,
  never from the body. The immutable receipt is keyed by account + request ID;
  all fields are bound by their digest. Reusing a key with changed fields fails.
* `GET /api/v1/actions/{id}` only returns the authenticated owner's minimal
  receipt: outcome, request ID and actual feed XP. No old household snapshot,
  personal note or partner information is returned. The stored digest contains
  no plaintext note. A second intentional purchase uses a new key.
* PostgreSQL serializes duplicate keys using a transaction advisory lock, checks
  the original cat under the couple lock, and commits the receipt with inventory,
  coins, experience and logs. A business rejection rolls back to a savepoint
  and stores the rejection; transient DB failures roll back the entire operation.
  Receipts must not be deleted casually because old requests could execute
  again. For small trusted circles, monitor table size; large deployments need
  admission limits and a deliberate receipt retention protocol. MemoryStore
  serializes operations with its existing lock; its data does not survive server
  restart and is only for development.
* Mobile persists one pending intention per authenticated account, URL and
  secure server instance ID before sending; no credential is stored. A repeat
  reads the receipt first, then only retries that exact original body if no
  receipt exists. The shop and feeding sheet provide “确认或重试上一笔” for
  recovery even if the item is no longer in the backpack. No new mutation is
  made on the same tap when the previous receipt is resolved. Dashboard refresh
  remains authoritative; an unresolved refresh retains the journal.
* Old backend: only explicit plain router 404 on the FIRST attempt permits a
  single legacy write. A lost legacy response is NOT replayed. Instead refresh
  and ask the user to check coins/inventory before deliberately acting again.
  Old endpoints cannot provide exactly-once execution or bind the cat ID.
  Legacy server identity is only URL + account ID; do not replace that server's
  database/identity while pending operations exist. Complete pending legacy
  actions before secure account cutover. Secure mode includes instance ID.
* SharedPreferences is best-effort local persistence, not an fsync guarantee;
  device data clearing or restoring an old backup may lose intent IDs. The
  server guarantees at most one effect per retained key, not global deduplication
  of unrelated intentional actions. Real-device force stop/network loss and
  installed APK upgrade still need isolated test acceptance.
