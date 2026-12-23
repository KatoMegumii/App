# 轻阅读 — AI 开发速查手册

> 仅在修改「轻阅读」时阅读本文件；全局设备与仓库约定见根目录 [AGENT_GUIDE.md](../AGENT_GUIDE.md)。

---

## 1. Windows 本地安卓构建环境（已全部装好）

| 组件 | 本地路径 |
| :--- | :--- |
| 项目工作区 | `C:\Users\Megumi\.gemini\antigravity\scratch\my-ios-app` |
| Flutter SDK (3.50.1 stable) | `C:\Users\Megumi\dev\flutter` |
| OpenJDK 17 | `C:\Users\Megumi\dev\jdk-17` |
| Android SDK 36 + NDK r28c | `C:\Users\Megumi\dev\android-sdk` |
| 增量编译缓存目录（纯 ASCII 路径） | `C:\Users\Megumi\dev\qingread_build` |
| 一键本地编 APK 脚本 | `powershell -ExecutionPolicy Bypass -File "C:\Users\Megumi\.gemini\antigravity\scratch\my-ios-app\build-apk.ps1"` |
| 本地 APK 输出路径（已 gitignore） | `C:\Users\Megumi\.gemini\antigravity\scratch\my-ios-app\qingread-android.apk` |

### 迭代与构建闭环
1. 改功能 / 修 Bug ➔ **先在 Windows 本地运行 `build-apk.ps1`（约 35 秒出 APK）** 给用户装安卓机实测；
2. 确认满意后，再 `git push origin main` 自动触发 `.github/workflows/build-qingread.yml` 云端编 **iOS 未签名 `.ipa`**（`qingread-ios-unsigned-ipa`）；
3. Windows 便携版独立在 `.github/workflows/build-qingread-windows.yml` 中，**仅支持手动触发**（`workflow_dispatch`）；
4. **Kindle Oasis 2 (KO2)**：不支持直装 EPUB，需导出原生 **`.mobi`**（带 `EBOK`、UTF-8 中文、封面与可点击目录）通过 USB 拷入 `documents`。

### 关键构建避坑点（已在 `build-apk.ps1` 与 `.github/workflows/build-qingread.yml` 中解决）
1. **中文目录名问题**：源码放在 `轻阅读/`，编译前必须先同步到纯 ASCII 路径（本地 `C:\Users\Megumi\dev\qingread_build`，CI `/tmp/qingread_build`），避免 Gradle/Xcode 路径编码问题。
2. **动态生成平台脚手架**：仓库不提交庞大的 `android/` 和 `ios/` 模板，构建时运行 `flutter create --platforms=android,ios --org com.katomegumii --project-name qingread .`（必须同时带 `android,ios`，否则 `dart run flutter_launcher_icons` 会报错），并删掉自动生成的 `test/`。
3. **局域网 HTTP NAS 权限**：
   * Android：`AndroidManifest.xml` 注入 `INTERNET` 权限、`android:usesCleartextTraffic="true"`、`android:label="轻阅读"`。
   * iOS：`Info.plist` 注入 `CFBundleDisplayName="轻阅读"`、`NSAppTransportSecurity`（`NSAllowsArbitraryLoads=true` + `NSAllowsLocalNetworking=true`）。
4. **`file_picker` Android SDK 36 兼容补丁**：`file_picker: ^8.1.7`（`8.3.7`）默认按 android-34 编译，需在 `android/build.gradle.kts` 的 `evaluationDependsOn(":app")` 之前插入 `subprojects { afterEvaluate { ... setCompileSdk(36) ... } }`。（注意：不要贸然升级到 `file_picker` v12/v13，因为 v12+ 破坏性移除了 `FilePickerResult` 和 `withData` 参数。）

---

## 2. NAS 后端协议：`autobcb/read` v3.4.1

* 后端开源仓库：`https://github.com/autobcb/read`（固定 Tag **`3.4.1`**，切勿假设新版协议）。
* 所有接口前缀：**`/api/5`**，统一返回 `{"isSuccess": bool, "errorMsg": String, "data": Any}`。
* 已对接的核心接口（实现在 `轻阅读/lib/services/read_api_service.dart` 与 `ws_sync_service.dart`）：
  * **登录**：`POST /api/5/login` (`username`, `password`, `model`) ➔ `data.accessToken`
  * **书架与分组**：`/getBookshelf?version=3.1.0`、`/getgroup`、`/addgroup`、`/delgroup`、`/setgroup`
  * **搜书与详情**：`/searchBook`、`/getBookinfo`、`/saveBook`、`/deleteBook`、`/refreshBook`、`/saveBookInfo`
  * **阅读与同步**：`/getChapterListNew`、`/getBookContentNew`、`/fetchBookContent`、`/saveBookProgress`、`/setBookSource`
  * **云端书签**：`/getbookmark`、`/addbookmark`、`/delbookmark`
  * **本地书上传与封面**：`POST /importBookPreview`（multipart `file`，支持 `.txt`/`.epub`，后端自动分章）、`POST /uploadimage`
  * **书源管理**：`/getBookSources?isall=1`、`/saveBookSources`、`/saveBookSource`、`/stopbookSource`、`/delbookSource`、`/delbookSources`、`/topSource`
  * **净化替换规则**：`/getReplaceRulesPage` + `/getReplaceRulesNew`、`/addReplaceRule`、`/stopReplaceRules`、`/delReplaceRule`、`/saverules`、`/saverule`
  * **WebSocket 多端实时联动**：`ws(s)://<baseUrl>/api/5/ws?id=<accessToken>`（监听 `bookmd5`、`sourcemd5`、`book`、`source`、`read`、`logout`）
  * **封面代理兼容**：`resolveCoverUrl` 自动将 `baseurl/proxypng?url=...` 替换为 `<baseUrl>/proxypng?url=...`。

