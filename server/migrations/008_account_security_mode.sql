-- The new binary cannot silently return to legacy mode once this database
-- has activated strong authentication. Older binaries must remain stopped.
CREATE TABLE IF NOT EXISTS account_security_mode (
    singleton BOOLEAN PRIMARY KEY DEFAULT TRUE CHECK (singleton),
    server_id VARCHAR(128) NOT NULL,
    activated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
