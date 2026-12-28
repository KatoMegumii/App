# AGENT_GUIDE.md — 仓库总索引

> **AI 接手规则（节省上下文）**：本仓库存放多个独立模块，**只读取本次任务涉及的那个目录下的 `AGENT_GUIDE.md`**，不要一次性通读其他无关模块的文档或源码。

## 全局环境约定
* **电脑环境**：Windows 11（无 Mac 电脑），用户零编程基础，代码/打包/排查全由 AI 负责。
* **iOS 安装方式**：所有 iOS App 均通过 GitHub Actions 云端 `macos` 编译未签名 `.ipa`，用户用 **LCSign + 个人证书**自签安装。
* **Windows 分发防误报红线（血泪踩坑）**：在没有商业代码签名证书（Authenticode EV/OV）的前提下，**严禁将 Windows 产物封装成任何自定义 C++ 单文件自解压 `.exe`**（无论是早期的 `RCDATA + tar.exe`，还是后来重写的 `PE Overlay + Cabinet LZMS + VS_VERSION_INFO + RT_MANIFEST`，只要是未签名小体积壳 + 尾部十几 MB 高熵压缩体 + 释放并 `CreateProcessW` 拉起 `.exe`，每次新构建都会因零信誉与木马释放器结构特征被 Chrome Safe Browsing 判为高危应用直接禁止下载）。Windows 端一律分发**纯净便携绿色文件夹包**（`qingread-windows-portable/`，内含原生 Flutter `qingread.exe`、规范化的 `Runner.rc` 版本元数据、MSVC 运行库 DLL 与 `data/`），彻底杜绝浏览器误报。
* **文档/非代码提交**：仅修改文档、`zlib-mirrors.json` 或 `轻阅读-后端与网页/` 时，提交信息可加 `[skip ci]`（且移动端 CI 仅监听 `轻阅读/**`），避免触发无谓的云端客户端打包。

## 模块独立手册索引

| 模块 | 目录 | 独立开发手册 | 云端打包 / 部署方式 |
| :--- | :--- | :--- | :--- |
| 轻阅读（Flutter 三端客户端） | `轻阅读/` | [轻阅读/AGENT_GUIDE.md](./轻阅读/AGENT_GUIDE.md) | `.github/workflows/build-qingread.yml` & `build-qingread-windows.yml` |
| 轻阅读（NAS 后端 + 原生网页版） | `轻阅读-后端与网页/` | [轻阅读-后端与网页/AGENT_GUIDE.md](./轻阅读-后端与网页/AGENT_GUIDE.md) | 本地 Gradle 编译后通过 `fnos-cli` 部署至飞牛 NAS |
| TiebaPure（SwiftUI iOS 贴吧） | `TiebaPure/` | [TiebaPure/AGENT_GUIDE.md](./TiebaPure/AGENT_GUIDE.md) | `.github/workflows/build-tiebapure.yml` |
