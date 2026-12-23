package book.webBook.localBook

import book.model.Book
import book.model.BookChapter
import book.util.FileUtils
import book.util.HtmlFormatter
import book.util.MD5Utils
import me.ag2s.epublib.domain.EpubBook
import me.ag2s.epublib.domain.Resource
import me.ag2s.epublib.epub.EpubReader
import org.jsoup.Jsoup
import org.jsoup.nodes.Element
import org.jsoup.select.Elements
import org.slf4j.LoggerFactory
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.net.URLDecoder
import java.nio.charset.Charset
import java.nio.file.Paths
import java.util.*
import java.util.zip.ZipFile

private val logger = LoggerFactory.getLogger(EpubFile::class.java)

class EpubFile(var book: Book) {
    private var zipFile: ZipFile? = null

    init {
        updateCover()
    }

    fun close() {
        kotlin.runCatching {
            zipFile?.close()
        }
        zipFile = null
        epubBook = null
    }

    companion object {
        private var eFile: EpubFile? = null

        @Synchronized
        private fun getEFile(book: Book): EpubFile {
            if (eFile == null || eFile?.book?.bookUrl != book.bookUrl) {
                eFile?.close()
                eFile = EpubFile(book)
                return eFile!!
            }
            eFile?.book = book
            return eFile!!
        }

        @Synchronized
        fun evict(bookUrl: String) {
            if (eFile?.book?.bookUrl == bookUrl) {
                eFile?.close()
                eFile = null
            }
        }

        @Synchronized
        fun closeAll() {
            eFile?.close()
            eFile = null
        }

        fun getEpubAssetsRelDir(bookUrl: String, userNameSpace: String = ""): String {
            val bookHash = MD5Utils.md5Encode16(bookUrl)
            return if (userNameSpace.isBlank()) {
                "assets/epub/$bookHash"
            } else {
                "assets/$userNameSpace/epub/$bookHash"
            }
        }

        fun getCoverRelPath(bookUrl: String, userNameSpace: String = ""): String {
            val coverFile = "${MD5Utils.md5Encode16(bookUrl)}.jpg"
            return if (userNameSpace.isBlank()) {
                "assets/covers/$coverFile"
            } else {
                "assets/$userNameSpace/covers/$coverFile"
            }
        }

        @Synchronized
        fun getChapterList(book: Book): ArrayList<BookChapter> {
            if (book.tocUrl.isEmpty()) {
                book.tocUrl = "spin+toc"
            }
            val epubFile = getEFile(book)
            return when (book.tocUrl) {
                "toc" -> epubFile.getChapterList()
                "spin" -> epubFile.getChapterListBySpine()
                "spin<toc" -> epubFile.getChapterListBySpinAndToc(true)
                "spin+toc" -> epubFile.getChapterListBySpinAndToc()
                "toc+spin" -> epubFile.getChapterListByTocAndSpin()
                "toc<spin" -> epubFile.getChapterListByTocAndSpin(true)
                else -> epubFile.getChapterListBySpinAndToc()
            }
        }

        @Synchronized
        fun getContent(book: Book, chapter: BookChapter): String? {
            return getEFile(book).getContent(chapter)
        }

        @Synchronized
        fun getImage(book: Book, href: String): InputStream? {
            return getEFile(book).getImage(href)
        }

        @Synchronized
        fun upBookInfo(book: Book, onlyCover: Boolean = false) {
            if (onlyCover) {
                return getEFile(book).updateCover()
            }
            return getEFile(book).upBookInfo()
        }
    }

    private var mCharset: Charset = Charset.forName("UTF-8")
    private var epubBook: EpubBook? = null
        get() {
            if (field != null) {
                return field
            }
            field = readEpub()
            return field
        }

