# 技术架构与工程目录约定

## 1. Monorepo 分工原则

- **`mobile/`**：负责界面呈现、2.5D 小屋层级渲染、Rive/Spine 骨骼动画、本地番茄钟计时器与白噪音播放。
- **`server/`**：负责 1v1 强绑定关系、服务端时间校验、金币发放入账、双人同频判定、并发喂食锁、定时自然饥饿消耗与实时状态推送。

## 2. Flutter 端分层（Feature-First）

- `lib/core/`：网络客户端、主题配色、路由配置、服务器对时工具。
- `lib/features/<module>/`：按业务拆分为 `auth`、`room`、`focus`、`shop`、`couple`，每个模块内部再按需拆 `data/`、`application/`、`presentation/`。
- 状态管理推荐 **Riverpod**，路由推荐 **go_router**。

## 3. Go 后端分层

- `cmd/api/`：程序入口与优雅停机。
- `internal/config/`：环境变量加载。
- `internal/http/`：REST 路由与中间件。
- `internal/modules/`：按领域拆分 `auth`、`couple`、`cat`、`focus`、`shop`。
- `internal/realtime/`：WebSocket Hub，向绑定双方推送专注状态与喂食提醒。
- `internal/jobs/`：后台定时任务（每小时饱腹感 -3、解绑冷静期结算）。

## 4. 关键防作弊与并发规则

1. **金币产出**：由客户端上报开始/结束事件与心跳，服务端依据服务器时间戳核算有效分钟数（单次上限 120 分钟，每日计币上限 480 分钟）。
2. **并发喂食**：采用数据库事务或 Redis 分布式锁校验当前饱腹感，若已满 `100` 则回滚并退还共享背包食物。
