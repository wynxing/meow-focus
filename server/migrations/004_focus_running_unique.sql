-- 保障同一用户同一时刻最多只有一条 running 专注记录
UPDATE focus_sessions
SET status = 'aborted', ended_at = NOW()
WHERE status = 'running'
  AND id NOT IN (
      SELECT MAX(id) FROM focus_sessions WHERE status = 'running' GROUP BY user_id
  );

CREATE UNIQUE INDEX IF NOT EXISTS idx_focus_sessions_one_running_per_user
    ON focus_sessions (user_id)
    WHERE status = 'running';
