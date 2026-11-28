# 我的自制 App 合集

> 🤖 **AI 接手开发请先阅读**：[AGENT_GUIDE.md](./AGENT_GUIDE.md)（包含本地 Windows 构建环境、GitHub Actions 双端打包规则、NAS 3.4.1 后端接口与全部产品约定）。

本仓库用于存放个人制作的跨平台 App（Windows 本地编译 Android APK，GitHub Actions 云端免费编译 iOS 未签名 `.ipa` 供自签安装）。

## 应用列表

### 1. [轻阅读](./轻阅读)
* **风格**：Material Design 3（支持 12 种预设主题色 + HSL/HEX 自定义种子色 + 深浅色模式）
* **后端**：直连 NAS 上的 `autobcb/read` 3.4.1 Docker（`/api/5` 协议）
* **核心功能**：
  * 书架管理（封面网格 2/3/4 列、详细列表、排序、置顶、自定义分组、本地 TXT/EPUB 上传与自动分章、编辑书名/作者联网搜封面）
  * 书源管理（服务器书源启停、置顶、单删/批删、URL/本地文件/剪贴板导入）
  * Legado 风格阅读器（防截断精确分页、自定义本地/网络字体与仿粗体、1px 段距、3×3 九宫格点击区、38% 透明实时预览设置、云端书签、长按正文一键去广告）
  * 离线章节缓存 & 电子书导出（支持导出 **Kindle 原生 `.mobi`**、标准 **`.epub`** 与 **`.txt`**）
  * 「我的」首页内置近 16 周 GitHub 风格阅读热力图与阅读时长统计

### 2. [TiebaPure](./TiebaPure)
* **来源**：基于开源项目 [infinityf4p/TiebaPure-iOS](https://github.com/infinityf4p/TiebaPure-iOS)（SwiftUI 原生 iOS 贴吧客户端）自用定制
* **定制改动**：
  * 替换应用图标（浅色 + 深色模式）为安卓 TiebaLite 新图标风格
  * 进吧浏览帖子页右下角新增大号悬浮一键刷新按钮（点击回到顶部并刷新）；首页刷新集成至底部「首页」Tab 按钮（在首页时图标切换为刷新，点击即可回顶并刷新）

## 打包说明
* **Android APK（轻阅读）**：Windows 本地运行 `build-apk.ps1`（约 35 秒出包），或在 GitHub Actions 手动选择 `android` / `both`。
* **iOS 未签名 IPA（轻阅读）**：推送 `轻阅读/**` 到 `main` 自动触发云端 macOS 编译，在 Actions 页面下载 `qingread-ios-unsigned-ipa`。
* **iOS 未签名 IPA（TiebaPure）**：推送 `TiebaPure/**` 到 `main` 或手动运行 `Build TiebaPure (iOS 未签名 IPA)`，在 Actions 页面下载 `tiebapure-ios-unsigned-ipa`，解压后用个人证书 + LCSign 签名安装。
* **Windows 单文件便携版 EXE（轻阅读）**：独立工作流 `Build 轻阅读 (Windows 便携版)`（仅手动触发，不随 push 运行），在 Actions 手动点击 Run workflow 后下载 `qingread-windows-portable` 解压即可双击运行。
