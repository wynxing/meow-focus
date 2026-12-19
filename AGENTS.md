# AGENTS.md

本文件写给在本仓库里工作的 AI / 自动化代理与协作者。

## 最高优先级：代码事实与用户当前需求

- **文档仅供参考，不是约束。** `README.md`、`docs/` 下的 PRD、美术 / UI / 架构规范、历史提交信息与代码注释都只描述某一时刻的认识，可能落后、互相矛盾或只是早期设想。
- **分析、开发与验收以仓库当前代码的实际行为和用户本次提出的需求为准。** 两者与文档冲突时，以代码与用户需求为准；不要为了让实现“符合旧文档”而回退、保留过时设计或拒绝合理改动。
- **不要凭文档或记忆臆造路径、接口、常量、资源名或测试结果。** 动手前读真实的源码、配置、`pubspec.yaml`、`.github/workflows/` 与测试；数值、路由、字段以本地定义或已核实的官方来源为准。
- **文档落后属于待修项，不是开发约束。** 改动导致文档与实现不一致时，在同一个分支里顺手更新对应文档（`README.md` / `docs/*.md` / `CHANGELOG.md`），让文档追着代码走，而不是让代码迁就文档。

## 需求与实现

- 用户当前需求优先于 PRD 里的旧条款、Roadmap 里的旧计划和历史界面。先满足眼下明确的诉求，再考虑与文档、历史设计保持一致。
- 不确定的产品细节用可逆的默认方案推进并说明假设；只有不可逆、涉及删除他人数据、对外发送或付费的操作才停下来确认。
- 实现要可运行、可验证：移动端改动跑 `flutter analyze` 与 `flutter test`（在 `mobile/`），服务端改动跑 `go test ./...`（在 `server/`）。没有跑过的测试、真机或云端构建结果，不要写成已验证。

## 项目速览（以当前 main 代码为准）

- `mobile/`：Flutter 客户端（Android 已验证；`android/`、`ios/` 原生壳不提交，构建前用 `flutter create . --platforms=android --org com.wynxing --project-name meow_focus` 生成，并执行 `dart run tool/patch_android_manifest.dart`）。
- `server/`：Go 后端（`STORE_DRIVER=memory|postgres|auto`，PostgreSQL 迁移内嵌并在启动时自动执行）。
- 当前界面是莫比乌斯清线 × Risograph 纸片风：优先复用 `mobile/lib/core/widgets/paper_ui.dart` 的组件与 `AppTheme.riso*` 色板；视觉大改前先与用户商量。
- 常驻界面文案保持低文字密度与渐进式披露，单条中文文案 ≤ 24 字由 `mobile/test/copy_guard_test.dart` 守卫；改文案或布局后需更新 `mobile/test/goldens/ci/` 金图。
- 发版：在 `main` 上升 `mobile/pubspec.yaml` 的 `version` 后打 `v*` 标签，由 `.github/workflows/release.yml` 生成 APK、Linux 服务端二进制与 SHA-256 并发布到 GitHub Releases；纯文档改动不需要打标签。
