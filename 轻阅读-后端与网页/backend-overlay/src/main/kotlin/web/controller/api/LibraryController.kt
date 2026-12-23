package web.controller.api

import book.model.BookSource
import book.util.GSON
import book.util.help.CookieStore
import book.webBook.localBook.CbzFile
import com.google.gson.JsonObject
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.Request
import org.noear.solon.annotation.Controller
import org.noear.solon.annotation.Inject
import org.noear.solon.annotation.Mapping
import org.noear.solon.core.handle.Context
import org.noear.solon.core.handle.UploadedFile
import org.noear.solon.core.util.DataThrowable
import org.noear.solon.web.cors.annotation.CrossOrigin
import web.mapper.BooklistMapper
import web.model.Booklist
import web.response.JsonResponse
import web.response.NOT_BANK
import web.response.SUCCESS
import web.util.NasFsEngine
import web.util.NasLibraryClient
import java.io.File
import java.net.InetAddress
import java.net.URI
import java.net.URLEncoder
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

@Controller
@Mapping(routepath)
@CrossOrigin(origins = "*")
open class LibraryController : BaseController() {

    @Inject
    lateinit var booklistMapper: BooklistMapper

    companion object {
        private val proxyClient = OkHttpClient.Builder()
            .connectTimeout(12, TimeUnit.SECONDS)
            .readTimeout(25, TimeUnit.SECONDS)
            .followRedirects(true)
            .build()

        fun parseLegadoImageUrl(rawUrl: String): Pair<String, Map<String, String>> {
            val trimmed = rawUrl.trim()
            val commaIdx = trimmed.indexOf(",{")
            if (commaIdx > 0) {
                val realUrl = trimmed.substring(0, commaIdx).trim()
                val optJson = trimmed.substring(commaIdx + 1).trim()
                val headers = linkedMapOf<String, String>()
                kotlin.runCatching {
                    val obj = GSON.fromJson(optJson, JsonObject::class.java)
                    val hObj = obj?.getAsJsonObject("headers")
                    hObj?.entrySet()?.forEach { (k, v) ->
                        if (v != null && !v.isJsonNull) headers[k] = v.asString
                    }
                }
                return realUrl to headers
            }
            return trimmed to emptyMap()
        }

        fun fetchRemoteImage(
            rawUrl: String,
            extraHeaders: Map<String, String> = emptyMap(),
            fallbackReferer: String? = null
        ): Pair<String, ByteArray>? {
            val (realUrl, urlHeaders) = parseLegadoImageUrl(rawUrl)
            if (!realUrl.startsWith("http://", true) && !realUrl.startsWith("https://", true)) {
                return null
            }
            val uri = kotlin.runCatching { URI(realUrl) }.getOrNull() ?: return null
            val host = uri.host ?: return null
            val addr = kotlin.runCatching { InetAddress.getByName(host) }.getOrNull()
            if (addr != null && (addr.isLoopbackAddress || addr.isLinkLocalAddress || addr.isAnyLocalAddress)) {
                return null
            }

            val reqBuilder = Request.Builder().url(realUrl)
            val merged = linkedMapOf<String, String>()
            merged["User-Agent"] = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
            merged["Accept"] = "image/avif,image/webp,image/apng,image/*,*/*;q=0.8"
            if (!fallbackReferer.isNullOrBlank()) {
                merged["Referer"] = fallbackReferer
            } else {
                merged["Referer"] = "${uri.scheme}://${uri.host}/"
            }
            extraHeaders.forEach { (k, v) -> if (v.isNotBlank()) merged[k] = v }
            urlHeaders.forEach { (k, v) -> if (v.isNotBlank()) merged[k] = v }
            merged.forEach { (k, v) -> reqBuilder.header(k, v) }

            return kotlin.runCatching {
                proxyClient.newCall(reqBuilder.build()).execute().use { resp ->
                    if (!resp.isSuccessful) return null
                    val bytes = resp.body?.bytes() ?: return null
                    if (bytes.isEmpty()) return null
                    val ct = resp.header("Content-Type")?.substringBefore(';')?.trim()
                        ?.takeIf { it.startsWith("image/", true) }
                        ?: NasFsEngine.guessMime(uri.path ?: "image.jpg")
                    ct to bytes
                }
            }.getOrNull()
        }
    }

