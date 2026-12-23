# 轻阅读-后端与网页 — AI 开发与 NAS 运维手册

> 仅在修改「轻阅读」网页版 UI 或 NAS 后端（`autobcb/read 3.4.4` 定制版）时阅读本文件。

---

## 1. 目录结构

* `web-studio/`：全新轻量原生 Web 书房前端（零重框架，整站约 140 KB 秒开，取代了原 21MB 的旧版 Flutter Web）：
  * `studio.html` → 映射到后端 `src/main/resources/templates/qread/studio.html`
  * `style.css` / `app.js` / `reader.js` / `api.js` / `fonts.js` / `logo.png` / `apple-touch-icon.png` → 映射到 `src/main/resources/static/studio/`
  * `favicon.png` / `favicon.ico` / `flutter_service_worker.js`（旧版 SW 自注销清缓存脚本）→ 映射到 `src/main/resources/static/`
* `backend-overlay/`：基于上游 `https://github.com/autobcb/read` **Tag `3.4.4`** 定制的全部 Kotlin 增量源码（路径与上游仓库一一对应，覆盖后即可直接 `./gradlew :book:jar jar` 编译）。
* `brand/qingread-logo-master.png`：1024×1024 品牌磨砂玻璃书本 Logo 母版。

---

## 2. 飞牛 NAS（fnOS）容器架构与安全红线

> **绝对安全红线**：主容器 `/read` 的 `WorkingDir` 为根目录 `/`，其 SQLite 数据库和 `storage/` 位于容器 overlay2 内，**严禁删除或重建 `/read` 容器**！所有后端更新只替换宿主机 `/vol1/1000/Docker/qread/` 下的 JAR 并 `restart`。

| 容器名 | 镜像 | 端口 / 网络 | 宿主机挂载 | 职责 |
| :--- | :--- | :--- | :--- | :--- |
| `/read` | `docker.1ms.run/openjdk:22-rc-oracle` | `host` (`8081`，可配合反向代理 HTTPS 访问) | `/vol1/1000/Docker/qread:/app` | 轻阅读主服务（瘦身版 `read.jar` 约 5.6 MB + `libs/book-1.0-SNAPSHOT.jar`） |
| `/qread-library` | `docker.1ms.run/openjdk:22-rc-oracle` | `9223:9223/tcp`（256MB 限额） | `/vol4/1000/阅读:/library:rw`, `/vol1/1000/Docker/qread:/app:ro` | NAS 本地书库只读/读写桥接服务（`web.util.LibraryBridgeMain`），零风险让 `/read` 直连 `/vol4/1000/阅读` |
| `/qread-chrome` | `zenika/alpine-chrome:latest` | `9222:9222/tcp`（768MB 限额） | 无 | Headless Chromium CDP 引擎，支撑所有动态 JS / WebView 书源 |

* **历史备份留存**：`/vol1/1000/Docker/qread/backup/` 存有原厂 `read.jar`（3.4.4）、`book-1.0-SNAPSHOT.jar` 以及旧版 Flutter Web 备份 `legacy-web-344-backup.zip`。

---

## 3. 核心定制后端能力（`/api/5`）

1. **NAS 本地书库直连（`LibraryBridgeMain.kt` + `NasLibraryClient.kt` + `LibraryController.kt`）**：
   * 零重复拷贝直接解析 `/vol4/1000/阅读` 中的 **`.epub` / `.txt` / `.cbz` / `.zip` / 漫画图片文件夹**（支持多级子目录、自然数字排序、封面提取与流式出图）。
   * 书架引用格式 `bookUrl = "nas://<相对路径>"`、`origin = "loc_book"`；移出书架时**不会删除** `/vol4/1000/阅读` 里的源文件。
   * 路由：`/library/status`、`/library/list`（支持 `recursive=1`）、`/library/open`、`/library/upload`、`/library/mkdir`、`/library/delete`、`/library/cover`、`/library/image`、`/library/download`。
