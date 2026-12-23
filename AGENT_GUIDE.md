# AGENT_GUIDE.md — 仓库总索引

> **AI 接手规则（节省上下文）**：本仓库存放多个独立模块，**只读取本次任务涉及的那个目录下的 `AGENT_GUIDE.md`**，不要一次性通读其他无关模块的文档或源码。

## 全局环境约定
* **电脑环境**：Windows 11（无 Mac 电脑），用户零编程基础，代码/打包/排查全由 AI 负责。
* **iOS 安装方式**：所有 iOS App 均通过 GitHub Actions 云端 `macos` 编译未签名 `.ipa`，用户用 **LCSign + 个人证书**自签安装。
* **文档/非代码提交**：仅修改文档或 `轻阅读-后端与网页/` 时，提交信息可加 `[skip ci]`（且移动端 CI 仅监听 `轻阅读/**`），避免触发无谓的云端客户端打包。

## 模块独立手册索引

| 模块 | 目录 | 独立开发手册 | 云端打包 / 部署方式 |
| :--- | :--- | :--- | :--- |
| 轻阅读（Flutter 三端客户端） | `轻阅读/` | [轻阅读/AGENT_GUIDE.md](./轻阅读/AGENT_GUIDE.md) | `.github/workflows/build-qingread.yml` & `build-qingread-windows.yml` |
| 轻阅读（NAS 后端 + 原生网页版） | `轻阅读-后端与网页/` | [轻阅读-后端与网页/AGENT_GUIDE.md](./轻阅读-后端与网页/AGENT_GUIDE.md) | 本地 Gradle 编译后通过 `fnos-cli` 部署至飞牛 NAS |
| TiebaPure（SwiftUI iOS 贴吧） | `TiebaPure/` | [TiebaPure/AGENT_GUIDE.md](./TiebaPure/AGENT_GUIDE.md) | `.github/workflows/build-tiebapure.yml` |
