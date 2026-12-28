-- Optional recovery key for new clients. Existing rows and clients remain valid.
ALTER TABLE focus_sessions ADD COLUMN IF NOT EXISTS client_request_id VARCHAR(64);
CREATE UNIQUE INDEX IF NOT EXISTS idx_focus_sessions_user_request
    ON focus_sessions(user_id, client_request_id) WHERE client_request_id IS NOT NULL;