2. **漫画支持与防盗链代理（`CbzFile.kt` + `LibraryController.kt`）**：
   * 完整重构 `CbzFile`（自然排序、多话子目录分章、`ComicInfo.xml`、流式出图 `/localImage`）。
   * `/proxyImage?url=...&bookSourceUrl=...&accessToken=...`：自动携带书源 `Header` / `Referer` / `Cookie` 代理在线漫源图片，解决浏览器与客户端 403 防盗链。
3. **网文 / 在线漫画一键归档至 NAS（`ArchiveController.kt`）**：
   * `/archive/start`、`/archive/status`、`/archive/list`：后台拉取章节 + 应用净化规则 + 下载封面/插图/漫图，打包标准 **EPUB 3** 或 **CBZ** 写入 `/vol4/1000/阅读/归档/`，并可选无缝替换书架原网文且保留进度。
4. **EPUB 图文与稳定性修复**：
   * `EpubFile.kt` 完整支持相对路径插图、`<svg><image>`、Base64、`ZipFile` 句柄释放；
   * `ReadController.kt` 修复强制刷新（`type=1`）跳过净化规则和短图章不缓存问题；
   * `ReplaceRuleMapper.kt` 修复 `exclude_scope` SQL `NULL` 过滤 Bug；
   * `BigDataHelp.kt` 修复读缓存生成 0 字节空文件；
   * `BookController.kt` 删书彻底清理双端缓存/插图/书签（对 `nas://` 保护源文件）；
   * `CdpWebViewClient.kt` + `SourceDebugController.kt`（`/debugSource`、`/cdpStatus`）提供服务端无头浏览器 WebView 与一键书源调试。

---

## 4. 原生网页端特性（`web-studio/`）

* **三标签布局**：左侧边栏（移动端底栏）精简为 **「我的书架 · NAS 书库 · 设置与书源」**，首页右上角保留 `⌘K / Ctrl+K` 全局双模搜索（书架+NAS书库即时筛选 + 全网书源并发搜书）。
* **动态主题微调**：支持 6 套主题色与深浅模式，CSS `color-mix` 让暗色背景自动融入当前主题色的克制微调（午夜蓝黑 / 松墨黑 / 绯炭黑等）。
* **NAS 书库**：支持多级子文件夹导航 + `全部 / 电子书 / 漫画` 筛选 + `按目录浏览 / 展开全部子目录` + 拖拽批量上传。
* **客户端 1:1 排版与云端字体同步（`reader.js` + `fonts.js`）**：支持 9 款护眼主题 + 自定义取色、同步客户端上传到 NAS 的 gzip 分片自定义字体（IndexedDB 本地缓存）与新字体上传、字号/字重/仿粗/行距/字间距/段间距/缩进/四向边距、上下滚动 / 左右分页 / 双页纸书、页眉页脚自定义，以及专业漫画阅读器（条漫无缝瀑布流 + 日漫单/双页 RTL/LTR）。

---

## 5. 编译与部署到 NAS

```powershell
# 1. 在 read-backend 目录使用 JDK 21 编译（同步 web-studio 与 backend-overlay 后）
.\gradlew.bat :book:jar jar --no-daemon --console=plain

# 2. 通过 fnos-cli 上传（注意覆盖参数为 --overwrite replace --yes）
& "<你的 fnos-cli.ps1 路径>" --profile home file upload /vol1/1000/Docker/qread ./read.jar --overwrite replace --yes
& "<你的 fnos-cli.ps1 路径>" --profile home file upload /vol1/1000/Docker/qread/libs ./book-1.0-SNAPSHOT.jar --overwrite replace --yes

# 3. 同步重启 /qread-library 与 /read 容器（切勿删除或重建 /read）
& "<你的 fnos-cli.ps1 路径>" --profile home docker container restart <qread-library容器ID> --yes
& "<你的 fnos-cli.ps1 路径>" --profile home docker container restart <read容器ID> --yes
```