---

## 3. 代码结构与已定型的产品/UI 约束

目录：`轻阅读/`（Flutter + Material Design 3 `useMaterial3: true`，图标 `assets/icon/app_icon.png`）

| 文件 | 职责与关键设计约束 |
| :--- | :--- |
| `lib/main.dart` | 入口与底部 3 栏 MD3 `NavigationBar`：**书架 / 书源 / 我的**（已去除发现频道）。 |
| `lib/models/models.dart` | 数据模型：`ServerConfig`（单一服务器，**不要**再加内外网线路区分）、`BookItem`、`BookSourceItem`、`ChapterItem`、`BookmarkItem`、`ReplaceRuleItem`、`CustomFontItem`、`ReadingStatItem`、`ReaderSettings`（含 3×3 `tapZoneActions`）。 |
| `lib/state/app_state.dart` | 全局 `ChangeNotifier` + `SharedPreferences` 持久化 + `WsSyncService` + `FontManager` + `OfflineCacheService` + `BookExportService`。 |
| `lib/services/read_api_service.dart` | `autobcb/read` 3.4.1 `/api/5` 全量 HTTP 客户端。 |
| `lib/services/ws_sync_service.dart` | `dart:io` 原生 WebSocket 客户端，带 30s 心跳与断线重连。 |
| `lib/services/font_manager.dart` | 本地 `.ttf`/`.otf` 与网络字体下载，通过 `FontLoader` 动态注册，支持 NAS `/setitem` 分片多端同步。 |
| `lib/services/offline_cache_service.dart` | 本地磁盘缓存目录与章节正文，支持断网回退阅读。 |
| `lib/services/book_export_service.dart` | 本地缓存导出 **Kindle 原生 `.mobi`（MOBI 6 + EXTH + EBOK + 封面 + filepos 目录）**、标准 **`.epub`**、**`.txt`**。 |
| `lib/pages/bookshelf_page.dart` | 书架：**不含「全部」「未读」标签**（只显示自定义分组）；支持 2/3/4 列网格或列表、排序、置顶、本地书上传、编辑书名/作者联网搜封面、导出缓存书、移动端长按/Windows 右键菜单与双端清理移出书架。 |
| `lib/pages/edit_book_info_page.dart` | 编辑书名/作者/简介/封面，支持聚合搜书源封面图与相册传图。 |
| `lib/pages/source_management_page.dart` | 书源管理：启停、置顶、单删/批删、**单源调试入口**、**批量测活入口**、Windows 右键菜单、**小圆形 `+` 号 FAB**、顶部入口进「源仓库」。 |
| `lib/pages/source_debug_page.dart` | 书源实时调试与内置 JSON 编辑器：对接 `/api/5/debug` WebSocket 与 `/api/5/debugSource` HTTP（支持未保存 JSON 试跑）、显示 NAS CDP Headless WebView 状态、一键复制 AI 调试报告。 |
| `lib/pages/source_check_page.dart` | 书源批量测活：对接 `/api/5/checkdebug` WebSocket，实时显示耗时与失效原因，支持一键停用/删除失效源。 |
| `lib/pages/source_warehouse_page.dart` | 原生 MD3 源仓库浏览器（`yckceo.com`），**默认打开 `shuyuans` 书源合集页**，支持一键整包导入 NAS，可切到单个书源。 |
| `lib/pages/reader_page.dart` | 核心阅读器：图文混排逐段分页（支持 EPUB/网文 `<img>` 插图、离线图片缓存、点击全屏双指缩放保存、漫画/多图章节自动无缝瀑布流）、`TextScaler.noScaling` + `WidgetSpan` 精确 2/4 字缩进 + 1px 步进段距、自定义字体仿粗体、**38% 高度透明背景实时预览设置面板**、3×3 九宫格点击区、4 格底部菜单、长按段落一键去广告、离线缓存与带图 EPUB/MOBI 导出、报错页支持点击呼出菜单与一键换源。 |
| `lib/widgets/reader_image_block.dart` | 正文插图块组件与全屏双指缩放/保存预览页，支持深色主题柔光适配与断网本地缓存。 |
| `lib/pages/settings_page.dart` | 「我的」一级页：服务器卡片（带 WebSocket 绿点状态）、**直接展示 16 周 GitHub 风格阅读热力图卡片**、二级入口「外观与主题」「净化替换规则」。 |
| `lib/pages/appearance_settings_page.dart` | 二级「外观与主题」页：深浅色 + 12 种预设 MD3 种子色 + HSL/HEX 自定义主题色与实时调色盘预览。 |
| `lib/pages/replace_rule_page.dart` | NAS 服务器净化替换规则管理。 |
| `lib/pages/reading_stats_page.dart` | 阅读统计与各书籍时长明细页。 |
