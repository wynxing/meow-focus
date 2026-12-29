# 密码创建与注册体验 v2

- 注册、旧邀请认领、找回和登录后改密共享同一规则：8～128 个 Unicode 字符，至少一个英文字母和一个数字。大写与符号可选。已有密码只按原哈希验证，登录不执行新建密码规则；不重置旧账号或撤销已有会话。
- 服务端继续使用 Argon2id、单次邀请/恢复凭据及现有登录限流、维护的常见/泄漏密码拒绝列表。8 位是针对当前小范围熟人测试的最低门槛，不是推荐的高强度密码长度。
- 安全 HTTPS /healthz 增加 `password_policy: "v2"`；旧后端无此字段，客户端显示原来的 15 位规则。未知版本不猜测新建密码规则，但允许登录。错误继续返回 `error: "password_policy"`，新增固定 `reason`（too_short、too_long、missing_letter、missing_digit、common、invalid_encoding），不回显密码。登录凭据错误仍是通用错误，不透露密码规则或账号存在性。
- Android 注册、找回和改密：实时长度、字母、数字状态与可选提示；两次密码立即检查，显示/隐藏按钮，服务端拒绝密码时展示具体原因。未通过本地检查不会提交请求或消耗邀请码。新、旧版本能力识别以同一安全服务器实际健康端点为准。
- 正式部署建议同步更新维护密码拒绝列表。使用 `server/tools/build_password_blocklist.py`，输入 [SecLists 固定版本](https://github.com/danielmiessler/SecLists/tree/6b02d1ce413399616075bc5f47705ca097e29bf6/Passwords/Common-Credentials) 的 NCSC 100k 与 Pwdb 1m 文件。脚本检查来源哈希，保留旧名单中仍符合 v2 规则的所有条目，再加入高频候选到 940,000 字节预算；只输出数量、来源和哈希。原始名单及生成文件不进入 Git，不向外部服务发送用户实际密码。
