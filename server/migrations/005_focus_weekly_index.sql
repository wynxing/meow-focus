-- Recent personal completed sessions are the only input to weekly summaries.
CREATE INDEX IF NOT EXISTS focus_sessions_completed_user_ended_idx
ON focus_sessions (user_id, ended_at)
WHERE status = 'completed' AND actual_minutes > 0;
