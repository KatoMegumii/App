package book.webBook.localBook

import book.model.Book
import book.model.BookChapter
import book.util.FileUtils
import book.util.MD5Utils
import book.util.getFileExtetion
import book.util.xml2map
import java.io.File
import java.net.URLEncoder
import java.nio.charset.Charset
import java.nio.file.Paths
import java.util.zip.ZipEntry
import java.util.zip.ZipFile

class CbzFile(var book: Book) {

    companion object {
        val IMAGE_EXTS = setOf("jpg", "jpeg", "gif", "png", "bmp", "webp", "avif")

        fun isImageName(name: String): Boolean {
            val clean = name.replace("\\", "/")
            val base = clean.substringAfterLast("/")
            if (base.isBlank() || base.startsWith(".") || clean.contains("__MACOSX/")) return false
            val ext = base.substringAfterLast(".", "").lowercase()
            return ext in IMAGE_EXTS
        }

        val NATURAL_COMPARATOR: Comparator<String> = Comparator { a, b ->
            compareNatural(a, b)
        }

        fun compareNatural(a: String, b: String): Int {
            var i = 0
            var j = 0
            val lenA = a.length
            val lenB = b.length
            while (i < lenA && j < lenB) {
                val ca = a[i]
                val cb = b[j]
                if (ca.isDigit() && cb.isDigit()) {
                    var iEnd = i
                    while (iEnd < lenA && a[iEnd].isDigit()) iEnd++
                    var jEnd = j
                    while (jEnd < lenB && b[jEnd].isDigit()) jEnd++
                    val numA = a.substring(i, iEnd).trimStart('0')
                    val numB = b.substring(j, jEnd).trimStart('0')
                    if (numA.length != numB.length) return numA.length.compareTo(numB.length)
                    val cmp = numA.compareTo(numB)
                    if (cmp != 0) return cmp
                    // Shorter leading-zero length first if numerically equal
                    if ((iEnd - i) != (jEnd - j)) return (iEnd - i).compareTo(jEnd - j)
                    i = iEnd
                    j = jEnd
                } else {
                    val cmp = ca.lowercaseChar().compareTo(cb.lowercaseChar())
                    if (cmp != 0) return cmp
                    i++
                    j++
                }
            }
            return (lenA - i).compareTo(lenB - j)
        }

        fun openZipSafe(file: File): ZipFile {
            return try {
                ZipFile(file, Charset.forName("UTF-8"))
            } catch (_: Exception) {
                try {
                    ZipFile(file, Charset.forName("GBK"))
                } catch (_: Exception) {
                    ZipFile(file)
                }
            }
        }

        fun groupImagesIntoChapters(imageEntries: List<String>, bookUrl: String): ArrayList<BookChapter> {
            val sorted = imageEntries.sortedWith(NATURAL_COMPARATOR)
            if (sorted.isEmpty()) return arrayListOf()

            // Group by immediate parent folder (e.g. "第01话/001.jpg" -> group "第01话")
            val grouped = linkedMapOf<String, MutableList<String>>()
            for (entry in sorted) {
                val norm = entry.replace("\\", "/").trimStart('/')
                val lastSlash = norm.lastIndexOf('/')
                val folder = if (lastSlash > 0) norm.substring(0, lastSlash) else ""
                grouped.getOrPut(folder) { mutableListOf() }.add(entry)
            }

            // If there is only 1 folder (or all flat), treat as a single volume chapter
            val chapterList = ArrayList<BookChapter>()
            if (grouped.size == 1) {
                val (folder, pages) = grouped.entries.first()
                val title = folder.substringAfterLast('/').ifBlank { "全本漫画 (${pages.size}页)" }
                chapterList.add(BookChapter().apply {
                    this.title = title
                    this.index = 0
                    this.bookUrl = bookUrl
                    this.url = "cbz_group:${folder}"
                })
            } else {
                val sortedFolders = grouped.keys.sortedWith(NATURAL_COMPARATOR)
                sortedFolders.forEachIndexed { idx, folder ->
                    val pages = grouped[folder] ?: return@forEachIndexed
                    val title = folder.substringAfterLast('/').ifBlank { "卷首 (${pages.size}页)" }
                    chapterList.add(BookChapter().apply {
                        this.title = title
                        this.index = idx
                        this.bookUrl = bookUrl
                        this.url = "cbz_group:${folder}"
                    })
                }
            }
            return chapterList
        }

        fun getImagesForChapter(file: File, chapterUrl: String): List<String> {
            val targetFolder = if (chapterUrl.startsWith("cbz_group:")) {
                chapterUrl.removePrefix("cbz_group:")
            } else {
                // Legacy single-entry chapter url fallback
                return listOf(chapterUrl)
            }
            openZipSafe(file).use { zf ->
                val result = mutableListOf<String>()
                val entries = zf.entries()
                while (entries.hasMoreElements()) {
                    val entry = entries.nextElement()
                    if (!entry.isDirectory && isImageName(entry.name)) {
                        val norm = entry.name.replace("\\", "/").trimStart('/')
                        val lastSlash = norm.lastIndexOf('/')
                        val folder = if (lastSlash > 0) norm.substring(0, lastSlash) else ""
                        if (folder == targetFolder) {
                            result.add(entry.name)
                        }
                    }
                }
                result.sortWith(NATURAL_COMPARATOR)
                return result
            }
        }

        @Synchronized
        fun getChapterList(book: Book): ArrayList<BookChapter> {
            return CbzFile(book).getChapterList()
        }

        @Synchronized
        fun getContent(book: Book, chapter: BookChapter): String {
            return CbzFile(book).getContent(chapter)
        }

        @Synchronized
        fun upBookInfo(book: Book, onlyCover: Boolean = false) {
            if (onlyCover) {
                CbzFile(book).updateCover()
            } else {
                CbzFile(book).upBookInfo()
            }
        }
    }

