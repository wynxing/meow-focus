-- A bounded keepsake album for each household. Only the shared item is retained:
-- no author, exact completion time, session id, or personal focus details.
CREATE TABLE IF NOT EXISTS cat_surprises (
    discovery_order BIGSERIAL NOT NULL UNIQUE,
    couple_id BIGINT NOT NULL REFERENCES couples(id),
    kind VARCHAR(24) NOT NULL CHECK (kind IN ('leaf','feather','pebble','blossom','together')),
    PRIMARY KEY (couple_id, kind)
);
-- Deliberately no historical backfill: discoveries start after deployment.
