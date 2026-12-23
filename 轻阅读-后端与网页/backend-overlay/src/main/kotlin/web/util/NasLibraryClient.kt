package web.util

import book.model.BookChapter
import com.google.gson.Gson
import com.google.gson.JsonObject
import com.google.gson.reflect.TypeToken
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.File
import java.net.URLEncoder
import java.util.concurrent.TimeUnit

/**
 * Accesses the user's NAS local warehouse (/vol4/1000/阅读).
 * Uses direct filesystem access if /library is mounted in-process, otherwise talks to
 * the loopback /qread-library bridge container on http://127.0.0.1:9223.
 */
object NasLibraryClient {
    private val gson = Gson()
    private val directRoot = File(System.getenv("QREAD_LIBRARY_ROOT") ?: "/library")
    private val bridgeBaseUrl = (System.getenv("QREAD_LIBRARY_BRIDGE_URL") ?: "http://127.0.0.1:9223").trimEnd('/')

    private val http = OkHttpClient.Builder()
        .connectTimeout(5, TimeUnit.SECONDS)
        .readTimeout(90, TimeUnit.SECONDS)
        .writeTimeout(180, TimeUnit.SECONDS)
        .build()

    private fun useDirect(): Boolean = directRoot.exists() && directRoot.isDirectory

    private fun enc(v: String?): String = URLEncoder.encode(v ?: "", "UTF-8")

    private fun req(pathAndQuery: String): Request.Builder =
        Request.Builder()
            .url("$bridgeBaseUrl$pathAndQuery")
            .header("X-QRead-Bridge", NasFsEngine.BRIDGE_TOKEN)

    fun health(): Map<String, Any> {
        if (useDirect()) {
            return mapOf("ok" to true, "mode" to "direct", "root" to "/vol4/1000/阅读")
        }
        return kotlin.runCatching {
            http.newCall(req("/health").get().build()).execute().use { resp ->
                if (resp.isSuccessful) {
                    mapOf("ok" to true, "mode" to "bridge", "root" to "/vol4/1000/阅读")
                } else {
                    mapOf("ok" to false, "error" to "HTTP ${resp.code}")
                }
            }
        }.getOrElse {
            mapOf("ok" to false, "error" to (it.message ?: "bridge unavailable"))
        }
    }

    @Suppress("UNCHECKED_CAST")
    fun list(relPath: String?, query: String?, recursive: Boolean): Map<String, Any> {
        if (useDirect()) {
            return NasFsEngine.listDirectory(directRoot, relPath, query, recursive)
        }
        val url = "/list?path=${enc(relPath)}&q=${enc(query)}&recursive=${if (recursive) "1" else "0"}"
        http.newCall(req(url).get().build()).execute().use { resp ->
            val txt = resp.body?.string().orEmpty()
            val root = gson.fromJson(txt, JsonObject::class.java)
            if (!resp.isSuccessful || root?.get("ok")?.asBoolean != true) {
                throw RuntimeException(root?.get("error")?.asString ?: "NAS 仓库服务未就绪")
            }
            val type = object : TypeToken<Map<String, Any>>() {}.type
            return gson.fromJson(root.get("data"), type)
        }
    }

    fun getMeta(relPath: String): NasFsEngine.MetaCache {
        if (useDirect()) {
            return NasFsEngine.extractMetadata(directRoot, NasFsEngine.resolveSafe(directRoot, relPath))
        }
        http.newCall(req("/meta?path=${enc(relPath)}").get().build()).execute().use { resp ->
            val txt = resp.body?.string().orEmpty()
            val root = gson.fromJson(txt, JsonObject::class.java)
            if (!resp.isSuccessful || root?.get("ok")?.asBoolean != true) {
                throw RuntimeException(root?.get("error")?.asString ?: "无法读取文件信息")
            }
            return gson.fromJson(root.get("data"), NasFsEngine.MetaCache::class.java)
        }
    }

    fun getChapters(relPath: String): List<BookChapter> {
        if (useDirect()) {
            return NasFsEngine.getChapters(directRoot, relPath)
        }
        http.newCall(req("/chapters?path=${enc(relPath)}").get().build()).execute().use { resp ->
            val txt = resp.body?.string().orEmpty()
            val root = gson.fromJson(txt, JsonObject::class.java)
            if (!resp.isSuccessful || root?.get("ok")?.asBoolean != true) {
                throw RuntimeException(root?.get("error")?.asString ?: "目录解析失败")
            }
            val type = object : TypeToken<List<BookChapter>>() {}.type
            return gson.fromJson(root.get("data"), type)
        }
    }