    @Mapping("/library/status")
    open fun status(accessToken: String?) = run {
        getuserbytocken(accessToken)
        JsonResponse(true).Data(NasLibraryClient.health())
    }

    @Mapping("/library/list")
    open fun list(accessToken: String?, path: String?, q: String?, recursive: Int?) = run {
        val user = getuserbytocken(accessToken)
        val data = NasLibraryClient.list(path, q, recursive == 1).toMutableMap()
        val shelfMap = booklistMapper.getbooklistbyuserid(user.id!!).orEmpty()
            .associateBy { it.bookUrl.orEmpty() }

        @Suppress("UNCHECKED_CAST")
        val rawItems = (data["items"] as? List<Map<String, Any?>>).orEmpty()
        val enriched = rawItems.map { item ->
            val relPath = (item["path"] as? String).orEmpty()
            val nasUrl = "nas://$relPath"
            val shelfBook = shelfMap[nasUrl]
            val encPath = URLEncoder.encode(relPath, "UTF-8")
            val hasCover = item["hasCover"] == true
            val m = item.toMutableMap()
            m["bookUrl"] = nasUrl
            m["inShelf"] = shelfBook != null
            m["durChapterIndex"] = shelfBook?.durChapterIndex ?: 0
            m["totalChapterNum"] = shelfBook?.totalChapterNum ?: 0
            m["durChapterTitle"] = shelfBook?.durChapterTitle ?: ""
            m["coverUrl"] = if (hasCover) "/api/5/library/cover?path=$encPath" else ""
            m
        }
        data["items"] = enriched
        data["warehouseRoot"] = "/vol4/1000/阅读"
        JsonResponse(true).Data(data)
    }

    @Mapping("/library/open")
    open fun open(accessToken: String?, path: String?, addToShelf: Int?) = runBlocking {
        val user = getuserbytocken(accessToken)
        val cleanPath = path?.replace("\\", "/")?.trim()?.trimStart('/')
            ?: throw DataThrowable().data(JsonResponse(false, NOT_BANK))
        if (cleanPath.isBlank()) throw DataThrowable().data(JsonResponse(false, NOT_BANK))

        val nasUrl = "nas://$cleanPath"
        val existing = booklistMapper.getbook(user.id!!, nasUrl)
        val chapters = NasLibraryClient.getChapters(cleanPath)
        val meta = NasLibraryClient.getMeta(cleanPath)
        val encPath = URLEncoder.encode(cleanPath, "UTF-8")
        val coverUrl = if (meta.hasCover) "/api/5/library/cover?path=$encPath" else ""

        val booklist = if (existing != null) {
            existing.totalChapterNum = chapters.size
            existing.latestChapterTitle = chapters.lastOrNull()?.title ?: ""
            existing.durChapterTime = System.currentTimeMillis()
            if (existing.coverUrl.isNullOrBlank() && coverUrl.isNotBlank()) {
                existing.coverUrl = coverUrl
            }
            if (meta.isManga) existing.type = 2
            booklistMapper.updateById(existing)
            existing
        } else {
            val bl = Booklist().create().apply {
                this.userid = user.id
                this.bookUrl = nasUrl
                this.tocUrl = ""
                this.origin = "loc_book"
                this.originName = when (meta.format.lowercase()) {
                    "epub" -> "NAS · EPUB"
                    "txt" -> "NAS · TXT"
                    "cbz" -> "NAS · CBZ"
                    "manga_dir" -> "NAS · 漫画"
                    else -> "NAS仓库"
                }
                this.name = meta.title.ifBlank { cleanPath.substringAfterLast('/').substringBeforeLast('.') }
                this.author = meta.author
                this.intro = meta.intro
                this.coverUrl = coverUrl
                this.type = if (meta.isManga) 2 else 0
                this.bookgroup = if (meta.isManga) "漫画" else ""
                this.totalChapterNum = chapters.size
                this.latestChapterTitle = chapters.lastOrNull()?.title ?: ""
                this.latestChapterTime = System.currentTimeMillis()
                this.lastCheckTime = System.currentTimeMillis()
                this.lastCheckCount = chapters.size
                this.durChapterIndex = 0
                this.durChapterPos = 0.0
                this.durChapterTitle = chapters.firstOrNull()?.title ?: ""
                this.useReplaceRule = !meta.isManga
            }
            if (addToShelf != 0) {
                booklistMapper.insert(bl)
                web.notification.Book.sendNotification(user)
            }
            bl
        }

        thread {
            kotlin.runCatching {
                ReadController.setChapterListbycache(nasUrl, chapters, user.id!!)
            }
        }
        JsonResponse(true, SUCCESS).Data(mapOf("book" to booklist, "chapters" to chapters))
    }

