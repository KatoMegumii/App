package web.controller.api

import book.model.BookChapter
import book.model.BookSource
import book.util.GSON
import book.util.help.CookieStore
import com.google.gson.JsonObject
import kotlinx.coroutines.runBlocking
import org.noear.solon.annotation.Controller
import org.noear.solon.annotation.Inject
import org.noear.solon.annotation.Mapping
import org.noear.solon.core.util.DataThrowable
import org.noear.solon.web.cors.annotation.CrossOrigin
import web.mapper.BooklistMapper
import web.mapper.ReplaceRuleMapper
import web.model.Booklist
import web.model.ReplaceRule
import web.model.Users
import web.response.JsonResponse
import web.response.NOT_BANK
import web.response.NO_BOOK
import web.util.NasLibraryClient
import web.util.read.BookContent
import web.util.read.getlist
import java.io.ByteArrayOutputStream
import java.net.URLEncoder
import java.nio.charset.StandardCharsets
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.zip.CRC32
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/**
 * Converts online web novels -> standard EPUB 3 (with cover, TOC, replace rules & embedded images)
 * and online manga -> standard CBZ (with chapter folders & ComicInfo.xml),
 * writing permanently to the user's NAS warehouse (/vol4/1000/阅读/归档/).
 */
@Controller
@Mapping(routepath)
@CrossOrigin(origins = "*")
open class ArchiveController : BaseController() {

    @Inject
    lateinit var booklistMapper: BooklistMapper

    @Inject
    lateinit var replaceRuleMapper: ReplaceRuleMapper

    data class ArchiveTask(
        val taskId: String,
        val userId: String,
        val bookName: String,
        val bookUrl: String,
        val format: String,
        @Volatile var status: String = "queued", // queued, fetching, packaging, saving, done, error
        @Volatile var message: String = "准备中…",
        @Volatile var current: Int = 0,
        @Volatile var total: Int = 0,
        @Volatile var savedPath: String = "",
        @Volatile var newBookUrl: String = "",
        @Volatile var error: String = "",
        val createdAt: Long = System.currentTimeMillis()
    )

    companion object {
        private val tasks = ConcurrentHashMap<String, ArchiveTask>()
        private val executor = Executors.newFixedThreadPool(2)
        private val imgTagRegex = Regex("""<img\b[^>]*\bsrc\s*=\s*["']([^"']+)["'][^>]*>""", RegexOption.IGNORE_CASE)

        private fun sanitizeFileName(name: String): String {
            return name.replace(Regex("""[\\/:*?"<>|\r\n]"""), "_").trim().ifBlank { "未命名书籍" }
        }

        private fun escapeXml(s: String): String {
            return s.replace("&", "&amp;")
                .replace("<", "&lt;")
                .replace(">", "&gt;")
                .replace("\"", "&quot;")
                .replace("'", "&apos;")
        }

        private fun extFromMime(mime: String): String {
            return when (mime.lowercase()) {
                "image/png" -> "png"
                "image/webp" -> "webp"
                "image/gif" -> "gif"
                else -> "jpg"
            }
        }
    }

    @Mapping("/archive/start")
    open fun startArchive(
        accessToken: String?,
        bookUrl: String?,
        format: String?,
        useReplaceRule: Int?,
        replaceOnShelf: Int?,
        targetDir: String?
    ) = run {
        val user = getuserbytocken(accessToken)
        if (bookUrl.isNullOrBlank()) throw DataThrowable().data(JsonResponse(false, NOT_BANK))
        val book = booklistMapper.getbook(user.id!!, bookUrl)
            ?: throw DataThrowable().data(JsonResponse(false, NO_BOOK))
        if (book.origin == "loc_book") {
            throw DataThrowable().data(JsonResponse(false, "该书已经是本地书籍"))
        }

        val resolvedFormat = when (format?.lowercase()) {
            "epub", "cbz", "txt" -> format.lowercase()
            else -> if (book.type == 2) "cbz" else "epub"
        }
        val taskId = UUID.randomUUID().toString().replace("-", "").take(16)
        val task = ArchiveTask(
            taskId = taskId,
            userId = user.id!!,
            bookName = book.name ?: "未命名",
            bookUrl = bookUrl,
            format = resolvedFormat
        )
        tasks[taskId] = task

        val dir = (targetDir?.takeIf { it.isNotBlank() } ?: "归档").replace("\\", "/").trim('/')
        val doReplaceRule = (useReplaceRule ?: if (book.useReplaceRule == false) 0 else 1) == 1
        val doReplaceShelf = (replaceOnShelf ?: 1) == 1

        executor.submit {
            runArchiveJob(task, user, accessToken!!, book, dir, doReplaceRule, doReplaceShelf)
        }
        JsonResponse(true).Data(task)
    }

