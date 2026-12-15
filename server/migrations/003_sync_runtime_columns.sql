-- 补齐运行时所需字段与商店描述，对齐 domain 模型与 MemoryStore
ALTER TABLE users
    ADD COLUMN IF NOT EXISTS daily_coin_minutes INTEGER NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS daily_feed_count INTEGER NOT NULL DEFAULT 0,
    ADD COLUMN IF NOT EXISTS daily_pet_count INTEGER NOT NULL DEFAULT 0;

ALTER TABLE cats
    ADD COLUMN IF NOT EXISTS next_level_exp INTEGER NOT NULL DEFAULT 30,
    ADD COLUMN IF NOT EXISTS visual_status VARCHAR(24) NOT NULL DEFAULT 'energetic',
    ADD COLUMN IF NOT EXISTS last_nudge_at TIMESTAMPTZ;

ALTER TABLE focus_sessions
    ADD COLUMN IF NOT EXISTS satiety_drain INTEGER NOT NULL DEFAULT 0;

ALTER TABLE shop_items
    ADD COLUMN IF NOT EXISTS description TEXT NOT NULL DEFAULT '';

UPDATE shop_items SET description = '性价比最高的日常口粮' WHERE id = 'staple_basic' AND description = '';
UPDATE shop_items SET description = '大口吃肉，迅速补饱腹' WHERE id = 'staple_can' AND description = '';
UPDATE shop_items SET description = '香脆加餐，经验心情双丰收' WHERE id = 'snack_fish' AND description = '';
UPDATE shop_items SET description = '一口满足，触发特别撒娇动作' WHERE id = 'snack_strip' AND description = '';
UPDATE shop_items SET description = '摆在小屋里陪猫玩耍解闷' WHERE id = 'toy_feather' AND description = '';
UPDATE shop_items SET description = '软乎乎的暖桃色花瓣猫窝' WHERE id = 'decor_sunflower_bed' AND description = '';
UPDATE shop_items SET description = '让小屋清晨充满斜阳窗光' WHERE id = 'decor_window' AND description = '';
UPDATE shop_items SET description = '夜晚陪读时亮起温柔星点' WHERE id = 'decor_starry_wall' AND description = '';
