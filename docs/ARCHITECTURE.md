# 技术架构与工程约定（v1.1）

> 对齐 `v1.0.0`（Flutter 3.50.3 / Dart 3.14 / Go 1.22 / PostgreSQL 16）。

## 1. Monorepo 分工

- **`mobile/`**：Flutter 客户端。负责五页界面、满屏场景与透明猫咪母版渲染、触摸形变原型、本地番茄钟计时、白噪音播放、本地会话持久化（`shared_preferences`）、SSE 实时消息接收与离线演示态。
- **`server/`**：Go 后端。负责 1v1 强绑定关系、服务端计时的专注校验与金币入账、双人同频判定、并发喂食防重、饱腹度自然下降与解绑冷静期到期归档、SSE 实时事件推送。
- **`docs/`**：产品 PRD、技术架构、UI 与美术规范以及当前版本界面预览（`docs/art/`）。

## 2. Flutter 端分层（Feature-First）

```text
mobile/lib/
├── main.dart                       应用入口（MeowFocusApp + 全局主题）
├── core/
│   ├── assets/asset_manifest.dart  动作枚举、装扮槽位、v2 资源解析（v2CatAsset / v2ItemIconAsset / 背景路径）
│   ├── audio/sound_service.dart    白噪音与提示音（audioplayers）
│   ├── config/                     Android 清单打补丁逻辑（tool/patch_android_manifest.dart 共用）
│   ├── models/app_models.dart      AppViewState、CatState、PartnerSummary、ShopItem、InventoryItem 等
│   ├── network/api_client.dart     Dio 封装、错误码到中文的映射
│   ├── providers/app_providers.dart AppController（AppViewState）与 FocusTimerNotifier（focusTimerProvider）
│   ├── router/app_router.dart      GoRouter：/room /focus /shop /couple 走 StatefulShellRoute，底部自定义 NavigationBar
│   ├── storage/session_storage.dart 内存 / SharedPreferences 会话持久化
│   ├── theme/app_theme.dart        水粉旧常量 + riso* 新色板
│   └── widgets/paper_ui.dart       Risograph 纸片风组件库（见 §2.2）
└── features/
    ├── auth/presentation/pairing_screen.dart   配对设置（服务器连接、领养、品种选择、配对码加入）
    ├── room/presentation/room_screen.dart      小屋页 + 喂食底部弹窗
    │   └── widgets/cat_room_stage.dart         满屏小屋场景与猫咪叠加/点击回弹
    ├── focus/presentation/focus_screen.dart    专注页（学习桌场景、窗框表盘、设置抽屉、身体抚摸原型）
    ├── shop/presentation/shop_screen.dart      商店与共享背包、装扮摆放
    └── couple/presentation/couple_screen.dart  我们页（双人看板、戳一戳、假期小窝、解绑/撤销）
```

### 2.1 状态与数据流

- **`appControllerProvider`**（`StateNotifierProvider<AppController, AppViewState>`）：持有猫、双方摘要、商品目录、背包、喂食记录、邀请码、在线标记、昼夜灯光、最近实时提示等。启动时 `restoreSession()` 从本地存储恢复地址/昵称/令牌并校验或续期（401 自动用昵称重登），然后用 `syncFromServer()` 拉取 `/couples/dashboard` 与 `/shop/items`。
- **`focusTimerProvider`**（`FocusTimerNotifier`）：独立管理 `targetMinutes / remainingSeconds / isRunning / isStarting / selectedTag / selectedNoise`。开始前先调用后端 `/focus/start`，完成或放弃分别调用 `/focus/finish`、`/focus/abort`；切后台/回前台用 `syncClock()` 按真实时间戳校准。
- **SSE**：登录后连 `/api/v1/realtime/stream`，收到 `feed` / `focus` / `unbind` 等事件后刷新 `lastRealtimeNotice` 并触发同步；断线按退避重连，断开连接与切回演示互不干扰。
- **离线演示态**：没有配置服务器时用内置种子数据（含 8 个商品与默认库存）运行全部页面；`配对设置` 里可一键从在线切回演示并保留地址/昵称。