    private fun readEpub(): EpubBook? {
        try {
            val file = book.getLocalFile()
            if (!file.exists()) return null
            val zf = ZipFile(file)
            zipFile = zf
            return EpubReader().readEpubLazy(zf, "utf-8")
        } catch (e: Exception) {
            logger.error("读取 EPUB 失败: ${book.bookUrl}", e)
            kotlin.runCatching { zipFile?.close() }
            zipFile = null
        }
        return null
    }

    /**
     * 规范化相对路径（例如 baseHref="Text/ch01.xhtml", rawSrc="../Images/gdzz1.jpg" -> "Images/gdzz1.jpg"）
     */
    private fun normalizeRelativePath(baseHref: String, rawSrc: String): String {
        var cleanSrc = rawSrc.trim()
            .substringBefore("#")
            .substringBefore("?")
            .replace("\\", "/")
        if (cleanSrc.isEmpty()) return ""
        if (cleanSrc.startsWith("/")) {
            return cleanSrc.trimStart('/')
        }
        val cleanBase = baseHref.replace("\\", "/").substringBefore("#").substringBefore("?")
        val baseDir = if (cleanBase.contains("/")) cleanBase.substringBeforeLast("/") else ""
        val combined = if (baseDir.isNotEmpty()) "$baseDir/$cleanSrc" else cleanSrc
        val parts = ArrayDeque<String>()
        for (seg in combined.split("/")) {
            when (seg) {
                "", "." -> continue
                ".." -> if (parts.isNotEmpty()) parts.removeLast()
                else -> parts.addLast(seg)
            }
        }
        return parts.joinToString("/")
    }

    private fun urlDecodeSafe(s: String): String {
        return kotlin.runCatching { URLDecoder.decode(s, "UTF-8") }.getOrDefault(s)
    }

    private fun resolveEpubResource(baseHref: String, rawSrc: String): Resource? {
        val resources = epubBook?.resources ?: return null
        val map = resources.resourceMap
        if (map.isEmpty()) return null

        val trimmed = rawSrc.trim().substringBefore("#").substringBefore("?").replace("\\", "/")
        if (trimmed.isEmpty()) return null

        val normalized = normalizeRelativePath(baseHref, trimmed)
        val decodedNorm = urlDecodeSafe(normalized)
        val decodedRaw = urlDecodeSafe(trimmed)
        val strippedDots = trimmed.replace(Regex("^(\\.\\./|\\./|/)+"), "")
        val decodedStripped = urlDecodeSafe(strippedDots)

        val candidates = linkedSetOf(
            normalized,
            decodedNorm,
            trimmed,
            decodedRaw,
            strippedDots,
            decodedStripped
        ).filter { it.isNotEmpty() }

        for (c in candidates) {
            map[c]?.let { return it }
            resources.getByHref(c)?.let { return it }
        }

        // 大小写不敏感匹配或去前缀匹配（如 OEBPS/Images/a.jpg vs Images/a.jpg）
        val lowerCandidates = candidates.map { it.lowercase(Locale.ROOT) }.toSet()
        for ((k, v) in map) {
            val lk = k.replace("\\", "/").trimStart('/').lowercase(Locale.ROOT)
            val lkd = urlDecodeSafe(lk)
            if (lk in lowerCandidates || lkd in lowerCandidates) {
                return v
            }
        }

        // 末尾路径段匹配（例如 normalized="Images/gdzz1.jpg" 匹配 "OEBPS/Images/gdzz1.jpg"）
        for (c in lowerCandidates) {
            val suffix = "/$c"
            val hit = map.entries.firstOrNull { (k, _) ->
                val lk = k.replace("\\", "/").lowercase(Locale.ROOT)
                lk.endsWith(suffix) || urlDecodeSafe(lk).endsWith(suffix)
            }
            if (hit != null) return hit.value
        }

        // 最后按文件名唯一匹配
        val fileName = decodedNorm.substringAfterLast("/").lowercase(Locale.ROOT)
        if (fileName.isNotEmpty() && fileName.contains(".")) {
            val matches = map.entries.filter { (k, _) ->
                val bn = urlDecodeSafe(k.replace("\\", "/").substringAfterLast("/")).lowercase(Locale.ROOT)
                bn == fileName
            }
            if (matches.size == 1) {
                return matches[0].value
            }
        }
        return null
    }