    @Mapping("/library/upload")
    open fun upload(accessToken: String?, path: String?, addToShelf: Int?, file: UploadedFile?) = run {
        val user = getuserbytocken(accessToken)
        if (file == null || file.isEmpty) {
            throw DataThrowable().data(JsonResponse(false, NOT_BANK))
        }
        val rawName = file.name.replace("\\", "/").substringAfterLast('/')
            .replace("..", "_").replace(Regex("[\\r\\n]"), "").trim()
        val ext = rawName.substringAfterLast('.', "").lowercase()
        if (ext !in setOf("epub", "txt", "cbz", "zip")) {
            throw DataThrowable().data(JsonResponse(false, "仅支持上传 EPUB / TXT / CBZ / ZIP 格式"))
        }
        val dirPrefix = path?.replace("\\", "/")?.trim()?.trim('/')?.takeIf { it.isNotBlank() }
        val targetRel = if (dirPrefix != null) "$dirPrefix/$rawName" else rawName
        val res = NasLibraryClient.upload(targetRel, file.contentAsBytes)
        val savedPath = (res["path"] as? String) ?: targetRel

        var bookObj: Any? = null
        if (addToShelf == 1) {
            kotlin.runCatching {
                val opened = open(accessToken, savedPath, 1)
                bookObj = opened.data
            }
        }
        JsonResponse(true, SUCCESS).Data(mapOf("path" to savedPath, "size" to file.contentSize, "opened" to bookObj))
    }

    @Mapping("/library/mkdir")
    open fun mkdir(accessToken: String?, path: String?) = run {
        getuserbytocken(accessToken)
        if (path.isNullOrBlank()) throw DataThrowable().data(JsonResponse(false, NOT_BANK))
        JsonResponse(true, SUCCESS).Data(NasLibraryClient.mkdir(path))
    }

    @Mapping("/library/delete")
    open fun delete(accessToken: String?, path: String?) = run {
        val user = getuserbytocken(accessToken)
        if (path.isNullOrBlank()) throw DataThrowable().data(JsonResponse(false, NOT_BANK))
        val cleanPath = path.replace("\\", "/").trim().trimStart('/')
        val res = NasLibraryClient.delete(cleanPath)
        // Also remove from user's bookshelf if present
        val nasUrl = "nas://$cleanPath"
        booklistMapper.getbook(user.id!!, nasUrl)?.let {
            booklistMapper.deleteById(it.id!!)
            web.notification.Book.sendNotification(user)
        }
        JsonResponse(true, SUCCESS).Data(res)
    }

