-- 喵时 MeowFocus 初始表结构

CREATE TABLE IF NOT EXISTS users (
    id BIGSERIAL PRIMARY KEY,
    nickname VARCHAR(64) NOT NULL,
    avatar_url TEXT NOT NULL DEFAULT '',
    coins INTEGER NOT NULL DEFAULT 0 CHECK (coins >= 0),
    daily_focus_minutes INTEGER NOT NULL DEFAULT 0,
    daily_coin_date DATE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS couples (
    id BIGSERIAL PRIMARY KEY,
    user_a_id BIGINT NOT NULL REFERENCES users(id),
    user_b_id BIGINT REFERENCES users(id),
    invite_code VARCHAR(12) NOT NULL UNIQUE,
    status VARCHAR(16) NOT NULL DEFAULT 'pending', -- pending | active | cooling | archived
    unbind_requested_by BIGINT REFERENCES users(id),
    unbind_effective_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS cats (
    id BIGSERIAL PRIMARY KEY,
    couple_id BIGINT NOT NULL UNIQUE REFERENCES couples(id),
    name VARCHAR(32) NOT NULL,
    breed VARCHAR(24) NOT NULL,
    stage SMALLINT NOT NULL DEFAULT 1, -- 1:奶团 2:顽皮 3:贴心 4:成年
    level INTEGER NOT NULL DEFAULT 1,
    exp INTEGER NOT NULL DEFAULT 0,
    satiety SMALLINT NOT NULL DEFAULT 80 CHECK (satiety BETWEEN 0 AND 100),
    mood SMALLINT NOT NULL DEFAULT 80 CHECK (mood BETWEEN 0 AND 100),
    vacation_mode_until TIMESTAMPTZ,
    last_hunger_tick_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS focus_sessions (
    id BIGSERIAL PRIMARY KEY,
    user_id BIGINT NOT NULL REFERENCES users(id),
    couple_id BIGINT REFERENCES couples(id),
    tag VARCHAR(32) NOT NULL DEFAULT '学习',
    mode VARCHAR(16) NOT NULL DEFAULT 'countdown', -- countdown | stopwatch
    target_minutes INTEGER NOT NULL,
    actual_minutes INTEGER NOT NULL DEFAULT 0,
    is_dual_sync BOOLEAN NOT NULL DEFAULT FALSE,
    coins_earned INTEGER NOT NULL DEFAULT 0,
    status VARCHAR(16) NOT NULL DEFAULT 'running', -- running | completed | aborted
    started_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    ended_at TIMESTAMPTZ
);

CREATE TABLE IF NOT EXISTS shop_items (
    id VARCHAR(32) PRIMARY KEY,
    category VARCHAR(24) NOT NULL, -- staple | snack | toy | decor
    name VARCHAR(48) NOT NULL,
    price INTEGER NOT NULL CHECK (price > 0),
    satiety_delta SMALLINT NOT NULL DEFAULT 0,
    exp_delta INTEGER NOT NULL DEFAULT 0,
    mood_delta SMALLINT NOT NULL DEFAULT 0
);

CREATE TABLE IF NOT EXISTS couple_inventory (
    couple_id BIGINT NOT NULL REFERENCES couples(id),
    item_id VARCHAR(32) NOT NULL REFERENCES shop_items(id),
    quantity INTEGER NOT NULL DEFAULT 0 CHECK (quantity >= 0),
    purchased_by BIGINT REFERENCES users(id),
    is_equipped BOOLEAN NOT NULL DEFAULT FALSE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (couple_id, item_id)
);

CREATE TABLE IF NOT EXISTS feeding_logs (
    id BIGSERIAL PRIMARY KEY,
    couple_id BIGINT NOT NULL REFERENCES couples(id),
    cat_id BIGINT NOT NULL REFERENCES cats(id),
    fed_by_user_id BIGINT NOT NULL REFERENCES users(id),
    item_id VARCHAR(32) NOT NULL REFERENCES shop_items(id),
    note VARCHAR(40) NOT NULL DEFAULT '',
    satiety_delta SMALLINT NOT NULL,
    exp_delta INTEGER NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
