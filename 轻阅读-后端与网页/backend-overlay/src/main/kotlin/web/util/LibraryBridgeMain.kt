package web.util

import book.model.BookChapter
import book.webBook.localBook.CbzFile
import com.google.gson.Gson
import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import org.jsoup.Jsoup
import org.jsoup.parser.Parser
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.net.InetSocketAddress
import java.net.URLDecoder
import java.net.URLEncoder
import java.nio.charset.Charset
import java.nio.charset.StandardCharsets
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.regex.Pattern
import java.util.zip.ZipEntry
import java.util.zip.ZipFile

/**
 * Lightweight NAS local book & manga warehouse engine + loopback HTTP bridge.
 *
 * Can run either:
 * 1. Standalone inside /qread-library sidecar mounted at /vol4/1000/阅读:/library (bound to 127.0.0.1:9223)
 * 2. Directly in-process if /library is bind-mounted into /read.
 */
object NasFsEngine {
    const val BRIDGE_TOKEN = "qread-local-bridge-v1"
    private val gson = Gson()
    private val supportedBookExts = setOf("epub", "txt", "cbz", "zip")

    private val chapterPatterns = listOf(
        Pattern.compile("^\\s*(?:第[零一二三四五六七八九十百千万两0-9]{1,8}[章节回卷集部篇话].{0,50})$"),
        Pattern.compile("^\\s*(?:Chapter|CHAPTER|Ch\\.|Episode|Vol\\.|Volume)\\s*[0-9IVX]+.{0,60}$", Pattern.CASE_INSENSITIVE),
        Pattern.compile("^\\s*(?:序章|楔子|引子|前言|后记|尾声|番外.{0,30})$")
    )

    data class MetaCache(
        val mtime: Long,
        val size: Long,
        val title: String,
        val author: String,
        val intro: String,
        val format: String,
        val isManga: Boolean,
        val hasCover: Boolean
    )

    private val metaCache = ConcurrentHashMap<String, MetaCache>()
    private val txtChaptersCache = ConcurrentHashMap<String, Pair<Long, List<TxtChapterRange>>>()

    data class TxtChapterRange(
        val index: Int,
        val title: String,
        val startChar: Int,
        val endChar: Int
    )

    fun resolveSafe(rootDir: File, relPath: String?): File {
        val rootCanonical = rootDir.canonicalFile
        val cleaned = (relPath ?: "")
            .replace("\\", "/")
            .trim()
            .trimStart('/')
        if (cleaned.isEmpty()) return rootCanonical
        if (cleaned.split("/").any { it == ".." }) {
            throw SecurityException("Invalid path")
        }
        val target = File(rootCanonical, cleaned).canonicalFile
        if (target != rootCanonical && !target.path.startsWith(rootCanonical.path + File.separator)) {
            throw SecurityException("Path escapes library root")
        }
        return target
    }

    fun relativePath(rootDir: File, file: File): String {
        val rootPath = rootDir.canonicalFile.path
        val targetPath = file.canonicalFile.path
        if (targetPath == rootPath) return ""
        return targetPath.removePrefix(rootPath).replace("\\", "/").trimStart('/')
    }

    fun guessMime(name: String): String {
        return when (name.substringAfterLast('.', "").lowercase()) {
            "jpg", "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            "gif" -> "image/gif"
            "webp" -> "image/webp"
            "bmp" -> "image/bmp"
            "svg" -> "image/svg+xml"
            "avif" -> "image/avif"
            "epub" -> "application/epub+zip"
            "cbz", "zip" -> "application/zip"
            "txt" -> "text/plain; charset=utf-8"
            else -> "application/octet-stream"
        }
    }

    private fun isVisibleEntry(file: File): Boolean {
        val name = file.name
        if (name.startsWith(".") || name.startsWith("@eaDir") || name == "#recycle" || name == "__MACOSX") return false
        return true
    }

    private fun countDirectImages(dir: File): Int {
        return dir.listFiles()?.count { it.isFile && isVisibleEntry(it) && CbzFile.isImageName(it.name) } ?: 0
    }

    private fun countSubMangaChapters(dir: File): Int {
        return dir.listFiles()?.count { sub ->
            sub.isDirectory && isVisibleEntry(sub) && countDirectImages(sub) > 0
        } ?: 0
    }

    private fun countDirectBooks(dir: File): Int {
        return dir.listFiles()?.count { f ->
            f.isFile && isVisibleEntry(f) && f.extension.lowercase() in supportedBookExts
        } ?: 0
    }

    private fun isMangaDirectory(dir: File): Boolean {
        if (!dir.isDirectory) return false
        val directImgs = countDirectImages(dir)
        if (directImgs > 0) return true
        val subManga = countSubMangaChapters(dir)
        val directBooks = countDirectBooks(dir)
        return subManga > 0 && directBooks == 0
    }

