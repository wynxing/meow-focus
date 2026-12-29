# 喵时 · Windows 桌宠跨端同步原型

这是 **独立、免安装、未签名的桌宠跨端联动实验原型**，随 v1.1.0 提供的 Windows 预览（不是安装版），不改变手机端或服务器。仅面向 Windows 10/11 x64。上一版离线活体窗口已由项目所有者试用并合并；用户已同意合并与发布本次跨端候选；助手独立验证范围为隔离服务端及交叉编译，未运行实际 Win32 界面。

## 试用

1. 解压整个 ZIP（保留 exe 旁边的 assets 目录），自行决定是否运行 MeowFocus-Pet-Demo.exe。它不需要管理员权，也不安装服务或自启动项。因为实验包未签名，Windows 可能提示未知发布者；没有要求关闭安全保护。
2. 猫咪默认位于主屏工作区右下角、不强制置顶、不穿透、不抢焦点。在猫身体上按住左键拖动；轻点（不拖动）触发温柔眯眼和耳尾反馈；透明像素不挡住其他窗口。猫咪会追视移动的鼠标，即使点击穿透，停下后自然回正。
3. 右键猫咪或通知区域的「喵时 · 离线演示」图标（也可能在隐藏图标内），可切换五品种、切换 home/study 演示姿势、置顶、点击穿透、隐藏、回到右下角、暂停动画（减少动态）。
4. 开启穿透/隐藏后，从通知区域菜单恢复或退出。托盘注册失败时程序应退出；Explorer 重启时尝试恢复托盘，失败则退出。
5. 菜单中「退出桌宠」关闭进程。删除解压目录即可移除原型。不影响手机记录。

默认是离线演示，不主动联网。未登录或同步失效时 study 姿势仅演示；不声称正在专注、猫咪状态实时、或可以杀进程后结算。

## 可选与手机账户同步（候选服务需要另行配置）

在托盘/猫咪右键菜单选择「连接手机账号…」：
1. 输入自己确认的 HTTPS 服务器（域名、证书有效）。先检查服务器，显示其完整实例 ID（可选中复制核对）；未验证 TLS、账号能力和 companion_snapshot v1 不能填写登录凭据。不要向不认识的服务器提交密码。
2. **明确核对服务器后**输入原安全账号登录名和密码，再点击「确认此服务器并登录」。密码输入框遮蔽字符，不写文件、注册表、命令行或日志。没有旧昵称登录/HTTP/跳转/忽略证书的回退，也不保存登录状态或自动启动。
3. 成功后，猫咪切换为当前真实小屋品种；仅本人仍有可信 countdown 时为 study 姿势。托盘提示和右键菜单显示温和猫咪状态、最近同步和本人的**预计**剩余/「等待手机确认」。未同步、隐藏、休眠/时钟变化、退出、账号或小屋失效时清除状态并回到明确标记的本地演示。无同步数据时不冒充当前小屋。
4. 仅可见时每 30 秒单次同步，最多 45 秒保留（含观察延迟），账号过期/身份不一致要求重新登录。桌宠不会启动、取消、结束专注、领取奖励、喂猫或读取搭档记录。手动「退出同步账号」立即清除本机并尝试撤销此次会话；未确认远端退出会明确提示。退出进程不留本地凭据，服务端会话按原策略过期。

需安装了 [只读快照候选](../docs/P2_COMPANION_SNAPSHOT.md) 的安全 HTTPS 后端（随 v1.1.0 提供服务端二进制，生产环境未自动部署）。不要将试验包连接不明服务器或使用现网旧版的 legacy 凭据；旧后端会拒绝兼容性检查。

## 技术取舍

- 独立 Go 1.22 模块，标准库 + Win32 原生窗口、GDI DIB、通知区域菜单；无 Flutter/Chromium 运行时、第三方 SDK、远程依赖。同步客户端使用 Go 标准库 HTTPS/TLS 系统 CA；只发送已有安全账号认证/刷新/登出和只读快照。
- 每个品种的 home/study 使用手机端既有完整 1024×1024 PNG。整张母版降采样至 256×256 premultiplied BGRA；无头尾拆层、外轮廓拼接或美术文件改动。复用手机端原有 60 张校准眼纹理和两眼开口/覆盖轮廓，做平滑追视与曲线眨眼；从实际 CatPoseProfile 生成全五品种两姿势校准，以耳轴、连续尾链、脸部和爪锚点约束整张母版逆向形变。保留原图静止基线，桌面小尺寸采用保守幅度。自然待机包含呼吸、偶尔耳动、间歇尾摆和随机眨眼/瞥视；专注姿势动作更克制。
- `UpdateLayeredWindow`、`WS_EX_LAYERED` 负责像素级透明；用户明确切换 `WS_EX_TRANSPARENT` 全穿透。原型的 DPI 策略是系统 DPI 感知；多屏/不同缩放仍待实测。可见且未暂停时使用 40ms Windows 消息定时器（最高约 25 帧/秒）；仅在内存采样当前鼠标坐标，无全局钩子、文件或网络记录。隐藏、暂停、退出即停定时器。重复使用一个 GDI DIB/DC，析构或显示变化时释放；尊重系统初始减少动态设置。尚无真机 CPU、内存、功耗数据。
- 不写本地偏好，关闭后恢复默认；不持久化服务器地址、账号、令牌、昵称、搭档、便签或显示快照；会话和观察在进程内存中，显式退出清空。