### 2.2 视觉组件与场景渲染

- **`paper_ui.dart`**：`AppTheme.riso*` 色板上的通用件——`InkPanel`（墨线描边 + 硬投影 + 内部 Material 以兼容 ListTile/InkWell）、`PaperButton`（主/次、按下位移与回弹）、`PaperIconButton`（圆形纸片按钮）、`RisoChip`（可选胶囊）、`InkTag`（标签胶囊）、`PaperGrain`（平铺 `grain_tile.png` 纸纹）、`RisoGlyph`（19 种 `CustomPainter` 手绘线性图标：沙漏、食盆、日月、猫币、猫爪、链接、小鱼、播放、停止、信息、声音、返回、刷新、复制、主页、计时器、商店、爱心）。
- **小屋场景**（`CatRoomStage`）：用 `1152×2048` 逻辑画布 + `BoxFit.cover` 保证猫咪、食盆热区、便签与背景板严格对齐；昼夜用 `ColorFiltered` 矩阵压暗；猫咪是透明母版叠在猫窝锚点，带接触阴影椭圆、呼吸动画、点击回弹与纸面弧线/爪印粒子。
- **专注场景**（`_StudyScene`）：背景用 `BoxFit.cover` 铺满，再按相同 `scale/dx/dy` 把 `study_bg_night` 的桌面坐标映射到屏幕；两侧旧相框残留用屏幕坐标 `_AvatarFrame` 木框（「我 / TA」）盖住；猫咪母版在桌面中央，支持按住拖动的矩阵挤压/倾斜原型。
- **响应式**：所有页面在 320×568 / 360×640 / 390×844 与 1.3 倍系统字号下通过布局守卫；场景填充与 UI 浮层分离，滚动内容用 `SingleChildScrollView`/`ListView`，避免 `pumpAndSettle` 依赖循环动画。

## 3. Go 后端分层

```text
server/
├── cmd/api/main.go              入口：加载配置、选择存储、启动饥饿 ticker 与 HTTP 服务、优雅停机
├── internal/
│   ├── config/                  env 配置（SERVER_ADDR / STORE_DRIVER / DATABASE_URL / REDIS_ADDR / JWT_SECRET）
│   ├── domain/                  数值规则：成长阶段、心情加成、同频倍率、每日计币上限、喂食效果
│   ├── http/                    net/http ServeMux 路由装配、CORS、/healthz、SSE /api/v1/realtime/stream
│   ├── httpx/                   统一 JSON 响应/错误、JWT 与鉴权上下文
│   ├── modules/                 auth / couple / cat / focus / shop 五个 REST 模块
│   ├── realtime/                Hub（按 coupleID 订阅广播）
│   ├── jobs/                    RunHungerTicker（自然饥饿与冷静期到期归档）
│   └── store/                   Store 接口、MemoryStore、PostgresStore
└── migrations/                  001_init … 005_focus_weekly_index，go:embed 启动时自动执行
```

- **存储模式**：`STORE_DRIVER=auto`（默认）在显式设置 `DATABASE_URL` 时用 Postgres，否则用内存存储；`postgres` 模式下强制要求非默认 `JWT_SECRET`。`MemoryStore` 用互斥锁保证并发安全，`PostgresStore` 用事务锁（couples → users → inventory）处理并发喂食/购买/解绑等竞态。
- **REST 接口**（统一前缀 `/api/v1`）：
  - 认证：`POST /auth/login`、`GET /auth/me`
  - 关系：`POST /couples/adopt`、`POST /couples/pair`、`POST /couples/unbind`、`POST /couples/unbind/cancel`、`GET /couples/dashboard`
  - 猫咪：`GET /cat`、`POST /cat/feed`、`POST /cat/pet`、`POST /cat/nudge`、`POST /cat/vacation`
  - 专注：`POST /focus/start`、`POST /focus/finish`、`POST /focus/abort`、`GET /focus/weekly`
  - 商店：`GET /shop/items`、`POST /shop/buy`、`POST /shop/decor/equip`
  - 实时：`GET /realtime/stream`（`text/event-stream`，按 `coupleID` 推送事件）