    private fun detectImageExtension(href: String, data: ByteArray): String {
        if (data.size >= 4) {
            val b0 = data[0].toInt() and 0xFF
            val b1 = data[1].toInt() and 0xFF
            val b2 = data[2].toInt() and 0xFF
            val b3 = data[3].toInt() and 0xFF
            if (b0 == 0x89 && b1 == 0x50 && b2 == 0x4E && b3 == 0x47) return "png"
            if (b0 == 0xFF && b1 == 0xD8 && b2 == 0xFF) return "jpg"
            if (b0 == 0x47 && b1 == 0x49 && b2 == 0x46) return "gif"
            if (data.size >= 12 &&
                b0 == 0x52 && b1 == 0x49 && b2 == 0x46 && b3 == 0x46 &&
                data[8].toInt() == 0x57 && data[9].toInt() == 0x45 &&
                data[10].toInt() == 0x42 && data[11].toInt() == 0x50
            ) return "webp"
        }
        val ext = href.substringBefore("#").substringBefore("?").substringAfterLast(".", "").lowercase(Locale.ROOT)
        return when (ext) {
            "png", "jpg", "jpeg", "gif", "webp", "bmp", "svg" -> if (ext == "jpeg") "jpg" else ext
            else -> "jpg"
        }
    }

    private fun persistEpubImage(keyHref: String, data: ByteArray): String {
        val ext = detectImageExtension(keyHref, data)
        val imgFileName = "${MD5Utils.md5Encode16(book.bookUrl + "|" + keyHref)}.$ext"
        val relDir = getEpubAssetsRelDir(book.bookUrl, book.getUserNameSpace())
        val relPath = "$relDir/$imgFileName"
        val fullPath = Paths.get(book.workRoot(), "storage", relPath).toFile()
        if (!fullPath.exists() || fullPath.length() == 0L) {
            FileUtils.writeBytes(fullPath.absolutePath, data)
        }
        return "http//$relPath"
    }

    private fun extractAndRewriteImages(body: Element, resourceHref: String) {
        // 1. 将轻小说/Kindle EPUB 常见的 <svg><image xlink:href="..."/></svg> 或独立 <image> 转为标准 <img>
        body.select("svg").forEach { svg ->
            val images = svg.select("image")
            if (images.isNotEmpty()) {
                val replacements = StringBuilder()
                for (imgEl in images) {
                    val rawHref = imgEl.attr("xlink:href")
                        .ifBlank { imgEl.attr("href") }
                        .ifBlank { imgEl.attr("src") }
                        .trim()
                    if (rawHref.isNotEmpty()) {
                        replacements.append("<img src=\"$rawHref\"/>")
                    }
                }
                if (replacements.isNotEmpty()) {
                    svg.after(replacements.toString())
                    svg.remove()
                }
            }
        }
        body.select("image").forEach { imgEl ->
            val rawHref = imgEl.attr("xlink:href")
                .ifBlank { imgEl.attr("href") }
                .ifBlank { imgEl.attr("src") }
                .trim()
            if (rawHref.isNotEmpty()) {
                imgEl.tagName("img")
                imgEl.clearAttributes()
                imgEl.attr("src", rawHref)
            }
        }

        // 2. 提取所有 <img> 资源落盘到独立书目目录并改写 src
        body.select("img").forEach { img ->
            val rawSrc = img.attr("src").ifBlank { img.attr("data-src") }.trim()
            if (rawSrc.isEmpty()) {
                img.remove()
                return@forEach
            }
            if (rawSrc.startsWith("http://", true) ||
                rawSrc.startsWith("https://", true) ||
                rawSrc.startsWith("http//assets/", true)
            ) {
                img.clearAttributes()
                img.attr("src", rawSrc)
                return@forEach
            }
            // 处理 data:image/...;base64,... 内联图片
            if (rawSrc.startsWith("data:image/", true) && rawSrc.contains("base64,", true)) {
                kotlin.runCatching {
                    val b64 = rawSrc.substringAfter("base64,").replace(Regex("\\s+"), "")
                    val bytes = Base64.getDecoder().decode(b64)
                    val url = persistEpubImage("inline_${MD5Utils.md5Encode16(b64)}", bytes)
                    img.clearAttributes()
                    img.attr("src", url)
                }
                return@forEach
            }

            val res = resolveEpubResource(resourceHref, rawSrc)
            val data = kotlin.runCatching { res?.data }.getOrNull()
            if (res != null && data != null && data.isNotEmpty()) {
                val url = persistEpubImage(res.href ?: rawSrc, data)
                img.clearAttributes()
                img.attr("src", url)
            } else if (rawSrc.contains("cover", ignoreCase = true)) {
                val coverUrl = book.coverUrl?.trim().orEmpty()
                if (coverUrl.isNotEmpty()) {
                    val normalized = if (!coverUrl.startsWith("http", true)) {
                        "http/${coverUrl.trimStart('/')}"
                    } else coverUrl
                    img.clearAttributes()
                    img.attr("src", normalized)
                } else {
                    img.remove()
                }
            } else {
                logger.warn("EPUB 图片未找到: book=${book.bookUrl}, chapterHref=$resourceHref, src=$rawSrc")
                img.clearAttributes()
                img.attr("src", rawSrc)
            }
        }
    }

