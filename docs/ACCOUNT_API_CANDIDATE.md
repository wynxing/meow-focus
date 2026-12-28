# P0-A2 · 强认证 API 候选（仅隔离测试）

关联 #34、A1 草稿 #38。本分支新增可测试的强认证 API，与旧版运行方式隔离。客户端还未接入，**不发布、不部署、不在真实数据库执行模式切换**。现有生产版本不受影响。

## API 合约
健康检查 GET /healthz 返回 auth_mode（legacy / account），account 模式另有稳定 server_id。客户端必须验证 HTTPS 证书与准确 origin 后才能传输凭据，不能在能力探测失败或旧接口返回 401 时回退至昵称登录。认证接口均在 /api/v1/auth/account/ 下，使用 application/json，返回 no-store。

| POST | 请求字段 | 成功 |
| --- | --- | --- |
| claim | code, login, password | 201，user_id 与一次性展示 recovery_code |
| login | login, password | 200，user_id、session_id、访问/刷新凭证与有效时间 |
| refresh | refresh_token | 200，同会话新访问/刷新凭证 |
| recover | login, recovery_code, password | 200，新 recovery_code，旧会话全部撤销 |
| change-password | login, old_password, new_password，且授权头 | 200，新 recovery_code，重新登录 |
| logout | 授权头 | 204，当前会话撤销 |

GET /api/v1/auth/me 及业务 API 仅用 Authorization: Bearer。错误统一为结构化 error 字段，不能凭错误区分未注册/凭据错误或认领失败；升级旧客户端提示 426，429 提示稍后重试。登录标识无公开查找接口。SSE 不允许 query token，在每个事件之前以及每 5 秒验证会话和配对归属；失效关闭，让客户端重新认证。

## 仅隔离测试的运行要求
真实部署设置必须由项目所有者评审批准。候选支持一个独立 TLS 实例，启用 `ACCOUNT_AUTH_MODE=secure` 时明确要求专用 PostgreSQL、稳定的 `ACCOUNT_SERVER_ID`、受信 TLS 证书与私钥文件和维护的密码拒绝列表文件。该模式无内存数据库回退、无旧令牌解析、不信任转发身份/HTTPS 标头、不开放跨域认证。默认 legacy 是为了当前旧版本兼容，但一旦本数据库激活新模式或具有新凭据，新二进制拒绝 legacy 启动；模式记录持久化，Server ID 不可无意改变。旧二进制无法理解新模式标记，切换必须在受控维护窗口停止所有旧进程，不得用旧二进制回退。

禁止在真实库试运行此候选。隔离测试使用虚构账号、专用数据库、测试 TLS 证书和受信测试客户端。不能使用明文、忽略证书错误、生产凭据或通过 URL 传输令牌。

## 本批验证与尚存门槛
- HTTPS 端到端测试：旧认证拒绝、原账号认领、真实授权、刷新、撤销、恢复、无 query token、SSE 撤销后不发送事件、非法超大 JSON 拒绝。
- 单进程认证限流（全局、直连来源、登录名）与 KDF 并发限制，维护密码拒绝列表。后续如多实例/公网使用，需共享持久限流、审计、资源限额和网关控制。
- PostgreSQL 模式锁和旧 schema 迁移测试：确保相同实例身份幂等、不同实例 ID 与 legacy 回退被拒绝。
- 尚未完成：Android UI、安全存储、同一 server_id/user_id 的离线专注恢复、对已开始的业务事务进行撤销时的边界验证、生产部署拓扑/备份/人工认领政策和实体 Android 回归。认证在每个请求的入口检查；已进入执行的业务请求不保证能被中途撤销，不应宣称事务级撤销已完成。正式切换之前必须独立审核。
