-- 初始商店数据（对齐 PRD v1.1 第 4.4.2 节）
INSERT INTO shop_items (id, category, name, price, satiety_delta, exp_delta, mood_delta) VALUES
    ('staple_basic', 'staple', '营养猫粮', 20, 35, 10, 0),
    ('staple_can', 'staple', '鲜肉主食罐头', 45, 60, 25, 5),
    ('snack_fish', 'snack', '冻干小鱼干', 50, 20, 35, 15),
    ('snack_strip', 'snack', '诱猫条', 80, 15, 50, 25),
    ('toy_feather', 'toy', '羽毛逗猫棒', 120, 0, 0, 10),
    ('decor_sunflower_bed', 'decor', '太阳花猫窝', 200, 0, 0, 0),
    ('decor_window', 'decor', '晴天落地窗', 500, 0, 0, 0),
    ('decor_starry_wall', 'decor', '星空壁纸', 900, 0, 0, 0)
ON CONFLICT (id) DO NOTHING;
