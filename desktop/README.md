# 喵时 · Windows 桌宠离线原型

这是 **独立、免安装、未签名的活体动画实验原型**，不是 v1.0.7 的 Windows 正式版，不改变手机端或服务器。仅面向 Windows 10/11 x64。上一版静态窗口已由项目所有者试用；本次活体动画改动尚未在真实 Windows 上运行测试。

## 试用

1. 解压整个 ZIP（保留 exe 旁边的 assets 目录），自行决定是否运行 MeowFocus-Pet-Demo.exe。它不需要管理员权，也不安装服务或自启动项。因为实验包未签名，Windows 可能提示未知发布者；没有要求关闭安全保护。
2. 猫咪默认位于主屏工作区右下角、不强制置顶、不穿透、不抢焦点。在猫身体上按住左键拖动；轻点（不拖动）触发温柔眯眼和耳尾反馈；透明像素不挡住其他窗口。猫咪会追视移动的鼠标，即使点击穿透，停下后自然回正。
3. 右键猫咪或通知区域的「喵时 · 离线演示」图标（也可能在隐藏图标内），可切换五品种、切换 home/study 演示姿势、置顶、点击穿透、隐藏、回到右下角、暂停动画（减少动态）。
4. 开启穿透/隐藏后，从通知区域菜单恢复或退出。托盘注册失败时程序应退出；Explorer 重启时尝试恢复托盘，失败则退出。
5. 菜单中「退出桌宠」关闭进程。删除解压目录即可移除原型。不影响手机记录。

这里的 study 姿势只是手动演示。**没有真实计时器、账号、数据同步、奖励、联网或推送**；不声称正在专注、猫咪状态实时、或可以杀进程后结算。

## 技术取舍

- 独立 Go 1.22 模块，标准库 + Win32 原生窗口、GDI DIB、通知区域菜单；无 Flutter/Chromium 运行时、第三方 SDK、远程依赖。
- 每个品种的 home/study 使用手机端既有完整 1024×1024 PNG。整张母版降采样至 256×256 premultiplied BGRA；无头尾拆层、外轮廓拼接或美术文件改动。复用手机端原有 60 张校准眼纹理和两眼开口/覆盖轮廓，做平滑追视与曲线眨眼；从实际 CatPoseProfile 生成全五品种两姿势校准，以耳轴、连续尾链、脸部和爪锚点约束整张母版逆向形变。保留原图静止基线，桌面小尺寸采用保守幅度。自然待机包含呼吸、偶尔耳动、间歇尾摆和随机眨眼/瞥视；专注姿势动作更克制。
- `UpdateLayeredWindow`、`WS_EX_LAYERED` 负责像素级透明；用户明确切换 `WS_EX_TRANSPARENT` 全穿透。原型的 DPI 策略是系统 DPI 感知；多屏/不同缩放仍待实测。可见且未暂停时使用 40ms Windows 消息定时器（最高约 25 帧/秒）；仅在内存采样当前鼠标坐标，无全局钩子、文件或网络记录。隐藏、暂停、退出即停定时器。重复使用一个 GDI DIB/DC，析构或显示变化时释放；尊重系统初始减少动态设置。尚无真机 CPU、内存、功耗数据。
- 不写本地偏好，关闭后恢复默认；不存服务器地址、账号、昵称、搭档、便签，后续只读同步另立安全候选。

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

已验证：Linux 上跑原画透明边缘、premultiplied BGRA、整图采样、白名单、初始位置、五品种两姿势追视/眨眼区域与静止准确性、复合极端形变的爪/眼锁定和无折叠面积约束、模拟鼠标/待机/轻点；windows/amd64 静态 vet、ABI 尺寸编译断言及 Windows GUI PE 交叉编译。**未实际运行本次动画版 Windows EXE**，普通主仓库 CI 只覆盖原 Android / Go 后端，不能代替 Windows 实机体验。

## 待实机验收

- 透明留白点击可穿透；正常拖动、置顶、取消置顶；全穿透时其他软件正常点击，托盘可恢复；隐藏、重新显示、退出均成功。
- Explorer 重启、多屏切换、显示缩放、显示器拔插；菜单展开/消失后不抢走用户输入；五品种两个姿势无遮挡、无头尾缝；移动鼠标、停下复位、自然眨眼、耳尾/呼吸、轻点反馈与拖动不混淆、关闭动画后静止、穿透时仍能追视。
- 空闲 15 分钟、连续切换 50 次姿势、退出后无进程；记录实际平均 CPU、工作集与 GDI 资源；验收后再决定是否加入同一安全账号的只读专注状态。

Win32 依据：[layered windows](https://learn.microsoft.com/en-us/windows/win32/winmsg/window-features)、[UpdateLayeredWindow](https://learn.microsoft.com/en-us/windows/desktop/api/winuser/nf-winuser-updatelayeredwindow)、[notification area](https://learn.microsoft.com/en-us/windows/win32/shell/notification-area)、[TaskbarCreated](https://learn.microsoft.com/en-us/windows/win32/shell/taskbar)。
