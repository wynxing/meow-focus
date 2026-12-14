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

## 相关文档

- [产品需求文档 PRD v1.1](docs/PRD.md)
- [技术架构与目录约定](docs/ARCHITECTURE.md)
- [美术风格与生产规范指南（暂定稿 v0.1）](docs/ART_STYLE_GUIDE.md)