    @Mapping("/archive/status")
    open fun status(accessToken: String?, taskId: String?) = run {
        val user = getuserbytocken(accessToken)
        val task = tasks[taskId.orEmpty()]
        if (task == null || task.userId != user.id) {
            throw DataThrowable().data(JsonResponse(false, "归档任务不存在"))
        }
        JsonResponse(true).Data(task)
    }

    @Mapping("/archive/list")
    open fun listTasks(accessToken: String?) = run {
        val user = getuserbytocken(accessToken)
        val list = tasks.values
            .filter { it.userId == user.id }
            .sortedByDescending { it.createdAt }
            .take(30)
        JsonResponse(true).Data(list)
    }

    private fun runArchiveJob(
        task: ArchiveTask,
        user: Users,
        accessToken: String,
        book: Booklist,
        targetDir: String,
        useReplaceRule: Boolean,
        replaceOnShelf: Boolean
    ) {
        try {
            task.status = "fetching"
            task.message = "正在获取章节目录…"
            val source = getsource(user, book.origin)

            val chapters: List<BookChapter> = runBlocking {
                val (cached, _) = ReadController.getChapterListbycache(book.bookUrl!!, user.id!!)
                if (!cached.isNullOrEmpty()) cached
                else getlist(book.bookUrl!!, source, user, accessToken).also {
                    ReadController.setChapterListbycache(book.bookUrl!!, it, user.id!!)
                }
            }
            if (chapters.isEmpty()) {
                throw IllegalStateException("目录为空，无法归档")
            }
            task.total = chapters.size

            // Collect replace rules if requested
            val rules: List<ReplaceRule> = if (useReplaceRule && !book.name.isNullOrBlank()) {
                replaceRuleMapper.getrulebybookname(user.id!!, "%${book.name}%", book.origin ?: "").filter {
                    it.scopeContent && (it.excludeScope.isNullOrBlank() ||
                        (!it.excludeScope!!.contains(book.name!!) && !it.excludeScope!!.contains(book.origin ?: "111")))
                }
            } else emptyList()

            // Source headers for downloading covers/illustrations/manga pages
            val sourceHeaders = linkedMapOf<String, String>()
            val bs = BookSource.fromJson(source.json).getOrNull()
            if (!bs?.header.isNullOrBlank()) {
                kotlin.runCatching {
                    val obj = GSON.fromJson(bs!!.header, JsonObject::class.java)
                    obj?.entrySet()?.forEach { (k, v) ->
                        if (v != null && !v.isJsonNull) sourceHeaders[k] = v.asString
                    }
                }
            }

            // Fetch all chapter contents (reusing NAS cache first!)
            val contents = ArrayList<Pair<BookChapter, String>>(chapters.size)
            for ((idx, ch) in chapters.withIndex()) {
                task.current = idx + 1
                task.message = "拉取章节 (${idx + 1}/${chapters.size})：${ch.title}"
                var text = ReadController.getBookContentbycache(book.bookUrl!!, idx, user.id!!)
                if (text.isNullOrBlank()) {
                    text = runBlocking {
                        kotlin.runCatching {
                            BookContent.getbookcontent(accessToken, user, source, book.bookUrl!!, idx, 0)
                        }.getOrDefault("")
                    }
                }
                if (rules.isNotEmpty() && text.isNotBlank()) {
                    text = applyReplaceRules(text, rules)
                }
                contents.add(ch to text)
            }

            task.status = "packaging"
            val authorPart = book.author?.takeIf { it.isNotBlank() }?.let { " - ${sanitizeFileName(it)}" }.orEmpty()
            val baseName = "${sanitizeFileName(book.name ?: "未命名")}$authorPart"
            val savedBytes: ByteArray
            val fileName: String

            when (task.format) {
                "cbz" -> {
                    task.message = "正在下载漫画页面并打包 CBZ…"
                    fileName = "$baseName.cbz"
                    savedBytes = buildCbzBytes(task, book, user, contents, sourceHeaders)
                }
                "txt" -> {
                    task.message = "正在生成 TXT 文件…"
                    fileName = "$baseName.txt"
                    savedBytes = buildTxtBytes(book, contents)
                }
                else -> {
                    task.message = "正在打包标准 EPUB 电子书…"
                    fileName = "$baseName.epub"
                    savedBytes = buildEpubBytes(task, book, user, contents, sourceHeaders)
                }
            }

            task.status = "saving"
            val relPath = if (targetDir.isBlank()) fileName else "$targetDir/$fileName"
            task.message = "正在写入 NAS 仓库 /vol4/1000/阅读/$relPath …"
            val uploadRes = NasLibraryClient.upload(relPath, savedBytes)
            val finalPath = (uploadRes["path"] as? String) ?: relPath
            val newBookUrl = "nas://$finalPath"
            val encPath = URLEncoder.encode(finalPath, "UTF-8")

            if (replaceOnShelf) {
                task.message = "正在无缝切换书架书籍并保留阅读进度…"
                val latestChapters = kotlin.runCatching { NasLibraryClient.getChapters(finalPath) }.getOrDefault(emptyList())
                val fresh = booklistMapper.getbook(user.id!!, book.bookUrl!!)
                if (fresh != null) {
                    // Remove any duplicate nas:// entry first
                    booklistMapper.getbook(user.id!!, newBookUrl)?.let { dup ->
                        if (dup.id != fresh.id) booklistMapper.deleteById(dup.id!!)
                    }
                    fresh.bookUrl = newBookUrl
                    fresh.tocUrl = ""
                    fresh.origin = "loc_book"
                    fresh.originName = when (task.format) {
                        "cbz" -> "NAS · CBZ"
                        "txt" -> "NAS · TXT"
                        else -> "NAS · EPUB"
                    }
                    fresh.type = if (task.format == "cbz") 2 else 0
                    if (task.format != "txt") {
                        fresh.coverUrl = "/api/5/library/cover?path=$encPath"
                        fresh.customCoverUrl = ""
                    }
                    if (latestChapters.isNotEmpty()) {
                        fresh.totalChapterNum = latestChapters.size
                        fresh.latestChapterTitle = latestChapters.last().title
                    }
                    booklistMapper.updateById(fresh)
                    web.notification.Book.sendNotification(user)
                }
            }

            task.savedPath = finalPath
            task.newBookUrl = newBookUrl
            task.status = "done"
            task.message = "已成功归档至 NAS：/vol4/1000/阅读/$finalPath"
        } catch (e: Exception) {
            e.printStackTrace()
            task.status = "error"
            task.error = e.message ?: e.javaClass.simpleName
            task.message = "归档失败：${task.error}"
        }
    }