    fun getContent(relPath: String, chapterUrl: String?, chapterIndex: Int): String {
        if (useDirect()) {
            return NasFsEngine.getContent(directRoot, relPath, chapterUrl, chapterIndex)
        }
        val url = "/content?path=${enc(relPath)}&chapterUrl=${enc(chapterUrl)}&chapterIndex=$chapterIndex"
        http.newCall(req(url).get().build()).execute().use { resp ->
            val txt = resp.body?.string().orEmpty()
            val root = gson.fromJson(txt, JsonObject::class.java)
            if (!resp.isSuccessful || root?.get("ok")?.asBoolean != true) {
                throw RuntimeException(root?.get("error")?.asString ?: "正文读取失败")
            }
            return root.get("data")?.asString ?: ""
        }
    }

    fun getCover(relPath: String): Pair<String, ByteArray>? {
        if (useDirect()) {
            return NasFsEngine.getCover(directRoot, relPath)
        }
        return kotlin.runCatching {
            http.newCall(req("/cover?path=${enc(relPath)}").get().build()).execute().use { resp ->
                if (!resp.isSuccessful) return null
                val mime = resp.header("Content-Type") ?: "image/jpeg"
                val bytes = resp.body?.bytes() ?: return null
                mime to bytes
            }
        }.getOrNull()
    }

    fun getImage(relPath: String, entry: String): Pair<String, ByteArray>? {
        if (useDirect()) {
            return NasFsEngine.getImageBytes(directRoot, relPath, entry)
        }
        return kotlin.runCatching {
            http.newCall(req("/image?path=${enc(relPath)}&entry=${enc(entry)}").get().build()).execute().use { resp ->
                if (!resp.isSuccessful) return null
                val mime = resp.header("Content-Type") ?: "image/jpeg"
                val bytes = resp.body?.bytes() ?: return null
                mime to bytes
            }
        }.getOrNull()
    }

    fun download(relPath: String): Pair<String, ByteArray>? {
        if (useDirect()) {
            val f = NasFsEngine.resolveSafe(directRoot, relPath)
            if (!f.exists() || !f.isFile) return null
            return NasFsEngine.guessMime(f.name) to f.readBytes()
        }
        http.newCall(req("/download?path=${enc(relPath)}").get().build()).execute().use { resp ->
            if (!resp.isSuccessful) return null
            val mime = resp.header("Content-Type") ?: "application/octet-stream"
            val bytes = resp.body?.bytes() ?: return null
            return mime to bytes
        }
    }

    fun upload(relPath: String, bytes: ByteArray): Map<String, Any> {
        if (useDirect()) {
            return NasFsEngine.writeUpload(directRoot, relPath, bytes)
        }
        val body = bytes.toRequestBody("application/octet-stream".toMediaType())
        http.newCall(req("/upload?path=${enc(relPath)}").put(body).build()).execute().use { resp ->
            val txt = resp.body?.string().orEmpty()
            val root = gson.fromJson(txt, JsonObject::class.java)
            if (!resp.isSuccessful || root?.get("ok")?.asBoolean != true) {
                throw RuntimeException(root?.get("error")?.asString ?: "写入 NAS 仓库失败")
            }
            return mapOf("ok" to true, "path" to (root.get("path")?.asString ?: relPath), "size" to bytes.size)
        }
    }

    fun mkdir(relPath: String): Map<String, Any> {
        if (useDirect()) {
            return NasFsEngine.makeDir(directRoot, relPath)
        }
        val body = ByteArray(0).toRequestBody("application/octet-stream".toMediaType())
        http.newCall(req("/mkdir?path=${enc(relPath)}").post(body).build()).execute().use { resp ->
            val txt = resp.body?.string().orEmpty()
            val root = gson.fromJson(txt, JsonObject::class.java)
            if (!resp.isSuccessful || root?.get("ok")?.asBoolean != true) {
                throw RuntimeException(root?.get("error")?.asString ?: "创建目录失败")
            }
            return mapOf("ok" to true, "path" to (root.get("path")?.asString ?: relPath))
        }
    }

    fun delete(relPath: String): Map<String, Any> {
        if (useDirect()) {
            return NasFsEngine.deleteEntry(directRoot, relPath)
        }
        http.newCall(req("/delete?path=${enc(relPath)}").delete().build()).execute().use { resp ->
            val txt = resp.body?.string().orEmpty()
            val root = gson.fromJson(txt, JsonObject::class.java)
            if (!resp.isSuccessful || root?.get("ok")?.asBoolean != true) {
                throw RuntimeException(root?.get("error")?.asString ?: "删除失败")
            }
            return mapOf("ok" to true, "deleted" to (root.get("deleted")?.asBoolean ?: true))
        }
    }
}