    fun listDirectory(rootDir: File, relPath: String?, query: String?, recursive: Boolean): Map<String, Any> {
        if (!rootDir.exists()) rootDir.mkdirs()
        val dir = resolveSafe(rootDir, relPath)
        if (!dir.exists() || !dir.isDirectory) {
            throw IllegalArgumentException("目录不存在: ${relPath ?: "/"}")
        }
        val q = query?.trim()?.lowercase().orEmpty()
        val items = mutableListOf<Map<String, Any?>>()

        if (recursive || q.isNotEmpty()) {
            collectRecursive(rootDir, dir, q, items, 0)
        } else {
            val children = dir.listFiles()?.filter { isVisibleEntry(it) } ?: emptyList()
            val dirs = children.filter { it.isDirectory }.sortedWith { a, b -> CbzFile.compareNatural(a.name, b.name) }
            val files = children.filter { it.isFile && it.extension.lowercase() in supportedBookExts }
                .sortedWith { a, b -> CbzFile.compareNatural(a.name, b.name) }

            for (d in dirs) {
                val rPath = relativePath(rootDir, d)
                val directImgs = countDirectImages(d)
                val subManga = countSubMangaChapters(d)
                val directBooks = countDirectBooks(d)
                val subDirs = d.listFiles()?.count { it.isDirectory && isVisibleEntry(it) } ?: 0
                val isMangaDir = directImgs > 0 || (subManga > 0 && directBooks == 0)
                items.add(
                    mapOf(
                        "name" to d.name,
                        "path" to rPath,
                        "isDir" to true,
                        "format" to if (isMangaDir) "manga_dir" else "dir",
                        "isManga" to isMangaDir,
                        "title" to d.name,
                        "author" to "",
                        "size" to 0L,
                        "mtime" to d.lastModified(),
                        "directImageCount" to directImgs,
                        "subMangaChapters" to subManga,
                        "childCount" to (directBooks + subDirs + directImgs),
                        "hasCover" to isMangaDir
                    )
                )
            }
            for (f in files) {
                items.add(buildFileItem(rootDir, f))
            }
        }

        val currentRel = relativePath(rootDir, dir)
        val selfIsManga = currentRel.isNotEmpty() && isMangaDirectory(dir)
        return mapOf(
            "path" to currentRel,
            "selfIsManga" to selfIsManga,
            "total" to items.size,
            "items" to items
        )
    }

    private fun collectRecursive(
        rootDir: File,
        dir: File,
        q: String,
        out: MutableList<Map<String, Any?>>,
        depth: Int
    ) {
        if (depth > 8 || out.size >= 500) return
        val children = dir.listFiles()?.filter { isVisibleEntry(it) } ?: return
        for (c in children.sortedWith { a, b -> CbzFile.compareNatural(a.name, b.name) }) {
            if (out.size >= 500) return
            if (c.isDirectory) {
                val rPath = relativePath(rootDir, c)
                val directImgs = countDirectImages(c)
                val subManga = countSubMangaChapters(c)
                val directBooks = countDirectBooks(c)
                val isMangaDir = directImgs > 0 || (subManga > 0 && directBooks == 0)
                if (isMangaDir) {
                    if (q.isEmpty() || c.name.lowercase().contains(q) || rPath.lowercase().contains(q)) {
                        out.add(
                            mapOf(
                                "name" to c.name,
                                "path" to rPath,
                                "isDir" to true,
                                "format" to "manga_dir",
                                "isManga" to true,
                                "title" to c.name,
                                "author" to "",
                                "size" to 0L,
                                "mtime" to c.lastModified(),
                                "directImageCount" to directImgs,
                                "subMangaChapters" to subManga,
                                "hasCover" to true
                            )
                        )
                    }
                    // Don't descend into leaf image chapter folders when listing whole manga series
                    if (directImgs > 0 && subManga == 0) continue
                }
                collectRecursive(rootDir, c, q, out, depth + 1)
            } else if (c.isFile && c.extension.lowercase() in supportedBookExts) {
                val item = buildFileItem(rootDir, c)
                if (q.isEmpty() ||
                    (item["title"] as? String).orEmpty().lowercase().contains(q) ||
                    (item["author"] as? String).orEmpty().lowercase().contains(q) ||
                    c.name.lowercase().contains(q)
                ) {
                    out.add(item)
                }
            }
        }
    }

    private fun buildFileItem(rootDir: File, f: File): Map<String, Any?> {
        val rPath = relativePath(rootDir, f)
        val meta = extractMetadata(rootDir, f)
        return mapOf(
            "name" to f.name,
            "path" to rPath,
            "isDir" to false,
            "format" to meta.format,
            "isManga" to meta.isManga,
            "title" to meta.title,
            "author" to meta.author,
            "intro" to meta.intro,
            "size" to f.length(),
            "mtime" to f.lastModified(),
            "hasCover" to meta.hasCover
        )
    }

    fun extractMetadata(rootDir: File, target: File): MetaCache {
        val rPath = relativePath(rootDir, target)
        val cached = metaCache[rPath]
        if (cached != null && cached.mtime == target.lastModified() && cached.size == target.length()) {
            return cached
        }
        val meta = if (target.isDirectory) {
            MetaCache(
                mtime = target.lastModified(),
                size = 0L,
                title = target.name,
                author = "",
                intro = "NAS 本地漫画目录",
                format = "manga_dir",
                isManga = true,
                hasCover = true
            )
        } else {
            val ext = target.extension.lowercase()
            val (fallbackTitle, fallbackAuthor) = parseNameAuthor(target.nameWithoutExtension)
            when (ext) {
                "epub" -> parseEpubMeta(target, fallbackTitle, fallbackAuthor)
                "cbz", "zip" -> parseCbzMeta(target, fallbackTitle, fallbackAuthor)
                else -> MetaCache(
                    mtime = target.lastModified(),
                    size = target.length(),
                    title = fallbackTitle,
                    author = fallbackAuthor,
                    intro = "",
                    format = ext,
                    isManga = false,
                    hasCover = false
                )
            }
        }
        metaCache[rPath] = meta
        return meta
    }