- **专注生命周期**：只有 running 可以完成或取消；已完成的会话拒绝迟到的取消（400），重复取消已取消的会话返回原记录，不变更结束时间。倒计时按真实已用时间与目标时长的较小值结算，正计时仍有单次 120 分钟上限；同频使用双方受限后的有效时间窗口，不把晚结算的网络/后台等待算进去。
- **商店购买**：唯一装扮/玩具数量固定为 1，优先判断是否已拥有；消耗品在乘法前校验数量是否可负担，避免超大数量使整数成本溢出。
- **个人周统计**：`GET /api/v1/focus/weekly` 需 Bearer token，返回 `{"timezone":"UTC","days":[{"date":"YYYY-MM-DD","minutes":0,"sessions":0,"coins":0,"dual_sync_sessions":0},...]}`。日期为 UTC 今日及前六天，按结束日归账，七天有序且无记录补零；仅统计当前登录用户已完成且实际分钟数 > 0 的会话，排除未来结束时间，不依赖会被重置的日计数。客户端展示与双人共享周报仍待后续接入。
- **错误约定**：错误体 `{"error":"..."}`；常见码如 `user has no active couple or cat`（422，客户端映射为未配对并清空家具）、`insufficient coins`（映射为金币不够）。

## 4. 测试结构与 CI

- `mobile/test/widget_test.dart`：状态机、SharedPreferences 持久化、令牌续期、解绑/撤销/422 重置、组件交互（小屋空态、专注摸猫、喂食弹窗）。
- `mobile/test/layout_guard_test.dart`：三种视口 × 7 页 + 1.3 倍字号溢出检查 + 关键按钮可点且在屏内。
- `mobile/test/copy_guard_test.dart`：常驻中文单条 ≤ 24 字，含正向自检与超长视口防懒加载漏扫。
- `mobile/test/progressive_disclosure_test.dart`：专注规则弹窗、假期小窝确认框、喂食占位符等按需层。
- `mobile/test/golden_test.dart` + `test/goldens/ci/`：alchemist 15 个场景像素回归（1% 容差），CI 金图为 Ahem 字体版；本地可生成可读平台版（不入库）。
- `mobile/test/support/ui_test_harness.dart`：固定状态夹具、`NoopSoundService`、预载全部金图所需资源、固定动画帧。
- 后端：`go test -v -race ./...` 包含领域规则单测、HTTP 集成测试与 PostgreSQL 16 集成测试（CI 中通过服务容器运行）。

## 5. 构建与发布

- Android 壳由 `flutter create . --platforms=android --org com.wynxing --project-name meow_focus` 生成；`dart run tool/patch_android_manifest.dart` 幂等注入 `INTERNET` 权限、`usesCleartextTraffic="true"`（内测明文 HTTP）与中文应用名，随后 `flutter build apk --release`。
- `.github/workflows/ci.yml` 在 PR 与 push main 时运行 `server-ci`（Go 测试 + Postgres）与 `mobile-ci`（`flutter analyze` + `flutter test`）。
- `.github/workflows/release.yml` 由 `v*` 标签或手动触发：Go 测试 +  Linux 服务端二进制、Android APK、SHA-256 校验文件，发布到 GitHub Releases。
- 当前版本 `1.0.0+7` → [v1.0.0](https://github.com/wynxing/meow-focus/releases/tag/v1.0.0)；发版前先升 `mobile/pubspec.yaml` 的 `version`，再打标签。

## 6. 已知限制与后续

- 触摸形变目前是矩阵挤压/倾斜原型，不是基于网格或 shader 的毛发级变形。
- 尚无 iOS 原生壳与 iOS 构建验证；Android 端也未做真机自动化 E2E（`integration_test`/Patrol 尚未接入）。
- 旧水粉素材仍留在 `mobile/assets/images/room/` 供旧逻辑兼容回退，后续可清理以减小包体。
- 无后台推送（仅 SSE 前台实时）；假期小窝、解绑冷静期依赖服务端 ticker。
