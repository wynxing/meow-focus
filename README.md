# 喵时 MeowFocus

面向情侣与挚友的双人共养猫咪 + 番茄钟专注 App。移动端用 Flutter，后端用 Go + PostgreSQL，正式版本请见 **[最新发布版](https://github.com/wynxing/meow-focus/releases/latest)**。

- **双人共养**：1 对 1 强绑定，共享同一只猫的饱腹度、心情、金币与喂食记录；支持 24 小时冷静期与撤销解绑。
- **专注陪伴**：15 / 25 / 45 / 60 分钟番茄钟、双人同频 1.5 倍金币、3 款白噪音、专注期间猫咪陪学并消耗饱腹度。
- **小屋与商店**：5 个品种（中华田园橘猫 / 三花 / 布偶 / 英国短毛猫 / 暹罗）、8 件商品（4 款口粮零食、逗猫棒、3 件小屋装扮）。
- **视觉风格**：莫比乌斯清线 × Risograph 孔版印刷纸片风，五页统一新视觉（见 [美术规范](docs/ART_STYLE_GUIDE.md)）。

![小屋](docs/art/v1-room-day.png)
![专注](docs/art/v1-focus.png)

更多页面预览：[小屋夜景](docs/art/v1-room-night.png) · [商店](docs/art/v1-shop.png) · [我们](docs/art/v1-couple.png) · [配对设置](docs/art/v1-pairing.png)

## 仓库结构

```text
.
├── docs/                 产品、架构、UI 与美术文档 + 当前版本界面预览图
├── mobile/               Flutter 客户端（Android 已验证；iOS 原生壳尚未生成）
│   ├── assets/images/v2/ 当前美术资源：场景板、透明猫咪母版、商店图标、纸纹颗粒
│   ├── assets/fonts/     MeowSans（Noto Sans SC 子集，SIL OFL）
│   ├── lib/core/         主题、素材清单、Paper UI 组件、Riverpod 状态、网络、路由
│   ├── lib/features/     auth / room / focus / shop / couple
│   ├── test/             单测、布局守卫、文案守卫、渐进式披露、alchemist 金图
│   └── tool/             Android 清单补丁脚本
├── server/               Go 1.22 后端（内存 / PostgreSQL 双存储、SSE 实时推送、定时任务）
└── .github/workflows/    ci.yml（PR 与 main 检查）+ release.yml（v* 标签发版）
```

## 本地快速开始

### 1. 启动 Go 后端

**最省事的内存模式**（不需要数据库，重启即清空）：

```bash
cd server
go run ./cmd/api
```

**PostgreSQL 模式**（数据持久化，需要 Docker）：

```bash
cd server
cp .env.example .env          # 把 JWT_SECRET 换成自己的长随机串
docker compose up -d postgres
STORE_DRIVER=postgres \
DATABASE_URL="postgres://meow:meowpass@localhost:5432/meow_focus?sslmode=disable" \
JWT_SECRET="<your-random-secret>" \
go run ./cmd/api
```

启动时会自动执行 `server/migrations/` 内的迁移。健康检查：`GET http://localhost:8080/healthz` 返回 `{"status":"ok"}`。

### 2. 运行 Flutter 客户端

仓库不提交 `android/`、`ios/` 原生壳目录，首次运行前先在本地生成（推荐 Flutter `3.50.3`）：

```bash
cd mobile
flutter create . --platforms=android --org com.wynxing --project-name meow_focus
flutter pub get
dart run tool/patch_android_manifest.dart   # 注入 INTERNET 权限、明文调试开关与中文应用名
flutter run
```

App 内进入 **我们 → 配对设置** 填写后端地址（真机连电脑可用局域网 IP，例如 `http://192.168.1.20:8080/api/v1`；安卓模拟器可用 `http://10.0.2.2:8080/api/v1`），再点 **连接并登录**。

## 测试与质量门

```bash
cd mobile
flutter analyze
flutter test                  # 全部测试（含金图比对）
flutter test --update-goldens # 改 UI / 文案后重新生成基准图
```

`mobile/test/` 的几道防线：

| 文件 | 守什么 |
| :--- | :--- |
| `widget_test.dart` | 状态机、登录恢复、错误映射、房间/专注组件交互（含摸猫与喂食弹窗） |
| `layout_guard_test.dart` | 7 个关键页面在 360×640、390×844、320×568 及 1.3 倍系统字号下无溢出，主按钮完整可点 |
| `copy_guard_test.dart` | 常驻中文文案单条 ≤ 24 字（防解释文本回潮） |
| `progressive_disclosure_test.dart` | 规则弹窗、假期确认框、喂食占位符等按需层入口与内容 |
| `golden_test.dart`（alchemist） | 7 个界面状态 × 小屏/标准屏 + 1 张大字模式，共 15 个场景做像素级回归（容差 1%） |

基准图提交在 `mobile/test/goldens/ci/`，由 alchemist 用 Ahem 方块字体渲染以保证跨平台稳定；本地不带 `CI` 环境变量运行时会另生成带真实中文的 `mobile/test/goldens/<platform>/` 供肉眼检查，该目录不入库。`docs/art/v1-*.png` 即这些可读版预览图。

## CI 与发版

- **CI**（`.github/workflows/ci.yml`）：PR 到 `main` 与 push `main` 时触发。`server-ci` 跑 `go test -v -race ./...`（含 PostgreSQL 16 集成测试），`mobile-ci` 跑 `flutter analyze` + `flutter test`。
- **发版**（`.github/workflows/release.yml`）：推送 `v*` 标签（或在 Actions 手动 `Run workflow`）触发。流程会跑 Go 测试并编 Linux 服务端二进制、生成 Android 工程并 patch 清单、跑 Flutter analyze/test、`flutter build apk --release`，最后附带 SHA-256 校验文件发布到 GitHub Releases。

当前源代码版本 `mobile/pubspec.yaml` 为 `1.1.0+17`，对应 [v1.1.0](https://github.com/wynxing/meow-focus/releases/tag/v1.1.0)（通过发布构建后提供安卓 APK 与 Linux 服务端二进制）。另有 [Windows 独立免安装桌宠预览](desktop/README.md)，未签名。安全联网功能需另行配置服务端；发版不等于现网部署。版本历史见 [CHANGELOG.md](CHANGELOG.md)。

## 相关文档

- [产品需求文档 PRD v1.2](docs/PRD.md)
- [技术架构与工程约定 v1.1](docs/ARCHITECTURE.md)
- [美术风格与生产规范 v2.0（莫比乌斯清线 × Risograph）](docs/ART_STYLE_GUIDE.md)
- [界面文案与渐进式披露规范 v1.1](docs/UI_GUIDELINES.md)
- [版本更新记录](CHANGELOG.md)

## 开源协议

本项目代码采用 [MIT License](LICENSE)。

`mobile/assets/fonts/` 下的 `MeowSans` 字体（Noto Sans SC 子集）继续遵循 **SIL Open Font License 1.1**，详见 [OFL.txt](mobile/assets/fonts/OFL.txt)。

### Android 应用内更新

新增「配对设置 → 应用更新」；固定签名配置、旧版本迁移和验收见 [Android 应用内更新](docs/ANDROID_IN_APP_UPDATE.md)。