    private fun parseNameAuthor(stem: String): Pair<String, String> {
        val clean = stem.trim()
        val sepMatch = Regex("^(.+?)\\s*[-—–_]\\s*(.+?)$").find(clean)
        if (sepMatch != null) {
            val left = sepMatch.groupValues[1].trim()
            val right = sepMatch.groupValues[2].trim()
            if (left.isNotEmpty() && right.isNotEmpty() && right.length <= 24) {
                return left to right
            }
        }
        val byMatch = Regex("^(.+?)\\s+(?:作者[:：]|by\\s+)(.+)$", RegexOption.IGNORE_CASE).find(clean)
        if (byMatch != null) {
            return byMatch.groupValues[1].trim() to byMatch.groupValues[2].trim()
        }
        val bracketMatch = Regex("《([^《》]+)》").find(clean)
        if (bracketMatch != null) {
            val title = bracketMatch.groupValues[1].trim()
            val rest = clean.replace(bracketMatch.value, "").replace(Regex("作者[:：]?"), "").trim()
            return title to rest
        }
        return clean to ""
    }

    private fun findOpfPath(zf: ZipFile): String? {
        val container = zf.getEntry("META-INF/container.xml")
        if (container != null) {
            kotlin.runCatching {
                val doc = Jsoup.parse(zf.getInputStream(container).readBytes().toString(StandardCharsets.UTF_8), "", Parser.xmlParser())
                val fullPath = doc.selectFirst("rootfile")?.attr("full-path")
                if (!fullPath.isNullOrBlank()) return fullPath.trimStart('/')
            }
        }
        val entries = zf.entries()
        while (entries.hasMoreElements()) {
            val e = entries.nextElement()
            if (!e.isDirectory && e.name.endsWith(".opf", true)) return e.name
        }
        return null
    }

    private fun resolveZipPath(baseDir: String, href: String): String {
        val cleanHref = URLDecoder.decode(href.substringBefore('#').substringBefore('?'), "UTF-8").replace("\\", "/")
        if (cleanHref.startsWith("/")) return cleanHref.trimStart('/')
        val combined = if (baseDir.isBlank()) cleanHref else "$baseDir/$cleanHref"
        val parts = ArrayDeque<String>()
        for (p in combined.split("/")) {
            when (p) {
                "", "." -> {}
                ".." -> if (parts.isNotEmpty()) parts.removeLast()
                else -> parts.addLast(p)
            }
        }
        return parts.joinToString("/")
    }

    private fun findZipEntryInsensitive(zf: ZipFile, path: String): ZipEntry? {
        zf.getEntry(path)?.let { return it }
        val lower = path.lowercase()
        val entries = zf.entries()
        while (entries.hasMoreElements()) {
            val e = entries.nextElement()
            if (!e.isDirectory && e.name.replace("\\", "/").trimStart('/').lowercase() == lower) {
                return e
            }
        }
        return null
    }

    private fun parseEpubMeta(file: File, fallbackTitle: String, fallbackAuthor: String): MetaCache {
        var title = fallbackTitle
        var author = fallbackAuthor
        var intro = ""
        var hasCover = false
        kotlin.runCatching {
            CbzFile.openZipSafe(file).use { zf ->
                val opfPath = findOpfPath(zf) ?: return@use
                val opfEntry = findZipEntryInsensitive(zf, opfPath) ?: return@use
                val doc = Jsoup.parse(zf.getInputStream(opfEntry).readBytes().toString(StandardCharsets.UTF_8), "", Parser.xmlParser())
                doc.selectFirst("dc\\:title, title")?.text()?.trim()?.takeIf { it.isNotBlank() }?.let { title = it }
                doc.selectFirst("dc\\:creator, creator")?.text()?.trim()?.takeIf { it.isNotBlank() }?.let { author = it }
                doc.selectFirst("dc\\:description, description")?.text()?.trim()?.takeIf { it.isNotBlank() }?.let { intro = it }
                hasCover = findEpubCoverEntry(zf, opfPath, doc) != null
            }
        }
        return MetaCache(
            mtime = file.lastModified(),
            size = file.length(),
            title = title,
            author = author,
            intro = intro,
            format = "epub",
            isManga = false,
            hasCover = hasCover
        )
    }

    private fun findEpubCoverEntry(zf: ZipFile, opfPath: String, doc: org.jsoup.nodes.Document): ZipEntry? {
        val opfDir = opfPath.substringBeforeLast('/', "").let { if (it == opfPath) "" else it }
        // 1. EPUB 3 properties="cover-image"
        val coverItem = doc.select("manifest item").firstOrNull {
            it.attr("properties").split(Regex("\\s+")).contains("cover-image")
        }
        if (coverItem != null) {
            val href = coverItem.attr("href")
            if (href.isNotBlank()) {
                findZipEntryInsensitive(zf, resolveZipPath(opfDir, href))?.let { return it }
            }
        }
        // 2. EPUB 2 <meta name="cover" content="cover-id"/>
        val coverId = doc.select("metadata meta[name=cover]").firstOrNull()?.attr("content")
        if (!coverId.isNullOrBlank()) {
            val byId = doc.select("manifest item").firstOrNull { it.attr("id") == coverId }
            val href = byId?.attr("href")
            if (!href.isNullOrBlank()) {
                findZipEntryInsensitive(zf, resolveZipPath(opfDir, href))?.let { return it }
            }
        }
        // 3. Manifest image with "cover" in id or href
        val imgItem = doc.select("manifest item").firstOrNull {
            val mt = it.attr("media-type").lowercase()
            mt.startsWith("image/") && (it.attr("id").contains("cover", true) || it.attr("href").contains("cover", true))
        } ?: doc.select("manifest item").firstOrNull {
            it.attr("media-type").lowercase().startsWith("image/")
        }
        if (imgItem != null) {
            val href = imgItem.attr("href")
            if (href.isNotBlank()) {
                findZipEntryInsensitive(zf, resolveZipPath(opfDir, href))?.let { return it }
            }
        }
        return null
    }