    private fun applyReplaceRules(input: String, rules: List<ReplaceRule>): String {
        var res = input
        for (r in rules) {
            if (r.pattern.isEmpty()) continue
            kotlin.runCatching {
                res = if (r.isRegex) Regex(r.pattern).replace(res, r.replacement) else res.replace(r.pattern, r.replacement)
            }
        }
        return res
    }

    private fun buildTxtBytes(book: Booklist, contents: List<Pair<BookChapter, String>>): ByteArray {
        val sb = StringBuilder()
        sb.append(book.name.orEmpty()).append("\n")
        if (!book.author.isNullOrBlank()) sb.append("作者：").append(book.author).append("\n")
        if (!book.intro.isNullOrBlank()) sb.append("\n").append(book.intro).append("\n")
        sb.append("\n========================================\n\n")
        for ((ch, text) in contents) {
            sb.append(ch.title).append("\n\n")
            sb.append(imgTagRegex.replace(text, "").trim()).append("\n\n\n")
        }
        return sb.toString().toByteArray(StandardCharsets.UTF_8)
    }

    private fun buildCbzBytes(
        task: ArchiveTask,
        book: Booklist,
        user: Users,
        contents: List<Pair<BookChapter, String>>,
        sourceHeaders: Map<String, String>
    ): ByteArray {
        val baos = ByteArrayOutputStream()
        ZipOutputStream(baos).use { zos ->
            // Write ComicInfo.xml
            val comicInfo = """<?xml version="1.0" encoding="utf-8"?>
<ComicInfo>
  <Title>${escapeXml(book.name.orEmpty())}</Title>
  <Writer>${escapeXml(book.author.orEmpty())}</Writer>
  <Summary>${escapeXml(book.intro.orEmpty())}</Summary>
  <Manga>Yes</Manga>
</ComicInfo>"""
            zos.putNextEntry(ZipEntry("ComicInfo.xml"))
            zos.write(comicInfo.toByteArray(StandardCharsets.UTF_8))
            zos.closeEntry()

            for ((cIdx, pair) in contents.withIndex()) {
                val (ch, text) = pair
                task.message = "下载漫画图片 (${cIdx + 1}/${contents.size})：${ch.title}"
                val folderName = "%04d_%s".format(cIdx + 1, sanitizeFileName(ch.title).take(40))
                val urls = imgTagRegex.findAll(text).map { it.groupValues[1].trim() }.filter { it.isNotBlank() }.toList()
                urls.forEachIndexed { pIdx, imgUrl ->
                    val headers = sourceHeaders.toMutableMap()
                    val cookie = CookieStore(user.id!!).getCookie(imgUrl)
                    if (cookie.isNotBlank()) headers["Cookie"] = cookie
                    val fetched = LibraryController.fetchRemoteImage(imgUrl, headers, book.origin)
                    if (fetched != null) {
                        val ext = extFromMime(fetched.first)
                        zos.putNextEntry(ZipEntry("$folderName/%04d.$ext".format(pIdx + 1)))
                        zos.write(fetched.second)
                        zos.closeEntry()
                    }
                }
            }
        }
        return baos.toByteArray()
    }

