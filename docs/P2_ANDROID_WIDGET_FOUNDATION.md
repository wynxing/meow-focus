# P2 Android 桌面陪伴小组件：可信数据与清除底座

第一轮只做可检验的显示状态、隔离和桥接契约。**尚无桌面布局/AppWidgetProvider，未安装到设备，也未在生产 App 启用通道**。下一轮原生组件使用此契约，不修改服务器、奖励或计时行为。

- 真实已认证、完整当前双人小屋 dashboard 成功响应后才能提取证据；使用当前安全账号 URL/实例/账号/真实 couple/cat/partner 校验（只存在 App 内）。原始 breed 必须为五种之一，mood/satiety/status 必须有效，不从默认 UI/演示补字段。仅允许三个温和状态：resting / needsCare / playful，不输出数字、名字、日志、便签、不显示搭档活动。
- cat_observed_at_ms 是完成可信 dashboard 读取时本机 UTC 观察时刻；不是服务器最后活动时间、不承诺在线。后续画面始终标为最近可信观察，超过 24h/时钟倒退清空或显示待同步。App 已知网络同步失败、账号不再匹配、退出/密码更新、身份或小屋变更、解绑动作开始/冷静期/归档等清除证据；独立 generation 拒绝早先 dashboard 回补。取消解绑后须重新读取当前可信小屋。
- 只能从本人当前安全账号已经得到服务器确认并持久化的 running FocusRun（非 legacy、本机 demo、pending、recover 尚未确认或终态），提取真实原始 deadline 和最近一次原任务确认时刻。原始 deadline 不因倒计时 tick 而滚动；限制 10–120 分钟，时钟倒退或异常时间不展示；终点计算最多为 0，仅提醒进 App 确认。Widget 不结算、不开始/取消专注，不读取或写入业务/网络，不使用第二套定时器。
- 原生边界 JSON-compatible Map v1 **仅** `schema:1,breed,vibe,cat_observed_at_ms`，可选成对 `focus_confirmed_at_ms,focus_deadline_ms`。无任何服务地址、账号 ID、token、昵称、猫名、伙伴、便签、标签、历史、奖励、焦点 session ID。时间仅是自己计时；不生成历史或共享数据。
- `projectCurrentWidget(app,timer,now)` 无副作用。 `AndroidWidgetSnapshotSink.replace` 调用 meow_focus/widget 通道 replaceSnapshot，传 Map 或 null（清空）；`WidgetSnapshotPublisher` 串行化、去重相同 wire、跳过已过时的排队展示，保留 clear 屏障；每秒 timer tick 不产生新的 wire。失败不暴露 payload，下一显式更新/恢复可重试。已进入本地 IO 的旧显示可能短暂呈现直到 clear 完成；未能清除设备存储不应假称成功，下一次重试。
- 下一轮在生成 Android 工程的 tool/patch_android_manifest.dart / android_update 源模板接 AppWidgetProvider、仅同应用私有且不备份的 snapshot、严格原生字段类型验证，初始化时先 clear 再发布，用户添加小组件后才呈现或保存。原生 launcher 仅读取/显示，系统出于省电可能延迟刷新，所以明确标记同步时刻、预计结束时刻；不使用常驻服务、精确闹钟、通知权限或后台网络。点击仅进入房间/专注页面，不传业务数据，更不自动开始/结算。
- 猫咪仍使用 assets/images/v2/cats/cat_{breed}_{home,study}.png 完整原画，不切碎头尾；下一轮可添加离线真实预览和大小兼容测试。

测试：精确 wire、五品种、未知/缺失数据拒绝、时钟倒退/过期/clamp、实际 MethodChannel 参数、清除屏障及失败重试、真实 dashboard 权限及退出、解绑与陈旧并发读、未确认启动/确认恢复/取消失败。实际 Widget、Android 实体设备、添加/大小调整/省电/重启/点击待下一阶段。
