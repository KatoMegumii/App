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

## 打包说明
* **Android APK**：Windows 本地运行 `build-apk.ps1`（约 35 秒出包），或在 GitHub Actions 手动选择 `android` / `both` / `all`。
* **iOS 未签名 IPA**：推送代码到 `main` 自动触发云端 macOS 编译，在 Actions 页面底部下载 `qingread-ios-unsigned-ipa` 解压后用 LCSign 签名安装。
* **Windows 单文件便携版 EXE**：推送代码到 `main`（或在 Actions 手动选择 `windows`）自动触发云端 Windows 编译，在 Actions 页面底部下载 `qingread-windows-portable` 解压后直接双击 `qingread-windows-portable.exe` 运行（无需安装）。
