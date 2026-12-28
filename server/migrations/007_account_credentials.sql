-- Additive identity tables. A missing credential row means an unclaimed user.
-- Existing users and their business records are never rewritten.
CREATE TABLE IF NOT EXISTS account_credentials (
    user_id BIGINT PRIMARY KEY REFERENCES users(id),
    login_name VARCHAR(64) NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    credential_version BIGINT NOT NULL DEFAULT 1 CHECK (credential_version > 0),
    recovery_digest CHAR(64) NOT NULL UNIQUE,
    updated_at TIMESTAMPTZ NOT NULL
);
CREATE TABLE IF NOT EXISTS account_claims (
    digest CHAR(64) PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id),
    expires_at TIMESTAMPTZ NOT NULL,
    consumed_at TIMESTAMPTZ,
    revoked_at TIMESTAMPTZ
);
CREATE UNIQUE INDEX IF NOT EXISTS account_claims_one_pending
    ON account_claims(user_id) WHERE consumed_at IS NULL AND revoked_at IS NULL;

CREATE TABLE IF NOT EXISTS account_sessions (
    session_id CHAR(64) PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES account_credentials(user_id),
    credential_version BIGINT NOT NULL,
    access_digest CHAR(64) NOT NULL UNIQUE,
    refresh_digest CHAR(64) NOT NULL UNIQUE,
    access_expires_at TIMESTAMPTZ NOT NULL,
    idle_expires_at TIMESTAMPTZ NOT NULL,
    absolute_expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ
);
CREATE INDEX IF NOT EXISTS account_sessions_owner ON account_sessions(user_id);
