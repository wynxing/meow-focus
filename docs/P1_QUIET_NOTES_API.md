# P1 安静小屋便签：安全 HTTPS API

基于 #49 存储底座。仅安全账号 HTTPS router 注册，不在昵称/旧 JWT 模式下开放；安全服务 `GET /healthz` 广告 `quiet_notes: "v1"`。真正 TLS + Bearer、无 query token/X-User-ID/代理头或旧接口回退。安全 router 的所有响应含 Cache-Control: no-store。便签没有通知或任何实时事件，读取不会产生已读回执。

## 当前小屋

- GET /api/v1/couples/quiet-notes
  - 200: `{couple_id, revision, self_enabled, partner_enabled, self?, partner?}`
  - `self` / `partner` 为 `{body, written_at}`，仅双边开启、当前窗口有内容时出现。时间是服务端可信 UTC。原作者替换、撤回、关闭、解绑均不返回旧文本，不返回作者 ID。
- POST /api/v1/couples/quiet-notes/command
  - Content-Type application/json（仅 UTF-8）；2 KiB 上限。精确 JSON 对象：request_id、couple_id、expected_revision（必须显式提供 0）、action。仅 write 必须提供 body（其他动作即使空 body 字段也拒绝）。action 枚举 enable/disable/write/retract。
  - 拒绝重复键（含等价转义键）、额外/大小写变体字段、null、无效整数和尾随 JSON；拒绝无效 UTF-8 或未配对 UTF-16 escape surrogate，合法 emoji 与显式 U+FFFD 不改写。最终正文按存储层 1–60 Unicode 码点/240 字节、单行、可见内容约束。
  - 200 不可变回执 `{request_id, outcome: applied|conflict|not_allowed, revision}`。**不是当前快照**，绝不带正文。冲突必须先刷新，用户明示新意图再写（关闭/撤回冲突时立即本地隐藏，不要宣称服务器已关闭）。
- GET /api/v1/couples/quiet-notes/receipts/{coupleID}/{id}
  - 200 返回本人当前小屋的原回执。404 JSON `receipt_not_found` 才表示查无此回执；普通 404 或其他错误绝不是安全重放的依据。不允许跨小屋回执访问。

其他错误只返回 `{"error":"code"}`：400 invalid_note_request/unexpected_query、401 unauthorized、403 household_changed、409 board_changed（快照取出后版本已变；丢弃旧数据重新刷新）、413 note_body_too_large、415 json_required、422 household_unavailable、426 https_required、503 notes_temporarily_unavailable。数据库细节、JSON 原文、令牌不会写入新路由错误或日志。

## 隐私边界和客户端要求

真实账号在解析请求前、读取正文后重新认证；回执输出再次认证并检查仍是当前有效共养。读取快照后再经仅元数据的事务校验当前有效共养及同一 revision；若对方在取快照和响应之间已关闭、撤回或变更，则不返回旧正文，409/403。注销时同样隐藏响应。已授权、已开始传输的 HTTP 响应不可能被撤回；写入已经进入事务后，注销不能保证回滚已经提交的操作。客户端应按当前账号/服务器实例/小屋/伙伴/生命周期 epoch 隔离，并在关闭、退出、切换及重验时清空正文。

丢失响应：先保存无正文的待确认操作 ID 和小屋/账号/实例上下文；仅用户点击确认时查询同 ID，若确认不存在，提示原文字已不在内存时重新输入、主动确认新意图，不能将短便签放普通 SharedPreferences、日志或回执。只有明确可确定原 payload 时才可用同 ID 重试。备份或真实数据迁移另行授权。尚未接 App 界面、未部署。

## 验证

Memory 和 CI 测试 PostgreSQL（真实 TLS、三个虚构账号）覆盖双边同意、原文唯一、合法 surrogate、请求变体、旧回执/关系隔离、无历史、关闭/冷静期/归档；确定性同步闸门验证快照读取后对方撤回、关闭、冷静期（或本账号注销）不返回旧文本，读取正文中途注销不提交写，未找到回执但共养已撤回时不返回可重试 404。无 legacy 路由或明文传输。真实设备待验收，生产未动。