    private fun parseCbzMeta(file: File, fallbackTitle: String, fallbackAuthor: String): MetaCache {
        var title = fallbackTitle
        var author = fallbackAuthor
        var intro = ""
        var hasCover = false
        kotlin.runCatching {
            CbzFile.openZipSafe(file).use { zf ->
                val entries = zf.entries()
                while (entries.hasMoreElements()) {
                    val e = entries.nextElement()
                    if (e.isDirectory) continue
                    if (e.name.substringAfterLast('/').equals("ComicInfo.xml", true)) {
                        val doc = Jsoup.parse(zf.getInputStream(e).readBytes().toString(StandardCharsets.UTF_8), "", Parser.xmlParser())
                        doc.selectFirst("Title")?.text()?.trim()?.takeIf { it.isNotBlank() }?.let { title = it }
                        doc.selectFirst("Writer")?.text()?.trim()?.takeIf { it.isNotBlank() }?.let { author = it }
                        doc.selectFirst("Summary")?.text()?.trim()?.takeIf { it.isNotBlank() }?.let { intro = it }
                    } else if (!hasCover && CbzFile.isImageName(e.name)) {
                        hasCover = true
                    }
                }
            }
        }
        return MetaCache(
            mtime = file.lastModified(),
            size = file.length(),
            title = title,
            author = author,
            intro = intro,
            format = "cbz",
            isManga = true,
            hasCover = hasCover
        )
    }

    fun getCover(rootDir: File, relPath: String): Pair<String, ByteArray>? {
        val target = resolveSafe(rootDir, relPath)
        if (!target.exists()) return null
        if (target.isDirectory) {
            val img = findFirstImageInDir(target) ?: return null
            return guessMime(img.name) to img.readBytes()
        }
        return when (target.extension.lowercase()) {
            "epub" -> {
                CbzFile.openZipSafe(target).use { zf ->
                    val opfPath = findOpfPath(zf) ?: return null
                    val opfEntry = findZipEntryInsensitive(zf, opfPath) ?: return null
                    val doc = Jsoup.parse(zf.getInputStream(opfEntry).readBytes().toString(StandardCharsets.UTF_8), "", Parser.xmlParser())
                    val coverEntry = findEpubCoverEntry(zf, opfPath, doc) ?: return null
                    guessMime(coverEntry.name) to zf.getInputStream(coverEntry).readBytes()
                }
            }
            "cbz", "zip" -> {
                CbzFile.openZipSafe(target).use { zf ->
                    val candidates = mutableListOf<ZipEntry>()
                    val entries = zf.entries()
                    while (entries.hasMoreElements()) {
                        val e = entries.nextElement()
                        if (!e.isDirectory && CbzFile.isImageName(e.name)) candidates.add(e)
                    }
                    if (candidates.isEmpty()) return null
                    candidates.sortWith { a, b -> CbzFile.compareNatural(a.name, b.name) }
                    val pick = candidates.firstOrNull {
                        val base = it.name.substringAfterLast('/').substringBeforeLast('.').lowercase()
                        base == "cover" || base == "folder" || base == "000" || base == "0000"
                    } ?: candidates.first()
                    guessMime(pick.name) to zf.getInputStream(pick).readBytes()
                }
            }
            else -> null
        }
    }

    private fun findFirstImageInDir(dir: File): File? {
        val direct = dir.listFiles()?.filter { it.isFile && isVisibleEntry(it) && CbzFile.isImageName(it.name) }
            ?.sortedWith { a, b -> CbzFile.compareNatural(a.name, b.name) }.orEmpty()
        if (direct.isNotEmpty()) {
            return direct.firstOrNull {
                val b = it.nameWithoutExtension.lowercase()
                b == "cover" || b == "folder"
            } ?: direct.first()
        }
        val subDirs = dir.listFiles()?.filter { it.isDirectory && isVisibleEntry(it) }
            ?.sortedWith { a, b -> CbzFile.compareNatural(a.name, b.name) }.orEmpty()
        for (sub in subDirs) {
            findFirstImageInDir(sub)?.let { return it }
        }
        return null
    }

    fun getChapters(rootDir: File, relPath: String): List<BookChapter> {
        val target = resolveSafe(rootDir, relPath)
        if (!target.exists()) throw IllegalArgumentException("文件不存在: $relPath")
        val bookUrl = "nas://$relPath"
        if (target.isDirectory) {
            return getMangaDirChapters(target, bookUrl)
        }
        return when (target.extension.lowercase()) {
            "epub" -> getEpubChapters(target, bookUrl)
            "cbz", "zip" -> getCbzChapters(target, bookUrl)
            "txt" -> getTxtChapters(target, relPath, bookUrl)
            else -> throw IllegalArgumentException("不支持的格式: ${target.extension}")
        }
    }

    private fun getMangaDirChapters(dir: File, bookUrl: String): List<BookChapter> {
        val chapters = mutableListOf<BookChapter>()
        val directImgs = dir.listFiles()?.filter { it.isFile && isVisibleEntry(it) && CbzFile.isImageName(it.name) }.orEmpty()
        val subDirs = dir.listFiles()?.filter { it.isDirectory && isVisibleEntry(it) && countDirectImages(it) > 0 }
            ?.sortedWith { a, b -> CbzFile.compareNatural(a.name, b.name) }.orEmpty()

        if (directImgs.isNotEmpty()) {
            chapters.add(BookChapter().apply {
                index = chapters.size
                title = if (subDirs.isEmpty()) "${dir.name} (${directImgs.size}页)" else "卷首 (${directImgs.size}页)"
                url = "dir_group:"
                this.bookUrl = bookUrl
            })
        }
        for (sub in subDirs) {
            val cnt = countDirectImages(sub)
            chapters.add(BookChapter().apply {
                index = chapters.size
                title = "${sub.name} (${cnt}页)"
                url = "dir_group:${sub.name}"
                this.bookUrl = bookUrl
            })
        }
        if (chapters.isEmpty()) {
            // Recurse 1 more level in case of Series/Vol/Chapter
            val deeper = mutableListOf<Pair<String, Int>>()
            dir.listFiles()?.filter { it.isDirectory && isVisibleEntry(it) }
                ?.sortedWith { a, b -> CbzFile.compareNatural(a.name, b.name) }
                ?.forEach { l1 ->
                    l1.listFiles()?.filter { it.isDirectory && isVisibleEntry(it) && countDirectImages(it) > 0 }
                        ?.sortedWith { a, b -> CbzFile.compareNatural(a.name, b.name) }
                        ?.forEach { l2 ->
                            deeper.add("${l1.name}/${l2.name}" to countDirectImages(l2))
                        }
                }
            deeper.forEach { (subRel, cnt) ->
                chapters.add(BookChapter().apply {
                    index = chapters.size
                    title = "${subRel.replace("/", " · ")} (${cnt}页)"
                    url = "dir_group:$subRel"
                    this.bookUrl = bookUrl
                })
            }
        }
        return chapters
    }