    private fun getContent(chapter: BookChapter): String? {
        val eb = epubBook ?: return null
        val contents = eb.contents ?: return null
        val currentHref = chapter.url.substringBeforeLast("#")
        val nextUrlVar = chapter.getVariable("nextUrl")?.substringBeforeLast("#").orEmpty()
        val startFragmentId = chapter.startFragmentId
        val endFragmentId = chapter.endFragmentId
        val includeNextChapterResource = !endFragmentId.isNullOrBlank()

        val elements = Elements()
        var foundFirst = false
        for (res in contents) {
            val resHref = res.href ?: continue
            if (!foundFirst) {
                if (resHref != currentHref && urlDecodeSafe(resHref) != urlDecodeSafe(currentHref)) {
                    continue
                }
                foundFirst = true
                val body = getBody(res, startFragmentId, endFragmentId, chapter.title)
                extractAndRewriteImages(body, resHref)
                elements.add(body)
                // 单文件一章（大多数 EPUB），或已经到达下一章起点时停止
                if (nextUrlVar.isBlank() || resHref == nextUrlVar) {
                    break
                }
                continue
            }
            if (resHref != nextUrlVar && urlDecodeSafe(resHref) != urlDecodeSafe(nextUrlVar)) {
                val body = getBody(res, null, null, chapter.title)
                extractAndRewriteImages(body, resHref)
                elements.add(body)
            } else {
                if (includeNextChapterResource) {
                    val body = getBody(res, null, endFragmentId, chapter.title)
                    extractAndRewriteImages(body, resHref)
                    elements.add(body)
                }
                break
            }
        }

        // 如果 contents 中没匹配到，直接按 href 从 resources 兜底读取
        if (!foundFirst) {
            val fallbackRes = eb.resources.getByHref(currentHref)
                ?: resolveEpubResource("", currentHref)
            if (fallbackRes != null) {
                val body = getBody(fallbackRes, startFragmentId, endFragmentId, chapter.title)
                extractAndRewriteImages(body, fallbackRes.href ?: currentHref)
                elements.add(body)
            }
        }

        elements.select("title").remove()
        elements.select("[style*=display:none], [style*=display: none]").remove()

        val rubyTag = Book.rubyTag
        if (book.getDelTag(rubyTag)) {
            elements.select("rp, rt").remove()
        }
        // 确保每张 <img> 独立成行，便于客户端图文混排解析
        elements.select("img").forEach { img ->
            img.before("\n")
            img.after("\n")
        }

        val html = elements.outerHtml()
        return HtmlFormatter.formatKeepImg(html)
    }

