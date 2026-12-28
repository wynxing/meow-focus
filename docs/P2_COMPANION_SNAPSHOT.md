# P2 · 手机 / Windows 桌宠可信只读快照

Windows 原型的身体动画已独立完成，跨端最重要的约束是不创建另一套专注计时/结算，不下载完整用户小屋。此候选只实现服务端快照契约；不部署、不发布、不连接真实账户。

## 能力发现和读取

安全账号 HTTPS 的 `GET /healthz` 新增 `"companion_snapshot":"v1"`；旧版/legacy 未声明且没有对应业务路由。未来 Windows 客户端必须先核实 `auth_mode:"account"`、指定服务器 ID、可信 TLS 证书及 capability，再由本人显式登录。拒绝重定向，不允许 HTTP、legacy JWT、昵称冒充、输入其他 UID 或凭据放 URL。安全 TLS 路由附带 `X-MeowFocus-Server-ID`（与健康接口的公开实例身份一致），客户端在 probe 后拒绝任何身份不一致的响应。

`GET /api/v1/companion/snapshot`，无查询、请求正文或写操作，请求 header `Authorization: Bearer <当前安全访问令牌>`。响应 `Cache-Control: no-store`。只返回下列精确白名单字段（示例数值）：

```json
{
  "schema": 1,
  "breed": "calico",
  "vibe": "resting",
  "observed_at_ms": 1798444800000,
  "focus_deadline_ms": 1798446000000
}
```

- `schema` 固定 1，`breed` 仅 orange/calico/ragdoll/siamese/british_shorthair 五原画。 `vibe` 仅 resting（平静）、needsCare（温和关怀）、playful（亲近）。与 Android 小组件映射一致：饱腹 ≤20 或 hungry_alert/hiding_box 优先关怀，否则 mood≥90 为亲近。读取服务端已存储猫状态，服务端原有 hunger ticker 自行更新；读取不触发自然衰减、每日重置、喂养、金币或其他写入。
- `observed_at_ms` 服务端 UTC Unix 毫秒，是本次一致读取起始时刻，不是实时/缓存永久有效的承诺。客户端必须明确最后可信同步、断网/账号变化/权限失败清空显示证据，禁止猜测当前状态。建议仅可见时 30 秒低频请求、超时停止计时显示；停止/隐藏禁轮询，不存私人快照。
- `focus_deadline_ms` **可选**：只在本人唯一仍 running 的 recoverable countdown 属于当前 active 双人真实小屋时提供，原始 `started_at + target_minutes`（10–120 分钟）。已结束/取消、legacy 未持久确认请求、秒表、旧小屋、未来开始/坏数据都不会显示为当前计时。若当前 running 记录已过原截止，仅显示「待手机确认」，绝不重新倒计时或说已结算。服务端接受开始不代表 App 已收到回执；快照只反映已持久化的真实服务器记录。任何时钟异常都不凭空延长。未来客户端用服务端观察和本机单调时间估计剩余，限制到 0..7200 秒并实行新鲜度限制；不在桌宠启动、停止、取消、结算或重试专注。
- 不发送用户/小屋/猫 ID、名字、原始情绪数值、金币、搭档活动、标签、便签、任何历史或服务器地址。无「双方都在专注」推断。

错误仅返回固定 `{"error":"..."}`，不返回旧数据或底层消息：401 unauthorized，422 household_unavailable（未配对、pending、冷静期、归档或完整证据缺失），403 household_changed（读取过程中改变小屋），400 unexpected_input，503 snapshot_unavailable（读取失败/时钟回退），426 https_required。不是缓存继续使用的许可。

## 一致性和信任

Memory 同一读锁；Postgres 单一 MVCC SELECT（当前非归档关系、完整双方、猫、仅本人 running 记录），重叠/歧义关系拒绝，查询不会选取其他用户的焦点或私人正文。读取后再次校验同一个安全账户与会话，再读取最新最小快照、核对原小屋 scope 和会话。已知解绑/登出/更换小屋/停止专注发生在第一次读取时，不会发回旧数据/旧倒计时；第二次读取之后已传输响应无法撤回，客户端短时有效和世代清理仍必要。没有 migration、数据写入或后台任务新增。注意服务端 API 当前只是候选，未部署；真实手机/Windows 联动仍需要隔离服务器与设备实测。

## 验证

- Memory 和实际 PostgreSQL 集成 fixture（CI TEST_DATABASE_URL）分别覆盖未配对/当前双方/旁人、自己与搭档会话分离、不恢复旧家/legacy/stopwatch、未来/过期截止、取消/正常完成以及重复读不影响 cat/专注/奖励/每日状态。
- 真实 TLS HTTP fixture，检查无 token、旧 JWT、非 TLS 伪造代理头、额外字段/方法、不支持 capability、exact response keys、不泄漏内部故障。阻塞第一次观察后，测试登出、冷静期、归档再配对和中途取消计时的响应屏障。
- Windows 负责下一候选的 HTTPS 客户端、显示新鲜度和账号交互。当前桌宠离线动画原型不自动访问接口。