## 构建和证据

在电脑装好 Go 1.22+、Python 3 后，从仓库根目录：

```sh
cd desktop
python3 generate_rig.py --check
go test -race ./...
GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go vet ./...
python3 package.py ../MeowFocus-Windows-Offline-Demo.zip
```

Windows PowerShell 可用 `$env:GOOS="windows"; $env:GOARCH="amd64"; $env:CGO_ENABLED="0"; go vet ./...`，打包命令改为 `python package.py ../MeowFocus-Windows-Offline-Demo.zip`。ZIP 自带原始资源的 SHA256 清单，构建不访问网络。

已验证：Linux 上跑原画透明边缘、premultiplied BGRA、整图采样、白名单、初始位置、五品种两姿势追视/眨眼区域与静止准确性、复合极端形变的爪/眼锁定和无折叠面积约束、模拟鼠标/待机/轻点；安全 HTTPS 客户端、严格字段/时钟、登录/刷新/退出、隐藏/切换世代竞态；windows/amd64 静态 vet、ABI 尺寸编译断言及 Windows GUI PE 交叉编译。**未实际运行本次联动版 Windows EXE**，普通主仓库 CI 只覆盖原 Android / Go 后端，不能代替 Windows 实机体验。

## 待实机验收

- 透明留白点击可穿透；正常拖动、置顶、取消置顶；全穿透时其他软件正常点击，托盘可恢复；隐藏、重新显示、退出均成功。
- Explorer 重启、多屏切换、显示缩放、显示器拔插；菜单展开/消失后不抢走用户输入；五品种两个姿势无遮挡、无头尾缝；移动鼠标、停下复位、自然眨眼、耳尾/呼吸、轻点反馈与拖动不混淆、关闭动画后静止、穿透时仍能追视。
- 空闲 15 分钟、连续切换 50 次姿势、退出后无进程；记录实际平均 CPU、工作集与 GDI 资源；真实手机安全账号与桌宠联动的 Windows 原生界面、托盘状态及设备实际性能。

Win32 依据：[layered windows](https://learn.microsoft.com/en-us/windows/win32/winmsg/window-features)、[UpdateLayeredWindow](https://learn.microsoft.com/en-us/windows/desktop/api/winuser/nf-winuser-updatelayeredwindow)、[notification area](https://learn.microsoft.com/en-us/windows/win32/shell/notification-area)、[TaskbarCreated](https://learn.microsoft.com/en-us/windows/win32/shell/taskbar)。


### 真正服务端契约的隔离联动回归（非用户真实账户）

```sh
cd server
go build -tags companion_fixture -o /tmp/meow-companion-fixture ./tool/companion_fixture
cd ../desktop
MEOW_COMPANION_FIXTURE_BIN=/tmp/meow-companion-fixture go test -run TestRealServerCompanionClient -v
```

该测试启动独立内存 Go router 和临时 loopback TLS，测试进程仅信任该 fixture 的临时证书，纯 Go Windows 客户端实现连接实际服务端，另一个虚构“手机”客户端调用真实 start-recoverable/abort/解绑接口，验证搭档不能制造本人计时、自己的原截止不变、取消/冷静期及退出正确处理。另有固定时钟测试覆盖过期和回退。该临时 fixture 不进正式应用，不向 Windows 账户库或系统 CA 安装证书；正常 Windows EXE 永远使用系统信任根，不能绕过 TLS。

### Windows 原生界面隔离验收工具

`python3 package.py ../MeowFocus-Windows-Fixture-UI.zip --fixture-ui` 构建单独的三进程实验包：控制台启动器、专用虚构账户桌宠、仅本机临时 HTTPS 的真实后端。使用说明在 `README_FIXTURE.md`，正常包不包括这些二进制或 fixture 信任根。此工具不会安装系统证书或接入任何现网。

在 Linux 上可额外编译无窗口的生命周期辅助程序并运行同样的真实启动/退出与虚构手机控制回归：

```sh
cd server
go build -tags companion_fixture -o /tmp/meow-companion-fixture ./tool/companion_fixture
cd ../desktop
go build -o /tmp/meow-fixture-pethelper ./internal/companionfixture/testdata/pethelper
MEOW_COMPANION_FIXTURE_BIN=/tmp/meow-companion-fixture MEOW_COMPANION_PET_HELPER_BIN=/tmp/meow-fixture-pethelper go test -race -run 'Test(IsolatedLauncher|FixtureHandshake|RealServerCompanion)' -v
```
