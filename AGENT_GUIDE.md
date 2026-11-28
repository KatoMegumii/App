# AGENT_GUIDE.md — AI 接手开发速查手册

> 本文件专为 AI 助手（Antigravity 等）在新对话中快速接手本仓库而写。下次新对话只要看到这个仓库链接，先读本文件即可 100% 掌握本地环境、构建方式、后端协议、架构与用户的全部偏好，无需重复询问。

---

## 1. 用户设备与开发工作流偏好

* **电脑环境**：Windows 11（无 Mac 电脑），用户零编程基础，代码/打包/排查全由 AI 负责。
* **测试设备**：
  * **Android 手机**：直接安装本地编译的 `qingread-android.apk`。
  * **iPhone**：通过 GitHub Actions 云端 `macos-latest` 编译未签名 `.ipa`（`qingread-ios-unsigned.ipa`），用户用 **LCSign + 个人 `.p12`/`.mobileprovision`** 自签安装。
  * **Windows 电脑（仅「轻阅读」按需手动打包）**：本机未安装 Visual Studio C++ 工具链，使用独立工作流 `.github/workflows/build-qingread-windows.yml`（**仅 `workflow_dispatch` 手动触发**，不随 `push` 自动运行）在云端 `windows-latest` 封装为单文件便携版 `qingread-windows-portable.exe`。**后续新开发的 App 默认不需要 Windows 端**，除非用户明确要求。
  * **Kindle Oasis 2 (KO2)**：不支持直装 EPUB，需导出原生 **`.mobi`**（带 `EBOK`、UTF-8 中文、封面与可点击目录）通过 USB 拷入 `documents`。
* **高效迭代闭环（务必遵守）**：
  1. 改功能 / 修 Bug ➔ **先在 Windows 本地运行 `build-apk.ps1`（约 35 秒出 APK）** 给用户装安卓机实测；
  2. 等用户确认满意后，再 `git push origin main` 同步源码并自动触发 GitHub Actions 云端编 **iOS 未签名 `.ipa`**。
* **仓库定位**：本仓库 `KatoMegumii/my-ios-app` 以后用来存放用户一个个自制的跨平台 App（每个 App 独立一个文件夹，当前第一个 App 是 `轻阅读/`）。

---

## 2. Windows 本地安卓构建环境（已全部装好）

| 组件 | 本地路径 |
| :--- | :--- |
| 项目工作区 | `C:\Users\Megumi\.gemini\antigravity\scratch\my-ios-app` |
| Flutter SDK (3.50.1 stable) | `C:\Users\Megumi\dev\flutter` |
| OpenJDK 17 | `C:\Users\Megumi\dev\jdk-17` |
| Android SDK 36 + NDK r28c | `C:\Users\Megumi\dev\android-sdk` |
| 增量编译缓存目录（纯 ASCII 路径） | `C:\Users\Megumi\dev\qingread_build` |
| 一键本地编 APK 脚本 | `powershell -ExecutionPolicy Bypass -File "C:\Users\Megumi\.gemini\antigravity\scratch\my-ios-app\build-apk.ps1"` |
| 本地 APK 输出路径（已 gitignore） | `C:\Users\Megumi\.gemini\antigravity\scratch\my-ios-app\qingread-android.apk` |

### 关键构建避坑点（已在 `build-apk.ps1` 与 `.github/workflows/build-qingread.yml` 中解决）
1. **中文目录名问题**：源码放在 `轻阅读/`，编译前必须先同步到纯 ASCII 路径（本地 `C:\Users\Megumi\dev\qingread_build`，CI `/tmp/qingread_build`），避免 Gradle/Xcode 路径编码问题。
2. **动态生成平台脚手架**：仓库不提交庞大的 `android/` 和 `ios/` 模板，构建时运行 `flutter create --platforms=android,ios --org com.katomegumii --project-name qingread .`（必须同时带 `android,ios`，否则 `dart run flutter_launcher_icons` 会报错），并删掉自动生成的 `test/`。
3. **局域网 HTTP NAS 权限**：
   * Android：`AndroidManifest.xml` 注入 `INTERNET` 权限、`android:usesCleartextTraffic="true"`、`android:label="轻阅读"`。
   * iOS：`Info.plist` 注入 `CFBundleDisplayName="轻阅读"`、`NSAppTransportSecurity`（`NSAllowsArbitraryLoads=true` + `NSAllowsLocalNetworking=true`）。