    private fun getBody(
        res: Resource,
        startFragmentId: String?,
        endFragmentId: String?,
        chapterTitle: String? = null
    ): Element {
        val rawBytes = res.data
        val body = Jsoup.parse(String(rawBytes, mCharset)).body()
        if (!startFragmentId.isNullOrBlank()) {
            body.getElementById(startFragmentId)?.previousElementSiblings()?.remove()
        }
        if (!endFragmentId.isNullOrBlank() && endFragmentId != startFragmentId) {
            body.getElementById(endFragmentId)?.run {
                nextElementSiblings().remove()
                remove()
            }
        }
        // 仅去除与章节标题完全重复的顶部 h1-h6，避免误删正文小标题
        val normalizedTitle = chapterTitle?.trim().orEmpty()
        val delH = book.getDelTag(Book.hTag)
        for (i in 1..6) {
            body.getElementsByTag("h$i").forEach { h ->
                val txt = h.text().trim()
                if (delH || (normalizedTitle.isNotEmpty() && txt == normalizedTitle)) {
                    h.remove()
                }
            }
        }
        body.select("script, style").remove()
        return body
    }

    private fun getImage(href: String): InputStream? {
        return resolveEpubResource("", href)?.inputStream
    }

    private fun upBookInfo() {
        val eb = epubBook
        if (eb == null) {
            close()
            eFile = null
            book.intro = "书籍导入异常"
        } else {
            val metadata = eb.metadata
            book.name = metadata.firstTitle ?: ""
            if (book.name.isEmpty()) {
                book.name = book.originName.substringAfterLast("/").substringAfterLast("\\").replace(".epub", "", true)
            }
            if (metadata.authors.size > 0) {
                val author = metadata.authors[0].toString().replace("^, |, $".toRegex(), "")
                book.author = author
            }
            if (metadata.descriptions.size > 0) {
                book.intro = Jsoup.parse(metadata.descriptions[0]).text()
            }
            updateCover()
        }
    }

    fun updateCover() {
        kotlin.runCatching {
            val eb = epubBook ?: return
            var coverRes: Resource? = kotlin.runCatching { eb.coverImage }.getOrNull()
            if (coverRes == null) {
                // 兜底：从 resources 中找名字含 cover 的图片
                coverRes = eb.resources?.resourceMap?.values?.firstOrNull { r ->
                    val href = (r.href ?: "").lowercase(Locale.ROOT)
                    val isImg = href.endsWith(".jpg") || href.endsWith(".jpeg") ||
                        href.endsWith(".png") || href.endsWith(".webp")
                    isImg && href.contains("cover")
                }
            }
            val data = kotlin.runCatching { coverRes?.data }.getOrNull()
            if (data == null || data.isEmpty()) return

            val relativeCoverUrl = getCoverRelPath(book.bookUrl, book.getUserNameSpace())
            book.coverUrl = "/$relativeCoverUrl"
            val coverFile = Paths.get(book.workRoot(), "storage", relativeCoverUrl).toFile()
            if (!coverFile.exists() || coverFile.length() == 0L) {
                FileUtils.writeBytes(coverFile.absolutePath, data)
            }
        }.onFailure {
            logger.warn("提取 EPUB 封面失败（已忽略，不影响正文读取）: ${book.bookUrl} - ${it.message}")
        }
    }

