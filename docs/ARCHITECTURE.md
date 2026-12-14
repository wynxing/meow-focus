# 技术架构与工程目录约定

## 1. Monorepo 分工原则

- **`mobile/`**：负责界面呈现、2.5D 小屋五层渲染、可替换视觉槽位（`AssetManifest`）、本地番茄钟计时器与白噪音交互。
- **`server/`**：负责 1v1 强绑定关系、服务端时间校验、金币发放入账、双人同频判定、并发喂食防重、定时自然饥饿消耗与 SSE 实时推送。

## 2. Flutter 端分层（Feature-First + 可替换美术槽位）

- `lib/core/assets/asset_manifest.dart`：集中管理猫咪动作槽位、小屋装扮与品种配色；默认内置水粉风矢量占位，未来放入 PNG 或 Rive 资源后只需填写路径即可无痛替换。
- `lib/core/models/` & `lib/core/providers/`：数据模型与 Riverpod 状态管理，内置本地演示状态，可直接运行验证五套核心页面流程。
- `lib/core/network/api_client.dart`：对接 Go 后端 REST 接口。
- `lib/features/<module>/`：按业务拆分为 `auth`（领养配对）、`room`（2.5D 小屋与喂食黑板）、`focus`（番茄钟与同频）、`shop`（商店与共享背包）、`couple`（双人看板与假期/解绑）。

## 3. Go 后端分层

- `cmd/api/`：程序入口、优雅停机、启动内存存储（后续可切换 PostgreSQL Store）与定时任务。
- `internal/domain/`：核心数值规则引擎（4 阶段升级、心情 +20% 经验加成、1.5 倍双人同频金币、每日 480 分钟计币上限、每小时 -3 饱腹感与 48h 假期模式）。
- `internal/store/`：抽象 `Store` 接口与线程安全 `MemoryStore`（含 8 款初始商品与原子化满腹退回防重）。
- `internal/modules/`：按领域拆分 `auth`、`couple`、`cat`、`focus`、`shop` REST 处理器。
- `internal/realtime/`：基于 HTTP SSE（`/api/v1/realtime/stream`）的轻量实时推送中心。
- `internal/jobs/`：后台定时任务（自然饥饿消耗与 24 小时解绑冷静期到期归档）。
