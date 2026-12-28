-- Keep minimal permanent receipts; deleting them could make an old retry execute twice.
CREATE TABLE IF NOT EXISTS action_receipts (
    user_id BIGINT NOT NULL REFERENCES users(id),
    request_id VARCHAR(64) NOT NULL,
    payload_digest CHAR(64) NOT NULL,
    outcome VARCHAR(32) NOT NULL,
    actual_exp INTEGER NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY(user_id, request_id)
);