    private fun getCbzChapters(file: File, bookUrl: String): List<BookChapter> {
        val images = mutableListOf<String>()
        CbzFile.openZipSafe(file).use { zf ->
            val entries = zf.entries()
            while (entries.hasMoreElements()) {
                val e = entries.nextElement()
                if (!e.isDirectory && CbzFile.isImageName(e.name)) {
                    images.add(e.name)
                }
            }
        }
        return CbzFile.groupImagesIntoChapters(images, bookUrl)
    }

    private fun getEpubChapters(file: File, bookUrl: String): List<BookChapter> {
        CbzFile.openZipSafe(file).use { zf ->
            val opfPath = findOpfPath(zf) ?: return emptyList()
            val opfDir = opfPath.substringBeforeLast('/', "").let { if (it == opfPath) "" else it }
            val opfEntry = findZipEntryInsensitive(zf, opfPath) ?: return emptyList()
            val opfDoc = Jsoup.parse(zf.getInputStream(opfEntry).readBytes().toString(StandardCharsets.UTF_8), "", Parser.xmlParser())

            val manifestById = mutableMapOf<String, Pair<String, String>>()
            for (item in opfDoc.select("manifest item")) {
                val id = item.attr("id")
                val href = item.attr("href")
                val mediaType = item.attr("media-type")
                if (id.isNotBlank() && href.isNotBlank()) {
                    manifestById[id] = resolveZipPath(opfDir, href) to mediaType
                }
            }

            // Build title map from NCX or EPUB 3 nav
            val titleByPath = mutableMapOf<String, String>()
            val ncxId = opfDoc.selectFirst("spine")?.attr("toc")
            val ncxPath = ncxId?.let { manifestById[it]?.first }
                ?: manifestById.values.firstOrNull { it.first.endsWith(".ncx", true) }?.first
            if (!ncxPath.isNullOrBlank()) {
                findZipEntryInsensitive(zf, ncxPath)?.let { ncxEntry ->
                    val ncxDir = ncxPath.substringBeforeLast('/', "").let { if (it == ncxPath) "" else it }
                    val ncxDoc = Jsoup.parse(zf.getInputStream(ncxEntry).readBytes().toString(StandardCharsets.UTF_8), "", Parser.xmlParser())
                    for (np in ncxDoc.select("navPoint")) {
                        val label = np.selectFirst("navLabel > text")?.text()?.trim().orEmpty()
                        val src = np.selectFirst("content")?.attr("src").orEmpty()
                        if (label.isNotBlank() && src.isNotBlank()) {
                            val resolved = resolveZipPath(ncxDir, src)
                            titleByPath.putIfAbsent(resolved.lowercase(), label)
                        }
                    }
                }
            }
            // EPUB 3 nav fallback
            if (titleByPath.isEmpty()) {
                val navItem = opfDoc.select("manifest item").firstOrNull {
                    it.attr("properties").split(Regex("\\s+")).contains("nav")
                }
                if (navItem != null) {
                    val navPath = resolveZipPath(opfDir, navItem.attr("href"))
                    val navDir = navPath.substringBeforeLast('/', "").let { if (it == navPath) "" else it }
                    findZipEntryInsensitive(zf, navPath)?.let { navEntry ->
                        val navDoc = Jsoup.parse(zf.getInputStream(navEntry).readBytes().toString(StandardCharsets.UTF_8))
                        for (a in navDoc.select("nav a[href]")) {
                            val label = a.text().trim()
                            val href = a.attr("href")
                            if (label.isNotBlank() && href.isNotBlank()) {
                                titleByPath.putIfAbsent(resolveZipPath(navDir, href).lowercase(), label)
                            }
                        }
                    }
                }
            }

            val chapters = mutableListOf<BookChapter>()
            for (itemRef in opfDoc.select("spine itemref")) {
                val idref = itemRef.attr("idref")
                val entryInfo = manifestById[idref] ?: continue
                val zipPath = entryInfo.first
                val title = titleByPath[zipPath.lowercase()] ?: extractEpubHtmlTitle(zf, zipPath) ?: "第 ${chapters.size + 1} 章"
                chapters.add(BookChapter().apply {
                    this.index = chapters.size
                    this.title = title
                    this.url = zipPath
                    this.bookUrl = bookUrl
                })
            }
            return chapters
        }
    }

    private fun extractEpubHtmlTitle(zf: ZipFile, zipPath: String): String? {
        val entry = findZipEntryInsensitive(zf, zipPath) ?: return null
        return kotlin.runCatching {
            val html = zf.getInputStream(entry).readBytes().toString(StandardCharsets.UTF_8)
            val doc = Jsoup.parse(html)
            doc.selectFirst("h1, h2, h3, title")?.text()?.trim()?.takeIf { it.isNotBlank() && it.length <= 60 }
        }.getOrNull()
    }

