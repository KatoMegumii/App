# AGENT_GUIDE.md — 仓库总索引

> **AI 接手规则（节省上下文）**：本仓库存放多个独立 App，**只读取本次任务涉及的那个 App 目录下的 `AGENT_GUIDE.md`**，不要一次性通读其他无关 App 的文档或源码。

## 全局环境约定
* **电脑环境**：Windows 11（无 Mac 电脑），用户零编程基础，代码/打包/排查全由 AI 负责。
* **iOS 安装方式**：所有 iOS App 均通过 GitHub Actions 云端 `macos` 编译未签名 `.ipa`，用户用 **LCSign + 个人证书**自签安装。
* **文档/非代码提交**：仅修改文档时提交信息加 `[skip ci]`，避免触发无谓的云端打包。

## App 独立手册索引

| App | 目录 | 独立开发手册 | 云端打包工作流 |
| :--- | :--- | :--- | :--- |
| 轻阅读（Flutter 跨平台） | `轻阅读/` | [轻阅读/AGENT_GUIDE.md](./轻阅读/AGENT_GUIDE.md) | `.github/workflows/build-qingread.yml` |
| TiebaPure（SwiftUI iOS 贴吧） | `TiebaPure/` | [TiebaPure/AGENT_GUIDE.md](./TiebaPure/AGENT_GUIDE.md) | `.github/workflows/build-tiebapure.yml` |