4. **`file_picker` Android SDK 36 兼容补丁**：`file_picker: ^8.1.7`（`8.3.7`）默认按 android-34 编译，需在 `android/build.gradle.kts` 的 `evaluationDependsOn(":app")` 之前插入 `subprojects { afterEvaluate { ... setCompileSdk(36) ... } }`。（注意：不要贸然升级到 `file_picker` v12/v13，因为 v12+ 破坏性移除了 `FilePickerResult` 和 `withData` 参数。）
5. **CI 触发策略**：`.github/workflows/build-qingread.yml` 在 `push` 到 `轻阅读/**` 时**默认只编 iOS `.ipa`**；手动 `workflow_dispatch` 可选 `ios` / `android` / `both`。Windows 便携版独立在 `.github/workflows/build-qingread-windows.yml` 中，**仅支持手动触发**。

---

## 3. NAS 后端协议：`autobcb/read` v3.4.1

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

## 4. 「轻阅读」代码结构与已定型的产品/UI 约束

目录：`轻阅读/`（Flutter + Material Design 3 `useMaterial3: true`，图标 `assets/icon/app_icon.png`）

| 文件 | 职责与关键设计约束 |
| :--- | :--- |
| `lib/main.dart` | 入口与底部 3 栏 MD3 `NavigationBar`：**书架 / 书源 / 我的**（已去除发现频道）。 |
| `lib/models/models.dart` | 数据模型：`ServerConfig`（单一服务器，**不要**再加内外网线路区分）、`BookItem`、`BookSourceItem`、`ChapterItem`、`BookmarkItem`、`ReplaceRuleItem`、`CustomFontItem`、`ReadingStatItem`、`ReaderSettings`（含 3×3 `tapZoneActions`）。 |
| `lib/state/app_state.dart` | 全局 `ChangeNotifier` + `SharedPreferences` 持久化 + `WsSyncService` + `FontManager` + `OfflineCacheService` + `BookExportService`。 |
| `lib/services/read_api_service.dart` | `autobcb/read` 3.4.1 `/api/5` 全量 HTTP 客户端。 |
| `lib/services/ws_sync_service.dart` | `dart:io` 原生 WebSocket 客户端，带 30s 心跳与断线重连。 |
| `lib/services/font_manager.dart` | 本地 `.ttf`/`.otf` 与网络字体下载，通过 `FontLoader` 动态注册。 |
| `lib/services/offline_cache_service.dart` | 本地磁盘缓存目录与章节正文，支持断网回退阅读。 |
| `lib/services/book_export_service.dart` | 本地缓存导出 **Kindle 原生 `.mobi`（MOBI 6 + EXTH + EBOK + 封面 + filepos 目录）**、标准 **`.epub`**、**`.txt`**。 |
| `lib/pages/bookshelf_page.dart` | 书架：**不含「全部」「未读」标签**（只显示自定义分组）；支持 2/3/4 列网格或列表、排序、置顶、本地书上传、编辑书名/作者联网搜封面、导出缓存书。 |
| `lib/pages/edit_book_info_page.dart` | 编辑书名/作者/简介/封面，支持聚合搜书源封面图与相册传图。 |
| `lib/pages/source_management_page.dart` | 书源管理：启停、置顶、单删/批删、**小圆形 `+` 号 FAB**、顶部入口进「源仓库」。 |
| `lib/pages/source_warehouse_page.dart` | 原生 MD3 源仓库浏览器（`yckceo.com`），**默认打开 `shuyuans` 书源合集页**，支持一键整包导入 NAS，可切到单个书源。 |
| `lib/pages/reader_page.dart` | 核心阅读器：视口内精确逐段分页（`TextScaler.noScaling` + `WidgetSpan` 精确 2/4 字缩进 + 1px 步进段距）、自定义字体仿粗体、**38% 高度透明背景实时预览设置面板**、3×3 九宫格点击区、4 格底部菜单（日/夜间合并在「背景/主题」内）、长按段落一键去广告、离线缓存与导出、报错页支持点击呼出菜单与一键换源。 |
| `lib/pages/settings_page.dart` | 「我的」一级页：服务器卡片（带 WebSocket 绿点状态）、**直接展示 16 周 GitHub 风格阅读热力图卡片**、二级入口「外观与主题」「净化替换规则」。 |
| `lib/pages/appearance_settings_page.dart` | 二级「外观与主题」页：深浅色 + 12 种预设 MD3 种子色 + HSL/HEX 自定义主题色与实时调色盘预览。 |
| `lib/pages/replace_rule_page.dart` | NAS 服务器净化替换规则管理。 |
| `lib/pages/reading_stats_page.dart` | 阅读统计与各书籍时长明细页。 |