    private fun buildEpubBytes(
        task: ArchiveTask,
        book: Booklist,
        user: Users,
        contents: List<Pair<BookChapter, String>>,
        sourceHeaders: Map<String, String>
    ): ByteArray {
        val baos = ByteArrayOutputStream()
        val bookId = "urn:uuid:${UUID.randomUUID()}"
        val title = book.name.orEmpty().ifBlank { "未命名书籍" }
        val author = book.author.orEmpty().ifBlank { "佚名" }
        val intro = book.intro.orEmpty()

        val embeddedImages = linkedMapOf<String, Triple<String, String, ByteArray>>() // rawUrl -> (fileName, mime, bytes)
        var coverMeta: Triple<String, String, ByteArray>? = null

        // Download cover if available
        val rawCover = book.customCoverUrl?.takeIf { it.isNotBlank() } ?: book.coverUrl
        if (!rawCover.isNullOrBlank() && rawCover.startsWith("http", true)) {
            val fetched = LibraryController.fetchRemoteImage(rawCover, sourceHeaders, book.origin)
            if (fetched != null) {
                val ext = extFromMime(fetched.first)
                coverMeta = Triple("images/cover.$ext", fetched.first, fetched.second)
            }
        }

        ZipOutputStream(baos).use { zos ->
            // 1. mimetype MUST be first & STORED uncompressed per EPUB spec
            val mimeBytes = "application/epub+zip".toByteArray(StandardCharsets.US_ASCII)
            val mimeEntry = ZipEntry("mimetype").apply {
                method = ZipEntry.STORED
                size = mimeBytes.size.toLong()
                compressedSize = mimeBytes.size.toLong()
                val crc = CRC32()
                crc.update(mimeBytes)
                this.crc = crc.value
            }
            zos.putNextEntry(mimeEntry)
            zos.write(mimeBytes)
            zos.closeEntry()

            // 2. META-INF/container.xml
            val containerXml = """<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>"""
            zos.putNextEntry(ZipEntry("META-INF/container.xml"))
            zos.write(containerXml.toByteArray(StandardCharsets.UTF_8))
            zos.closeEntry()

            // 3. CSS
            val css = """body { font-family: serif; line-height: 1.8; margin: 1.2em; color: #1c1917; }
h1 { font-size: 1.35em; margin: 1em 0 1.2em; font-weight: 600; }
p { text-indent: 2em; margin: 0.6em 0; }
img { max-width: 100%; height: auto; display: block; margin: 1em auto; }"""
            zos.putNextEntry(ZipEntry("OEBPS/styles.css"))
            zos.write(css.toByteArray(StandardCharsets.UTF_8))
            zos.closeEntry()

            // 4. Write cover image if fetched
            if (coverMeta != null) {
                zos.putNextEntry(ZipEntry("OEBPS/${coverMeta.first}"))
                zos.write(coverMeta.third)
                zos.closeEntry()
            }

            // 5. Chapters XHTML (+ inline image embedding)
            val chapterFiles = mutableListOf<Triple<String, String, String>>() // id, href, title
            var imgCounter = 0

            for ((idx, pair) in contents.withIndex()) {
                val (ch, rawText) = pair
                val chId = "ch_${idx + 1}"
                val chHref = "text/ch_%04d.xhtml".format(idx + 1)
                chapterFiles.add(Triple(chId, chHref, ch.title))

                val bodyHtml = StringBuilder()
                bodyHtml.append("<h1>").append(escapeXml(ch.title)).append("</h1>\n")

                for (line in rawText.lines()) {
                    val trimmed = line.trim()
                    if (trimmed.isEmpty()) continue
                    val match = imgTagRegex.find(trimmed)
                    if (match != null) {
                        val imgUrl = match.groupValues[1].trim()
                        val embedded = embeddedImages.getOrPut(imgUrl) {
                            val headers = sourceHeaders.toMutableMap()
                            val cookie = CookieStore(user.id!!).getCookie(imgUrl)
                            if (cookie.isNotBlank()) headers["Cookie"] = cookie
                            val fetched = LibraryController.fetchRemoteImage(imgUrl, headers, book.origin)
                            if (fetched != null) {
                                imgCounter++
                                val ext = extFromMime(fetched.first)
                                Triple("images/img_%05d.$ext".format(imgCounter), fetched.first, fetched.second)
                            } else {
                                Triple("", "", ByteArray(0))
                            }
                        }
                        if (embedded.first.isNotEmpty()) {
                            bodyHtml.append("""<p style="text-indent:0;text-align:center;"><img src="../${embedded.first}" alt=""/></p>""").append("\n")
                        }
                    } else {
                        bodyHtml.append("<p>").append(escapeXml(trimmed)).append("</p>\n")
                    }
                }

                val xhtml = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="zh-CN">
<head>
  <meta charset="UTF-8"/>
  <title>${escapeXml(ch.title)}</title>
  <link rel="stylesheet" type="text/css" href="../styles.css"/>
</head>
<body>
$bodyHtml
</body>
</html>"""
                zos.putNextEntry(ZipEntry("OEBPS/$chHref"))
                zos.write(xhtml.toByteArray(StandardCharsets.UTF_8))
                zos.closeEntry()
            }

            // Write embedded chapter images
            for ((_, imgTriple) in embeddedImages) {
                if (imgTriple.first.isNotEmpty()) {
                    zos.putNextEntry(ZipEntry("OEBPS/${imgTriple.first}"))
                    zos.write(imgTriple.third)
                    zos.closeEntry()
                }
            }

            // 6. nav.xhtml (EPUB 3 TOC)
            val navItems = chapterFiles.joinToString("\n") { (_, href, chTitle) ->
                """      <li><a href="$href">${escapeXml(chTitle)}</a></li>"""
            }
            val navXhtml = """<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE html>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="zh-CN">
<head><meta charset="UTF-8"/><title>目录</title></head>
<body>
  <nav epub:type="toc" id="toc">
    <h1>目录</h1>
    <ol>
$navItems
    </ol>
  </nav>
</body>
</html>"""
            zos.putNextEntry(ZipEntry("OEBPS/nav.xhtml"))
            zos.write(navXhtml.toByteArray(StandardCharsets.UTF_8))
            zos.closeEntry()

            // 7. toc.ncx (EPUB 2 compatibility)
            val navPoints = chapterFiles.mapIndexed { idx, (_, href, chTitle) ->
                """    <navPoint id="np_${idx + 1}" playOrder="${idx + 1}">
      <navLabel><text>${escapeXml(chTitle)}</text></navLabel>
      <content src="$href"/>
    </navPoint>"""
            }.joinToString("\n")
            val ncx = """<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head><meta name="dtb:uid" content="$bookId"/></head>
  <docTitle><text>${escapeXml(title)}</text></docTitle>
  <navMap>
$navPoints
  </navMap>
</ncx>"""
            zos.putNextEntry(ZipEntry("OEBPS/toc.ncx"))
            zos.write(ncx.toByteArray(StandardCharsets.UTF_8))
            zos.closeEntry()

            // 8. content.opf
            val manifestSb = StringBuilder()
            manifestSb.append("""    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>""").append("\n")
            manifestSb.append("""    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>""").append("\n")
            manifestSb.append("""    <item id="css" href="styles.css" media-type="text/css"/>""").append("\n")
            if (coverMeta != null) {
                manifestSb.append("""    <item id="cover-image" href="${coverMeta.first}" media-type="${coverMeta.second}" properties="cover-image"/>""").append("\n")
            }
            var mImgIdx = 0
            for ((_, imgTriple) in embeddedImages) {
                if (imgTriple.first.isNotEmpty()) {
                    mImgIdx++
                    manifestSb.append("""    <item id="img_$mImgIdx" href="${imgTriple.first}" media-type="${imgTriple.second}"/>""").append("\n")
                }
            }
            for ((chId, chHref, _) in chapterFiles) {
                manifestSb.append("""    <item id="$chId" href="$chHref" media-type="application/xhtml+xml"/>""").append("\n")
            }
            val spineSb = chapterFiles.joinToString("\n") { (chId, _, _) ->
                """    <itemref idref="$chId"/>"""
            }
            val opf = """<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="BookId">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="BookId">$bookId</dc:identifier>
    <dc:title>${escapeXml(title)}</dc:title>
    <dc:creator>${escapeXml(author)}</dc:creator>
    <dc:description>${escapeXml(intro)}</dc:description>
    <dc:language>zh-CN</dc:language>
    ${if (coverMeta != null) """<meta name="cover" content="cover-image"/>""" else ""}
  </metadata>
  <manifest>
$manifestSb
  </manifest>
  <spine toc="ncx">
$spineSb
  </spine>
</package>"""
            zos.putNextEntry(ZipEntry("OEBPS/content.opf"))
            zos.write(opf.toByteArray(StandardCharsets.UTF_8))
            zos.closeEntry()
        }
        return baos.toByteArray()
    }
}
