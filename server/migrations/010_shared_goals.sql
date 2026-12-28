-- Opt-in daily shared goals. No historical contribution snapshot or rewards.
CREATE TABLE IF NOT EXISTS shared_goals (
    couple_id BIGINT PRIMARY KEY REFERENCES couples(id),
    revision BIGINT NOT NULL CHECK (revision > 0),
    state VARCHAR(16) NOT NULL CHECK (state IN ('proposed','active','paused')),
    target_minutes INTEGER NOT NULL CHECK (target_minutes BETWEEN 10 AND 180),
    timezone VARCHAR(100) NOT NULL,
    proposed_by BIGINT NOT NULL REFERENCES users(id),
    active_from TIMESTAMPTZ,
    CHECK ((state = 'active') = (active_from IS NOT NULL))
);
CREATE TABLE IF NOT EXISTS shared_goal_receipts (
    user_id BIGINT NOT NULL REFERENCES users(id),
    request_id VARCHAR(64) NOT NULL,
    couple_id BIGINT NOT NULL REFERENCES couples(id),
    payload_digest CHAR(64) NOT NULL,
    outcome VARCHAR(16) NOT NULL CHECK (outcome IN ('applied','conflict','not_allowed')),
    revision BIGINT NOT NULL CHECK (revision >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, request_id)
);
-- Existing sessions are never copied or mutated. A bounded current-home query
-- can use this partial index after mutual consent.
CREATE INDEX IF NOT EXISTS idx_focus_shared_goal_completed
    ON focus_sessions (couple_id, ended_at)
    WHERE status = 'completed' AND actual_minutes > 0;
