# 轻阅读（v3.0 私人书房）— AI 开发速查手册

> 仅在修改「轻阅读」Flutter 三端客户端时阅读本文件；NAS 后端与原生网页端文档见 [../轻阅读-后端与网页/AGENT_GUIDE.md](../轻阅读-后端与网页/AGENT_GUIDE.md)；全局仓库约定见 [../AGENT_GUIDE.md](../AGENT_GUIDE.md)。

---

## 1. 构建与发布流

* **Android APK & iOS 未签名 IPA**：推送 `轻阅读/**` 到 `main` 自动触发 `.github/workflows/build-qingread.yml`（**Android 仅构建 `arm64-v8a` 单架构包** `--target-platform android-arm64`；已自动排除 Windows 专用文件 `windows_title_bar.dart`、`win_window_service.dart` 及 `*.md`、`tools/**`；若仅修单端，提交信息加 `[win-only]` / `[android-only]` / `[ios-only]` 或推 `android-*` / `ios-*` 标签即可跳过无关端构建）。
* **Windows 纯净便携绿色包**：在 `.github/workflows/build-qingread-windows.yml` 中，通过推送 `win-*` 标签（如 `win-v3.0.0`）或手动 `workflow_dispatch` 触发，自动用 Pillow 生成多分辨率 `app_icon.ico`、规范化 `Runner.rc` 版本元数据、注入隐藏标题栏补丁并补齐 MSVC 运行库，直接输出绿色文件夹包 `qingread-windows-portable/`（**严禁改为未签名自定义单文件自解压 `.exe`**，见根目录 `AGENT_GUIDE.md`）。
* **本地避坑点（已在 CI 中固化）**：
  1. 源码位于中文目录 `轻阅读/`，编译前统一复制到纯 ASCII 路径（`/tmp/qingread_build` / `C:\qingread_build`）。
  2. `flutter create --platforms=android,ios --org com.katomegumii --project-name qingread .` 动态生成脚手架并删除 `test/`。
  3. `file_picker: ^8.1.7` 通过 `android/build.gradle.kts` 补丁强制 `compileSdk = 36`（勿贸然升级到破坏性变更的 v12+）。
  4. **原生可变刷新率（VRR）注入**：`.github/scripts/patch_mobile_display_rate.py` 在构建时自动修改：
     * Android `MainActivity.kt`：注册 `com.katomegumii.qingread/display_rate`，严格按当前分辨率筛选 `supportedModes`，在触摸/滑动时切最高刷（120Hz/144Hz），阅读静止 ~0.9 秒自动降档省电。
     * iOS `Info.plist` + `AppDelegate.swift`：启用 `CADisableMinimumFrameRateOnPhone = true` 解锁 ProMotion 120Hz，并通过 `CAFrameRateRange` 动态切换高低档刷新率。

---

## 2. NAS 后端协议：`autobcb/read` v3.4.4 定制版

所有接口前缀 **`/api/5`**，统一返回 `{"isSuccess": bool, "errorMsg": String, "data": Any}`。
除标准阅读/书架/书源/净化/书签/WebSocket 同步接口外，客户端已全面对接自研扩展接口：
* **NAS 本地书库（`/vol4/1000/阅读`）**：`/library/status`、`/library/list`（含 `recursive=1`）、`/library/open`（生成 `nas://<path>` 零拷贝书架记录）、`/library/upload`、`/library/mkdir`、`/library/delete`、`/library/cover`、`/library/image`、`/library/download`。
* **网文 / 在线漫画归档至 NAS**：`/archive/start`、`/archive/status`、`/archive/list`（后台打包 EPUB 3 / CBZ 存入 `/vol4/1000/阅读/归档/` 并可选无缝替换书架原书）。
* **漫画防盗链图片代理**：`/proxyImage?url=...&bookSourceUrl=...&accessToken=...`。
* **书源调试 & WebView 引擎**：`/debugSource`、`/cdpStatus`、`/debug`（WS）、`/checkdebug`（WS）。
* **云端 KV（自定义字体分片与配置同步）**：`/getitem`、`/setitem`（`qingread_custom_fonts_v1`）。

---

## 3. 代码结构与产品/UI 约束（v3.0）

图标母版：`assets/icon/app_icon.png`（磨砂玻璃书本，Android 自适应背景 `#FAF7F0`）。

