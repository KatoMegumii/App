# TiebaPure — AI 开发速查手册

> 仅在修改「TiebaPure」时阅读本文件；全局设备与仓库约定见根目录 [AGENT_GUIDE.md](../AGENT_GUIDE.md)。

---

## 1. 基本信息与云端构建

* **目录**：`TiebaPure/`（纯 ASCII 目录名，避免 Xcode/XcodeGen 路径编码问题）
* **上游来源**：`https://github.com/infinityf4p/TiebaPure-iOS`（基于 `v1.4.15`，commit `5a87225`，Swift 5.9 + SwiftUI + SwiftProtobuf，最低 iOS 16.4，已适配 iOS 26）
* **构建工作流**：`.github/workflows/build-tiebapure.yml`
  * 触发条件：推送 `TiebaPure/**` 或 `.github/workflows/build-tiebapure.yml` 到 `main`，或手动 `workflow_dispatch`（与其他 App 工作流完全隔离）。
  * 构建流程：`macos-26` runner ➔ `xcodegen generate --spec project.yml`（仓库 `.gitignore` 忽略 `*.xcodeproj`，新增/删除 Swift 文件直接改源码即可，无需手改 `.pbxproj`）➔ `sed -i '' 's/\r$//' scripts/package-unsigned-ipa.sh`（防 Windows CRLF 报错）➔ `TIEBAPURE_SKIP_XCODEGEN_CHECK=1 bash scripts/package-unsigned-ipa.sh` ➔ 上传产物 `tiebapure-ios-unsigned-ipa`。
  * 安装方式：下载 `tiebapure-ios-unsigned-ipa` 解压后，用户用 **LCSign + 个人证书**自签安装。

---

## 2. 已完成的定制改动与避坑记录

| 文件 | 定制内容与关键避坑点 |
| :--- | :--- |
| `TiebaPure/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png` & `AppIcon-1024-dark.png` | 1:1 复刻安卓 `zzc10086/TiebaLite` 新图标（`ic_launcher_new` 矢量几何，72/108 安全区裁剪，1024×1024 24bpp 无透明通道 PNG）：浅色为 `#5588D7` 蓝底白卡，深色为 `#1C1F26` 深灰底蓝卡。 |
| `TiebaPure/Core/UI/FloatingRefreshButton.swift` | 新增 56×56 圆形毛玻璃悬浮刷新按钮（`arrow.clockwise` 22pt，刷新中切为 `ProgressView`，兼容 iOS 16.4+）。 |
| `TiebaPure/Features/Forum/ForumThreadsView.swift` | 进吧浏览帖子页补齐 `ScrollViewReader` 回顶与 `programmaticRefreshToken`，右下角挂载 `FloatingRefreshButton`，点击一键回顶并刷新本吧帖子。 |
| `TiebaPure/App/RootView.swift` & `TiebaPure/Features/Home/HomeView.swift` | **首页刷新集成到底部「首页」Tab 按钮**（首页不放悬浮按钮）：① `HomeView` 通过 `onRootStateChange` 实时上报是否处于首页根列表，仅在「首页 Tab 且位于根列表」时图标显示 `arrow.clockwise`，进帖/进吧/搜索或切其他 Tab 立即恢复 `house`；② **iOS 18/26 避坑**：`TabSelectionObserver.Coordinator` 必须同时实现 `@available(iOS 18.0, *) tabBarController(_:shouldSelectTab:)`，否则 iOS 26 新版 `TabView` 不会触发旧版 `shouldSelect:` 导致点击首页 Tab 刷新失效。 |
| `TiebaPure/Features/Thread/ThreadDetailView.swift` | `ThreadReplyControlBar`（「全部回复 / 只看楼主」横栏）背景由 `.regularMaterial` 改为 `Color(uiColor: .systemBackground)`，修复深色模式下横栏发灰与上下纯黑背景割裂的问题；右侧排序胶囊同步改为 `.secondarySystemBackground` + `.tertiarySystemBackground`。 |
| `TiebaPure/Features/Settings/ReadingSettingsView.swift` & `TiebaPure/Domain/Models/ReadingPreferences.swift` | **自签 IPA 导入字体避坑**：① 放弃 SwiftUI `.fileImporter`（`asCopy: false` 在个人自签包下读写 iCloud / 本地文件易失效），改用 UIKit `UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)` 由系统先拷贝至沙盒临时目录；② 支持 `.ttf` / `.otf` / `.ttc`，体积上限提至 60 MB，补充 `CTFontManagerCreateFontDescriptorsFromData` 兜底解析；③ 修复 `ReaderTypographyPolicy.font` 对单字重自定义中文字体追加 `weight` 时回退系统字体的问题。 |