    private fun readTxtDecoded(file: File): String {
        val bytes = file.readBytes()
        if (bytes.size >= 3 && bytes[0] == 0xEF.toByte() && bytes[1] == 0xBB.toByte() && bytes[2] == 0xBF.toByte()) {
            return String(bytes, 3, bytes.size - 3, StandardCharsets.UTF_8)
        }
        if (bytes.size >= 2 && bytes[0] == 0xFF.toByte() && bytes[1] == 0xFE.toByte()) {
            return String(bytes, 2, bytes.size - 2, StandardCharsets.UTF_16LE)
        }
        if (bytes.size >= 2 && bytes[0] == 0xFE.toByte() && bytes[1] == 0xFF.toByte()) {
            return String(bytes, 2, bytes.size - 2, StandardCharsets.UTF_16BE)
        }
        // Check if valid UTF-8
        val utf8 = String(bytes, StandardCharsets.UTF_8)
        val replacementCount = utf8.take(8192).count { it == '\uFFFD' }
        return if (replacementCount > 8) {
            String(bytes, Charset.forName("GB18030"))
        } else {
            utf8
        }
    }

    private fun parseTxtRanges(file: File, relPath: String): Pair<String, List<TxtChapterRange>> {
        val text = readTxtDecoded(file)
        val cached = txtChaptersCache[relPath]
        if (cached != null && cached.first == file.lastModified()) {
            return text to cached.second
        }
        val ranges = mutableListOf<TxtChapterRange>()
        val matchedStarts = mutableListOf<Pair<Int, String>>()
        var pos = 0
        val len = text.length
        while (pos < len) {
            var lineEnd = text.indexOf('\n', pos)
            if (lineEnd == -1) lineEnd = len
            val line = text.substring(pos, lineEnd).trimEnd('\r')
            if (line.length in 2..80 && chapterPatterns.any { it.matcher(line).matches() }) {
                matchedStarts.add(pos to line.trim())
            }
            pos = lineEnd + 1
        }
        if (matchedStarts.size >= 2) {
            if (matchedStarts[0].first > 80) {
                ranges.add(TxtChapterRange(0, "序 / 前言", 0, matchedStarts[0].first))
            }
            for (i in matchedStarts.indices) {
                val start = matchedStarts[i].first
                val end = if (i + 1 < matchedStarts.size) matchedStarts[i + 1].first else len
                ranges.add(TxtChapterRange(ranges.size, matchedStarts[i].second, start, end))
            }
        } else {
            // Chunk every ~12,000 chars at nearest newline
            val chunkSize = 12000
            var cur = 0
            while (cur < len) {
                var end = (cur + chunkSize).coerceAtMost(len)
                if (end < len) {
                    val nl = text.indexOf('\n', end)
                    if (nl != -1 && nl - end < 800) end = nl + 1
                }
                ranges.add(TxtChapterRange(ranges.size, "第 ${ranges.size + 1} 节", cur, end))
                cur = end
            }
        }
        txtChaptersCache[relPath] = file.lastModified() to ranges
        return text to ranges
    }

    private fun getTxtChapters(file: File, relPath: String, bookUrl: String): List<BookChapter> {
        val (_, ranges) = parseTxtRanges(file, relPath)
        return ranges.map { r ->
            BookChapter().apply {
                index = r.index
                title = r.title
                url = "txt_idx:${r.index}"
                this.bookUrl = bookUrl
            }
        }
    }

    fun getContent(rootDir: File, relPath: String, chapterUrl: String?, chapterIndex: Int): String {
        val target = resolveSafe(rootDir, relPath)
        if (!target.exists()) throw IllegalArgumentException("文件不存在: $relPath")
        val encPath = URLEncoder.encode(relPath, "UTF-8")

        if (target.isDirectory) {
            val subFolder = chapterUrl?.removePrefix("dir_group:").orEmpty()
            val dir = if (subFolder.isBlank()) target else resolveSafe(target, subFolder)
            val imgs = dir.listFiles()?.filter { it.isFile && isVisibleEntry(it) && CbzFile.isImageName(it.name) }
                ?.sortedWith { a, b -> CbzFile.compareNatural(a.name, b.name) }.orEmpty()
            return imgs.joinToString("\n") { f ->
                val entryRel = if (subFolder.isBlank()) f.name else "$subFolder/${f.name}"
                val encEntry = URLEncoder.encode(entryRel, "UTF-8")
                """<img src="/api/5/library/image?path=$encPath&entry=$encEntry">"""
            }
        }

        return when (target.extension.lowercase()) {
            "cbz", "zip" -> {
                val url = chapterUrl?.takeIf { it.isNotBlank() } ?: run {
                    getCbzChapters(target, "nas://$relPath").getOrNull(chapterIndex)?.url ?: return ""
                }
                val imgs = CbzFile.getImagesForChapter(target, url)
                imgs.joinToString("\n") { entryName ->
                    val encEntry = URLEncoder.encode(entryName, "UTF-8")
                    """<img src="/api/5/library/image?path=$encPath&entry=$encEntry">"""
                }
            }
            "txt" -> {
                val (text, ranges) = parseTxtRanges(target, relPath)
                val idx = chapterUrl?.removePrefix("txt_idx:")?.toIntOrNull() ?: chapterIndex
                val range = ranges.getOrNull(idx) ?: return ""
                text.substring(range.startChar, range.endChar).trim()
            }
            "epub" -> {
                val zipPath = chapterUrl?.takeIf { it.isNotBlank() } ?: run {
                    getEpubChapters(target, "nas://$relPath").getOrNull(chapterIndex)?.url ?: return ""
                }
                CbzFile.openZipSafe(target).use { zf ->
                    val entry = findZipEntryInsensitive(zf, zipPath) ?: return ""
                    val html = zf.getInputStream(entry).readBytes().toString(StandardCharsets.UTF_8)
                    val chapterDir = zipPath.substringBeforeLast('/', "").let { if (it == zipPath) "" else it }
                    renderEpubChapterText(html, chapterDir, encPath)
                }
            }
            else -> ""
        }
    }

