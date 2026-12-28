-- Mutually enabled quiet household board. No message history or notifications.
CREATE TABLE IF NOT EXISTS quiet_note_boards (
    couple_id BIGINT PRIMARY KEY REFERENCES couples(id),
    revision BIGINT NOT NULL CHECK (revision > 0),
    a_enabled BOOLEAN NOT NULL,
    b_enabled BOOLEAN NOT NULL,
    window_revision BIGINT NOT NULL CHECK (window_revision >= 0 AND window_revision <= revision),
    CHECK ((a_enabled AND b_enabled) = (window_revision > 0))
);
-- One latest authored text per member; only the current consent window is visible.
CREATE TABLE IF NOT EXISTS quiet_notes (
    couple_id BIGINT NOT NULL REFERENCES quiet_note_boards(couple_id),
    user_id BIGINT NOT NULL REFERENCES users(id),
    window_revision BIGINT NOT NULL CHECK (window_revision > 0),
    body VARCHAR(60) NOT NULL CHECK (char_length(body) BETWEEN 1 AND 60),
    written_at TIMESTAMPTZ NOT NULL,
    PRIMARY KEY (couple_id, user_id)
);
CREATE TABLE IF NOT EXISTS quiet_note_receipts (
    user_id BIGINT NOT NULL REFERENCES users(id),
    request_id VARCHAR(64) NOT NULL,
    couple_id BIGINT NOT NULL REFERENCES couples(id),
    payload_digest CHAR(64) NOT NULL,
    outcome VARCHAR(16) NOT NULL CHECK (outcome IN ('applied','conflict','not_allowed')),
    revision BIGINT NOT NULL CHECK (revision >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (user_id, request_id)
);