    private fun parseComicInfo(zf: ZipFile): Map<String, Any>? {
        val entries = zf.entries()
        while (entries.hasMoreElements()) {
            val entry = entries.nextElement()
            if (!entry.isDirectory && entry.name.substringAfterLast('/').equals("ComicInfo.xml", ignoreCase = true)) {
                return kotlin.runCatching {
                    zf.getInputStream(entry).use { xml2map(it) }
                }.getOrNull()
            }
        }
        return null
    }

    private fun findFirstImageEntry(zf: ZipFile): ZipEntry? {
        val candidates = mutableListOf<ZipEntry>()
        val entries = zf.entries()
        while (entries.hasMoreElements()) {
            val entry = entries.nextElement()
            if (!entry.isDirectory && isImageName(entry.name)) {
                candidates.add(entry)
            }
        }
        if (candidates.isEmpty()) return null
        candidates.sortWith { a, b -> compareNatural(a.name, b.name) }
        // Prefer explicit cover.* if present
        return candidates.firstOrNull {
            val base = it.name.substringAfterLast('/').substringBeforeLast('.').lowercase()
            base == "cover" || base == "folder" || base == "000" || base == "0000"
        } ?: candidates.first()
    }

    private fun upBookInfo() {
        val file = book.getLocalFile()
        if (!file.exists()) return
        book.type = 2
        kotlin.runCatching {
            openZipSafe(file).use { zf ->
                val rawInfo = parseComicInfo(zf)
                @Suppress("UNCHECKED_CAST")
                val info = rawInfo?.get("ComicInfo") as? Map<String, Any>
                if (info != null) {
                    (info["Title"] as? String)?.takeIf { it.isNotBlank() }?.let { book.name = it }
                    (info["Writer"] as? String)?.takeIf { it.isNotBlank() }?.let { book.author = it }
                    (info["Summary"] as? String)?.takeIf { it.isNotBlank() }?.let { book.intro = it }
                }
            }
        }
        updateCover()
    }

    private fun updateCover() {
        val file = book.getLocalFile()
        if (!file.exists()) return
        val coverFile = "${MD5Utils.md5Encode16(book.bookUrl)}.jpg"
        val relativeCoverUrl = Paths.get("assets", book.getUserNameSpace(), "covers", coverFile).toString().replace("\\", "/")
        book.coverUrl = "/$relativeCoverUrl"
        val coverPath = Paths.get(book.workRoot(), "storage", relativeCoverUrl).toString()
        if (!File(coverPath).exists()) {
            kotlin.runCatching {
                openZipSafe(file).use { zf ->
                    val entry = findFirstImageEntry(zf) ?: return
                    zf.getInputStream(entry).use { input ->
                        FileUtils.writeInputStream(coverPath, input)
                    }
                }
            }
        }
    }

    private fun getContent(chapter: BookChapter): String {
        val file = book.getLocalFile()
        if (!file.exists()) return ""
        val images = getImagesForChapter(file, chapter.url)
        val encBook = URLEncoder.encode(book.bookUrl, "UTF-8")
        return images.joinToString("\n") { entryName ->
            val encEntry = URLEncoder.encode(entryName, "UTF-8")
            """<img src="/api/5/localImage?bookUrl=$encBook&entry=$encEntry">"""
        }
    }

    private fun getChapterList(): ArrayList<BookChapter> {
        val file = book.getLocalFile()
        if (!file.exists()) return arrayListOf()
        val imageFileList = mutableListOf<String>()
        openZipSafe(file).use { zf ->
            val entries = zf.entries()
            while (entries.hasMoreElements()) {
                val entry = entries.nextElement()
                if (!entry.isDirectory && isImageName(entry.name)) {
                    imageFileList.add(entry.name)
                }
            }
        }
        val chapters = groupImagesIntoChapters(imageFileList, book.bookUrl)
        book.type = 2
        book.latestChapterTitle = chapters.lastOrNull()?.title
        book.totalChapterNum = chapters.size
        return chapters
    }
}