    private fun renderEpubChapterText(html: String, chapterDir: String, encPath: String): String {
        val doc = Jsoup.parse(html)
        doc.select("script, style, head").remove()

        // Convert <svg><image xlink:href="..."> or <image href="..."> into standard <img>
        for (svgImg in doc.select("svg image, image")) {
            val href = svgImg.attr("xlink:href").ifBlank { svgImg.attr("href") }
            if (href.isNotBlank()) {
                val imgTag = doc.createElement("img").attr("src", href)
                val parentSvg = svgImg.closest("svg")
                if (parentSvg != null) parentSvg.replaceWith(imgTag) else svgImg.replaceWith(imgTag)
            }
        }

        // Rewrite all <img src> to /api/5/library/image?path=...&entry=...
        for (img in doc.select("img")) {
            val rawSrc = img.attr("src").trim()
            if (rawSrc.isBlank()) continue
            val finalSrc = when {
                rawSrc.startsWith("http://", true) || rawSrc.startsWith("https://", true) || rawSrc.startsWith("data:", true) -> rawSrc
                else -> {
                    val resolved = resolveZipPath(chapterDir, rawSrc)
                    val encEntry = URLEncoder.encode(resolved, "UTF-8")
                    "/api/5/library/image?path=$encPath&entry=$encEntry"
                }
            }
            // Replace with clean placeholder marker so text extraction preserves paragraph position
            img.replaceWith(org.jsoup.nodes.TextNode("\n<img src=\"$finalSrc\">\n"))
        }

        // Convert block breaks to newlines cleanly
        for (br in doc.select("br")) br.replaceWith(org.jsoup.nodes.TextNode("\n"))
        for (blk in doc.select("p, div, h1, h2, h3, h4, h5, h6, li, blockquote, tr")) {
            blk.prependText("\n")
            blk.appendText("\n")
        }

        val rawText = doc.body()?.wholeText() ?: doc.wholeText()
        return rawText.lines()
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .joinToString("\n")
    }

    fun getImageBytes(rootDir: File, relPath: String, entry: String): Pair<String, ByteArray>? {
        val target = resolveSafe(rootDir, relPath)
        if (!target.exists()) return null
        if (target.isDirectory) {
            val imgFile = resolveSafe(target, entry)
            if (!imgFile.exists() || !imgFile.isFile) return null
            return guessMime(imgFile.name) to imgFile.readBytes()
        }
        CbzFile.openZipSafe(target).use { zf ->
            val ze = findZipEntryInsensitive(zf, entry) ?: return null
            return guessMime(ze.name) to zf.getInputStream(ze).readBytes()
        }
    }

    fun writeUpload(rootDir: File, relPath: String, bytes: ByteArray): Map<String, Any> {
        val target = resolveSafe(rootDir, relPath)
        target.parentFile?.mkdirs()
        FileOutputStream(target).use { it.write(bytes) }
        metaCache.remove(relativePath(rootDir, target))
        txtChaptersCache.remove(relativePath(rootDir, target))
        return mapOf("ok" to true, "path" to relativePath(rootDir, target), "size" to target.length())
    }

    fun makeDir(rootDir: File, relPath: String): Map<String, Any> {
        val target = resolveSafe(rootDir, relPath)
        if (!target.exists() && !target.mkdirs()) {
            throw IllegalStateException("无法创建目录: $relPath")
        }
        return mapOf("ok" to true, "path" to relativePath(rootDir, target))
    }

    fun deleteEntry(rootDir: File, relPath: String): Map<String, Any> {
        if (relPath.isBlank()) throw SecurityException("禁止删除根目录")
        val target = resolveSafe(rootDir, relPath)
        if (target == rootDir.canonicalFile) throw SecurityException("禁止删除根目录")
        if (!target.exists()) return mapOf("ok" to true, "deleted" to false)
        val ok = if (target.isDirectory) target.deleteRecursively() else target.delete()
        metaCache.remove(relPath)
        txtChaptersCache.remove(relPath)
        return mapOf("ok" to ok, "deleted" to ok)
    }

    fun toJson(obj: Any): String = gson.toJson(obj)
}