    @Mapping("/library/cover")
    open fun cover(path: String?, ctx: Context) {
        if (path.isNullOrBlank()) {
            ctx.status(404)
            return
        }
        val pair = NasLibraryClient.getCover(path)
        if (pair == null) {
            ctx.status(404)
            return
        }
        ctx.headerSet("Cache-Control", "public, max-age=604800")
        ctx.contentType(pair.first)
        ctx.output(pair.second)
    }

    @Mapping("/library/image")
    open fun image(path: String?, entry: String?, ctx: Context) {
        if (path.isNullOrBlank() || entry.isNullOrBlank()) {
            ctx.status(404)
            return
        }
        val pair = NasLibraryClient.getImage(path, entry)
        if (pair == null) {
            ctx.status(404)
            return
        }
        ctx.headerSet("Cache-Control", "public, max-age=604800")
        ctx.contentType(pair.first)
        ctx.output(pair.second)
    }

    @Mapping("/library/download")
    open fun download(accessToken: String?, path: String?, ctx: Context) {
        getuserbytocken(accessToken)
        if (path.isNullOrBlank()) {
            ctx.status(400)
            return
        }
        val pair = NasLibraryClient.download(path)
        if (pair == null) {
            ctx.status(404)
            return
        }
        val fileName = path.replace("\\", "/").substringAfterLast('/')
        val encoded = URLEncoder.encode(fileName, "UTF-8").replace("+", "%20")
        ctx.headerSet("Content-Disposition", "attachment; filename*=UTF-8''$encoded")
        ctx.contentType(pair.first)
        ctx.output(pair.second)
    }

    @Mapping("/localImage")
    open fun localImage(bookUrl: String?, entry: String?, ctx: Context) {
        if (bookUrl.isNullOrBlank() || entry.isNullOrBlank()) {
            ctx.status(404)
            return
        }
        val file = File(bookUrl)
        if (!file.exists() || !file.isFile) {
            ctx.status(404)
            return
        }
        val bytes = kotlin.runCatching {
            CbzFile.openZipSafe(file).use { zf ->
                val ze = zf.getEntry(entry) ?: return@use null
                zf.getInputStream(ze).readBytes()
            }
        }.getOrNull()
        if (bytes == null) {
            ctx.status(404)
            return
        }
        ctx.headerSet("Cache-Control", "public, max-age=604800")
        ctx.contentType(NasFsEngine.guessMime(entry))
        ctx.output(bytes)
    }

    @Mapping("/proxyImage")
    open fun proxyImage(url: String?, bookSourceUrl: String?, referer: String?, accessToken: String?, ctx: Context) {
        if (url.isNullOrBlank()) {
            ctx.status(400)
            return
        }
        val extraHeaders = linkedMapOf<String, String>()
        var fallbackReferer = referer
        if (!bookSourceUrl.isNullOrBlank() && !accessToken.isNullOrBlank()) {
            kotlin.runCatching {
                val user = getuserbytocken(accessToken)
                val source = getsource(bookSourceUrl, user)
                if (source != null) {
                    val bs = BookSource.fromJson(source.json).getOrNull()
                    if (!bs?.header.isNullOrBlank()) {
                        kotlin.runCatching {
                            val obj = GSON.fromJson(bs!!.header, JsonObject::class.java)
                            obj?.entrySet()?.forEach { (k, v) ->
                                if (v != null && !v.isJsonNull) extraHeaders[k] = v.asString
                            }
                        }
                    }
                    if (fallbackReferer.isNullOrBlank()) {
                        fallbackReferer = bookSourceUrl
                    }
                    val cookie = CookieStore(user.id!!).getCookie(url)
                    if (cookie.isNotBlank()) extraHeaders["Cookie"] = cookie
                }
            }
        }
        val pair = fetchRemoteImage(url, extraHeaders, fallbackReferer)
        if (pair == null) {
            ctx.status(502)
            return
        }
        ctx.headerSet("Cache-Control", "public, max-age=86400")
        ctx.contentType(pair.first)
        ctx.output(pair.second)
    }
}