| 文件 | 职责与关键设计约束 |
| :--- | :--- |
| `lib/theme/studio_theme.dart` | 核心视觉系统：`StudioPalette.fromAccent` 让**暗色与浅色背景均融入当前主题色的克制微调**（5%–12% `alphaBlend`，如午夜蓝黑/松墨黑/绯炭黑，彻底告别纯灰或单一发黄），卡片统一 `1px` 极细边框去默认 MD3 表面杂色。 |
| `lib/services/display_rate_service.dart` | 全平台智能可变刷新率（`adaptive` / `alwaysHigh` / `system`），全局触摸/滚动监听瞬时拉满高刷，进入 `ReaderPage` 静止自动降档省电。 |
| `lib/main.dart` | 响应式外壳 `HomeShell`：宽屏（`≥ 840px`，Windows/iPad）展示 228px 左侧书房边栏，窄屏（Android/iOS）展示 **3 标签底栏（书架 · 书库 · 我的）**；支持 `Ctrl+K / Cmd+K` 全局搜索。**不要在主导航放「书源」大标签**。 |
| `lib/widgets/book_cover.dart` | `2:3` 立体高清纸书封面（`FilterQuality.high` 超采样、左侧书脊折痕微光 + 底部 `2.5px` 极细进度条、**零封面角标遮挡**；另提供 `BookOriginDot` 6px 微圆点在封面下方文字行区分本地/漫画/连载）。 |
| `lib/widgets/windows_title_bar.dart` | Windows 全局无边框沉浸窗口外壳：34px 同色 Fluent 标题栏（自动随主题色与深浅模式变色、支持拖拽/双击最大化/Win11 缩放），进入 `ReaderPage` 时自动隐藏交由阅读器沉浸顶栏接管。 |
| `lib/services/cover_cache_service.dart` | 封面持久化缓存与高清引擎：自动升级常见书源缩略图 URL 为高清原图，并发探测多源候选封面真实像素分辨率与竖版比例，搜书与换封面默认自动选用最清晰封面。 |
| `lib/pages/bookshelf_page.dart` | 书架：顶部「继续阅读」精选 Hero 卡、右上角搜索入口、快速类型筛选（`全部 / 本地藏书 / 漫画 / 网文连载`）+ 自定义分组、封面墙/列表切换、长按/Windows 右键菜单含「归档为本地书存 NAS」；移出 `nas://` 书籍安全保留 NAS 原文件。 |
| `lib/pages/nas_warehouse_page.dart` | **NAS 书库**：直连 `/vol4/1000/阅读`，支持多级子文件夹导航、`全部 / 电子书 / 漫画` 筛选（点电子书或漫画自动展开子目录）、零拷贝直接阅读、多选上传 `.epub/.txt/.cbz/.zip`、新建目录与删除。 |
| `lib/pages/search_page.dart` | 双模搜索：输入即实时匹配书架 + NAS 书库（点开直读），提交后聚合并发搜索全部启用在线书源。 |
| `lib/widgets/archive_to_nas_sheet.dart` | 网文 / 在线漫画归档弹窗（EPUB / CBZ / TXT，实时进度条，完成后无缝替换书架并保留进度）。 |
| `lib/widgets/pro_manga_reader.dart` | 专业漫画阅读器：支持**条漫无缝瀑布流 / 单页翻页 / 双页跨页**、日漫右开（RTL）与左开（LTR）、封面单页对齐、双指缩放与后台预加载。 |
| `lib/pages/reader_page.dart` | 核心阅读器：自动识别漫画进入 `ProMangaReader`（在线漫图走 `/proxyImage` 代理）；小说保留全部精细排版、9 款主题+自定义色、云端自定义字体同步与仿粗、EPUB 图文放大保存、长按去广告、离线缓存与 MOBI/EPUB/TXT 导出、顶部栏一键「归档存 NAS」及可变刷新率场景联动。 |
| `lib/pages/settings_page.dart` | 「我的与书源」一级页：账号卡片、16 周阅读热力图、收纳「书源管理与在线调试」「NAS 归档任务记录」「净化替换规则」「外观与可变刷新率 (120Hz)」。 |
| `lib/pages/appearance_settings_page.dart` | 外观与显示页：顶部内置「屏幕可变刷新率」实测档位与三档切换卡 + 深浅色 + 12 预设色 + HSL/HEX 自定义种子色。 |
| `lib/pages/source_management_page.dart` & `source_debug_page.dart` & `source_check_page.dart` | 完整保留书源多选批量操作（启停/分组/置顶/导出 JSON/删除）、单源实时调试与内置 JSON 编辑器、批量测活与源仓库导入。 |