---

## 5. 「TiebaPure」iOS 贴吧客户端定制归档

* **目录**：`TiebaPure/`（纯 ASCII 目录名，避免 Xcode/XcodeGen 路径编码问题）
* **上游来源**：`https://github.com/infinityf4p/TiebaPure-iOS`（基于 `v1.4.15`，commit `5a87225`，Swift 5.9 + SwiftUI + SwiftProtobuf，最低 iOS 16.4，已适配 iOS 26）
* **构建与打包（无 Mac 云端构建）**：
  * 工作流：`.github/workflows/build-tiebapure.yml`
  * 触发条件：推送 `TiebaPure/**` 或 `.github/workflows/build-tiebapure.yml` 到 `main`，或手动 `workflow_dispatch`（与「轻阅读」工作流完全隔离）。
  * 构建流程：`macos-26` runner ➔ `xcodegen generate --spec project.yml`（仓库 `.gitignore` 忽略 `*.xcodeproj`，新增/删除 Swift 文件直接改源码即可，无需手改 `.pbxproj`）➔ `sed -i '' 's/\r$//' scripts/package-unsigned-ipa.sh`（防 Windows CRLF 报错）➔ `TIEBAPURE_SKIP_XCODEGEN_CHECK=1 bash scripts/package-unsigned-ipa.sh` ➔ 上传产物 `tiebapure-ios-unsigned-ipa`。
  * 安装方式：下载 `tiebapure-ios-unsigned-ipa` 解压后，用户用 **LCSign + 个人证书**自签安装。

### 已完成的定制改动与避坑记录

| 文件 | 定制内容与关键避坑点 |
| :--- | :--- |
| `TiebaPure/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` & `AppIcon-1024-dark.png` | 1:1 复刻安卓 `zzc10086/TiebaLite` 新图标（`ic_launcher_new` 矢量几何，72/108 安全区裁剪，1024×1024 24bpp 无透明通道 PNG）：浅色为 `#5588D7` 蓝底白卡，深色为 `#1C1F26` 深灰底蓝卡。 |
| `TiebaPure/Core/UI/FloatingRefreshButton.swift` | 新增 56×56 圆形毛玻璃悬浮刷新按钮（`arrow.clockwise` 22pt，刷新中切为 `ProgressView`，兼容 iOS 16.4+）。 |
| `TiebaPure/Features/Forum/ForumThreadsView.swift` | 进吧浏览帖子页补齐 `ScrollViewReader` 回顶与 `programmaticRefreshToken`，右下角挂载 `FloatingRefreshButton`，点击一键回顶并刷新本吧帖子。 |
| `TiebaPure/App/RootView.swift` & `TiebaPure/Features/Home/HomeView.swift` | **首页刷新集成到底部「首页」Tab 按钮**（首页不放悬浮按钮）：① `HomeView` 通过 `onRootStateChange` 实时上报是否处于首页根列表，仅在「首页 Tab 且位于根列表」时图标显示 `arrow.clockwise`，进帖/进吧/搜索或切其他 Tab 立即恢复 `house`；② **iOS 18/26 避坑**：`TabSelectionObserver.Coordinator` 必须同时实现 `@available(iOS 18.0, *) tabBarController(_:shouldSelectTab:)`，否则 iOS 26 新版 `TabView` 不会触发旧版 `shouldSelect:` 导致点击首页 Tab 刷新失效。 |
| `TiebaPure/Features/Thread/ThreadDetailView.swift` | `ThreadReplyControlBar`（「全部回复 / 只看楼主」横栏）背景由 `.regularMaterial` 改为 `Color(uiColor: .systemBackground)`，修复深色模式下横栏发灰与上下纯黑背景割裂的问题；右侧排序胶囊同步改为 `.secondarySystemBackground` + `.tertiarySystemBackground`。 |
| `TiebaPure/Features/Settings/ReadingSettingsView.swift` & `TiebaPure/Domain/Models/ReadingPreferences.swift` | **自签 IPA 导入字体避坑**：① 放弃 SwiftUI `.fileImporter`（`asCopy: false` 在个人自签包下读写 iCloud / 本地文件易失效），改用 UIKit `UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)` 由系统先拷贝至沙盒临时目录；② 支持 `.ttf` / `.otf` / `.ttc`，体积上限提至 60 MB，补充 `CTFontManagerCreateFontDescriptorsFromData` 兜底解析；③ 修复 `ReaderTypographyPolicy.font` 对单字重自定义中文字体追加 `weight` 时回退系统字体的问题。 |