object LibraryBridgeMain {
    @JvmStatic
    fun main(args: Array<String>) {
        val rootPath = args.getOrNull(0) ?: System.getenv("QREAD_LIBRARY_ROOT") ?: "/library"
        val port = args.getOrNull(1)?.toIntOrNull() ?: System.getenv("QREAD_LIBRARY_PORT")?.toIntOrNull() ?: 9223
        val bindHost = args.getOrNull(2) ?: System.getenv("QREAD_LIBRARY_BIND") ?: "0.0.0.0"
        val rootDir = File(rootPath).canonicalFile
        if (!rootDir.exists()) rootDir.mkdirs()

        val server = HttpServer.create(InetSocketAddress(bindHost, port), 64)
        server.executor = Executors.newFixedThreadPool(8)

        fun queryParams(exchange: HttpExchange): Map<String, String> {
            val raw = exchange.requestURI.rawQuery ?: return emptyMap()
            val map = linkedMapOf<String, String>()
            for (pair in raw.split("&")) {
                if (pair.isBlank()) continue
                val idx = pair.indexOf('=')
                if (idx >= 0) {
                    val k = URLDecoder.decode(pair.substring(0, idx), "UTF-8")
                    val v = URLDecoder.decode(pair.substring(idx + 1), "UTF-8")
                    map[k] = v
                }
            }
            return map
        }

        fun checkAuth(exchange: HttpExchange): Boolean {
            val tok = exchange.requestHeaders.getFirst("X-QRead-Bridge")
            if (tok != NasFsEngine.BRIDGE_TOKEN) {
                val msg = """{"ok":false,"error":"unauthorized"}""".toByteArray(StandardCharsets.UTF_8)
                exchange.responseHeaders.set("Content-Type", "application/json; charset=utf-8")
                exchange.sendResponseHeaders(403, msg.size.toLong())
                exchange.responseBody.use { it.write(msg) }
                return false
            }
            return true
        }

        fun sendJson(exchange: HttpExchange, code: Int, body: Any) {
            val bytes = NasFsEngine.toJson(body).toByteArray(StandardCharsets.UTF_8)
            exchange.responseHeaders.set("Content-Type", "application/json; charset=utf-8")
            exchange.sendResponseHeaders(code, bytes.size.toLong())
            exchange.responseBody.use { it.write(bytes) }
        }

        fun sendBytes(exchange: HttpExchange, mime: String, bytes: ByteArray) {
            exchange.responseHeaders.set("Content-Type", mime)
            exchange.sendResponseHeaders(200, bytes.size.toLong())
            exchange.responseBody.use { it.write(bytes) }
        }

        fun handle(exchange: HttpExchange, block: (Map<String, String>) -> Unit) {
            try {
                if (!checkAuth(exchange)) return
                block(queryParams(exchange))
            } catch (e: SecurityException) {
                sendJson(exchange, 403, mapOf("ok" to false, "error" to (e.message ?: "forbidden")))
            } catch (e: Exception) {
                sendJson(exchange, 500, mapOf("ok" to false, "error" to (e.message ?: e.javaClass.simpleName)))
            }
        }

        server.createContext("/health") { ex ->
            handle(ex) {
                sendJson(ex, 200, mapOf("ok" to true, "root" to rootDir.path, "exists" to rootDir.exists()))
            }
        }

        server.createContext("/list") { ex ->
            handle(ex) { q ->
                val data = NasFsEngine.listDirectory(rootDir, q["path"], q["q"], q["recursive"] == "1")
                sendJson(ex, 200, mapOf("ok" to true, "data" to data))
            }
        }

        server.createContext("/meta") { ex ->
            handle(ex) { q ->
                val p = q["path"].orEmpty()
                val f = NasFsEngine.resolveSafe(rootDir, p)
                if (!f.exists()) {
                    sendJson(ex, 404, mapOf("ok" to false, "error" to "not found"))
                } else {
                    val m = NasFsEngine.extractMetadata(rootDir, f)
                    sendJson(ex, 200, mapOf("ok" to true, "data" to m))
                }
            }
        }

        server.createContext("/chapters") { ex ->
            handle(ex) { q ->
                val chapters = NasFsEngine.getChapters(rootDir, q["path"].orEmpty())
                sendJson(ex, 200, mapOf("ok" to true, "data" to chapters))
            }
        }

        server.createContext("/content") { ex ->
            handle(ex) { q ->
                val content = NasFsEngine.getContent(
                    rootDir,
                    q["path"].orEmpty(),
                    q["chapterUrl"],
                    q["chapterIndex"]?.toIntOrNull() ?: 0
                )
                sendJson(ex, 200, mapOf("ok" to true, "data" to content))
            }
        }

        server.createContext("/cover") { ex ->
            handle(ex) { q ->
                val pair = NasFsEngine.getCover(rootDir, q["path"].orEmpty())
                if (pair == null) {
                    ex.sendResponseHeaders(404, -1)
                    ex.close()
                } else {
                    sendBytes(ex, pair.first, pair.second)
                }
            }
        }

        server.createContext("/image") { ex ->
            handle(ex) { q ->
                val pair = NasFsEngine.getImageBytes(rootDir, q["path"].orEmpty(), q["entry"].orEmpty())
                if (pair == null) {
                    ex.sendResponseHeaders(404, -1)
                    ex.close()
                } else {
                    sendBytes(ex, pair.first, pair.second)
                }
            }
        }

        server.createContext("/download") { ex ->
            handle(ex) { q ->
                val target = NasFsEngine.resolveSafe(rootDir, q["path"].orEmpty())
                if (!target.exists() || !target.isFile) {
                    ex.sendResponseHeaders(404, -1)
                    ex.close()
                    return@handle
                }
                ex.responseHeaders.set("Content-Type", NasFsEngine.guessMime(target.name))
                ex.sendResponseHeaders(200, target.length())
                FileInputStream(target).use { input ->
                    ex.responseBody.use { out -> input.copyTo(out) }
                }
            }
        }

        server.createContext("/upload") { ex ->
            handle(ex) { q ->
                val p = q["path"].orEmpty()
                val buf = ByteArrayOutputStream()
                ex.requestBody.use { it.copyTo(buf) }
                val res = NasFsEngine.writeUpload(rootDir, p, buf.toByteArray())
                sendJson(ex, 200, res)
            }
        }

        server.createContext("/mkdir") { ex ->
            handle(ex) { q ->
                sendJson(ex, 200, NasFsEngine.makeDir(rootDir, q["path"].orEmpty()))
            }
        }

        server.createContext("/delete") { ex ->
            handle(ex) { q ->
                sendJson(ex, 200, NasFsEngine.deleteEntry(rootDir, q["path"].orEmpty()))
            }
        }

        server.start()
        println("[QRead-LibraryBridge] Started on 127.0.0.1:$port -> root=${rootDir.path}")
    }
}
