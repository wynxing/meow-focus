# 喵时 MeowFocus（暂定名）

面向情侣与挚友的双人共养猫咪 + 番茄钟专注 App（Flutter + 治愈 2.5D 动漫风 + Go 后端）。

## 仓库结构（Monorepo）

- `docs/`：产品 PRD 与技术架构说明
- `mobile/`：Flutter 手机端工程（按业务功能拆分的模块化目录）
- `server/`：Go + PostgreSQL + Redis 后端服务与数据库迁移脚本

## 本地快速启动

### 1. 启动数据库与缓存

```bash
cd server
cp .env.example .env
docker compose up -d
```

### 2. 运行 Go 后端服务

```bash
cd server
go run ./cmd/api
```

默认健康检查：`GET http://localhost:8080/healthz`

### 3. 初始化并运行 Flutter 客户端

首次在本地拉起 iOS/Android 原生壳时，先补齐平台工程目录再运行：

```bash
cd mobile
flutter create . --platforms=ios,android
flutter pub get
flutter run
```

## UI 回归测试（Golden 与布局守卫）

`mobile/test/` 下除业务单测外还有两类界面防线：

- `layout_guard_test.dart`：在 360×640、390×844、320×568 三种尺寸下断言 7 个关键页面无 RenderFlex 溢出，并检查主按钮可点击且完整位于屏幕内。
- `golden_test.dart`（alchemist）：7 个关键界面状态 × 小屏/标准屏 + 1 张大字模式，共 15 个场景做像素级截图比对（容差 1%），基准图在 `mobile/test/goldens/ci/`。

```bash
cd mobile
flutter test                    # 跑全部测试（含截图比对）
flutter test --update-goldens   # 改版后重新生成基准图
```

CI 版基准图的文字是色块（alchemist 为保证跨平台一致）；本地不带 `CI` 环境变量运行时，会在 `mobile/test/goldens/<platform>/` 另生成带真实中文的可读版供肉眼检查，该目录不入库。仓库内置 Noto Sans SC 子集字体（`mobile/assets/fonts/`，SIL OFL 协议）统一真机与测试环境的中文显示。

界面文案遵循「低文字密度 + 渐进式披露」：主屏只留影响当下决策的信息，规则与后果收进信息弹窗、确认框或占位符。完整规则与逐页约定见 [界面文案与渐进式披露规范](docs/UI_GUIDELINES.md)，其中单条中文文案不超过 24 字由 `mobile/test/copy_guard_test.dart` 在 CI 中守卫。

## 相关文档

- [产品需求文档 PRD v1.1](docs/PRD.md)
- [技术架构与目录约定](docs/ARCHITECTURE.md)
- [美术风格与生产规范指南（暂定稿 v0.1）](docs/ART_STYLE_GUIDE.md)
- [界面文案与渐进式披露规范](docs/UI_GUIDELINES.md)