    fun getChapterListBySpine(): ArrayList<BookChapter> {
        val chapterList = ArrayList<BookChapter>()
        epubBook?.spine?.spineReferences?.forEachIndexed { index, spinResource ->
            val resource = spinResource.resource
            var title = resource.title
            if (title.isNullOrEmpty()) {
                try {
                    val doc = Jsoup.parse(String(resource.data, mCharset))
                    val elements = doc.getElementsByTag("title")
                    if (elements.size > 0) {
                        title = elements[0].text()
                    }
                    if (title.isNullOrBlank()) {
                        title = doc.selectFirst("h1, h2, h3")?.text()?.trim() ?: ""
                    }
                } catch (e: IOException) {
                    logger.debug("解析章节标题异常", e)
                }
            }

            val chapter = BookChapter()
            chapter.index = index
            chapter.bookUrl = book.bookUrl
            chapter.url = resource.href
            if (index == 0 && title.isNullOrBlank()) {
                chapter.title = "封面"
            } else {
                chapter.title = title?.ifBlank { "第 ${index + 1} 章" } ?: "第 ${index + 1} 章"
            }
            chapterList.add(chapter)
        }
        book.latestChapterTitle = chapterList.lastOrNull()?.title
        book.totalChapterNum = chapterList.size
        return chapterList
    }

    fun getChapterList(): ArrayList<BookChapter> {
        val chapterList = ArrayList<BookChapter>()
        epubBook?.tableOfContents?.allUniqueResources?.forEachIndexed { index, resource ->
            var title = resource.title
            if (title.isNullOrEmpty()) {
                try {
                    val doc = Jsoup.parse(String(resource.data, mCharset))
                    val elements = doc.getElementsByTag("title")
                    if (elements.size > 0) {
                        title = elements[0].text()
                    }
                } catch (e: IOException) {
                    logger.debug("解析目录标题异常", e)
                }
            }
            val chapter = BookChapter()
            chapter.index = index
            chapter.bookUrl = book.bookUrl
            chapter.url = resource.href
            if (index == 0 && title.isNullOrBlank()) {
                chapter.title = "封面"
            } else {
                chapter.title = title?.ifBlank { "第 ${index + 1} 章" } ?: "第 ${index + 1} 章"
            }
            chapterList.add(chapter)
        }
        book.latestChapterTitle = chapterList.lastOrNull()?.title
        book.totalChapterNum = chapterList.size
        return chapterList
    }

    fun getChapterListBySpinAndToc(useTocTitle: Boolean = false): ArrayList<BookChapter> {
        val tocChapterList = getChapterList()
        val spinChapterList = getChapterListBySpine()
        if (spinChapterList.isEmpty()) return tocChapterList
        if (tocChapterList.isEmpty()) return spinChapterList

        val titleMap = mutableMapOf<String, BookChapter>()
        for (c in tocChapterList) {
            titleMap[c.url] = c
        }
        for (chapter in spinChapterList) {
            val tocChapter = titleMap[chapter.url]
            if (tocChapter != null && tocChapter.title.isNotEmpty()) {
                if (useTocTitle || chapter.title.isEmpty() || chapter.title.startsWith("第 ")) {
                    chapter.title = tocChapter.title
                }
            }
        }
        book.latestChapterTitle = spinChapterList.lastOrNull()?.title
        book.totalChapterNum = spinChapterList.size
        return spinChapterList
    }

    fun getChapterListByTocAndSpin(useSpinTitle: Boolean = false): ArrayList<BookChapter> {
        val tocChapterList = getChapterList()
        val spinChapterList = getChapterListBySpine()
        if (tocChapterList.isEmpty()) return spinChapterList
        if (spinChapterList.isEmpty()) return tocChapterList

        val titleMap = mutableMapOf<String, BookChapter>()
        for (c in spinChapterList) {
            titleMap[c.url] = c
        }
        for (chapter in tocChapterList) {
            val spinChapter = titleMap[chapter.url]
            if (spinChapter != null && spinChapter.title.isNotEmpty()) {
                if (useSpinTitle || chapter.title.isEmpty()) {
                    chapter.title = spinChapter.title
                }
            }
        }
        book.latestChapterTitle = tocChapterList.lastOrNull()?.title
        book.totalChapterNum = tocChapterList.size
        return tocChapterList
    }
}
