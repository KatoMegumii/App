package web.util

import com.google.gson.Gson
import com.google.gson.JsonObject
import com.google.gson.JsonParser
import com.google.gson.reflect.TypeToken
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import okhttp3.*
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import org.slf4j.LoggerFactory
import java.net.URI
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

/**
 * 零额外依赖的 Chrome DevTools Protocol (CDP) 无头浏览器客户端。
 * 通过 NAS 本机运行的 chromedp/headless-shell (默认 http://127.0.0.1:9222)
 * 直接执行 Legado WebView 书源渲染、webJs 脚本、资源 URL 嗅探与 Cookie 同步。
 */
object CdpWebViewClient {
    private val logger = LoggerFactory.getLogger(CdpWebViewClient::class.java)
    private val gson = Gson()
    private val semaphore = Semaphore(4)

    private val httpClient = OkHttpClient.Builder()
        .connectTimeout(5, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .writeTimeout(15, TimeUnit.SECONDS)
        .build()

    @Volatile
    private var lastCheckTime = 0L

    @Volatile
    private var lastAvailable = false

    @Volatile
    private var cachedUa: String = ""

    data class WebViewResult(
        val finalUrl: String,
        val body: String,
        val cookies: String = ""
    )

    fun baseUrl(): String {
        val raw = System.getenv("CDP_URL")
            ?: System.getProperty("cdp.url")
            ?: "http://127.0.0.1:9222"
        return raw.trim().trimEnd('/')
    }

    fun isAvailable(force: Boolean = false): Boolean {
        val now = System.currentTimeMillis()
        val ttl = if (lastAvailable) 30_000L else 10_000L
        if (!force && now - lastCheckTime < ttl) {
            return lastAvailable
        }
        val ok = kotlin.runCatching {
            val req = Request.Builder().url("${baseUrl()}/json/version").get().build()
            httpClient.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@runCatching false
                val text = resp.body?.string().orEmpty()
                val obj = JsonParser.parseString(text).asJsonObject
                val ua = obj.get("User-Agent")?.asString.orEmpty()
                if (ua.isNotEmpty()) {
                    cachedUa = ua.replace("HeadlessChrome/", "Chrome/")
                }
                true
            }
        }.getOrDefault(false)
        lastAvailable = ok
        lastCheckTime = now
        return ok
    }

    fun getUserAgent(): String {
        if (cachedUa.isEmpty()) isAvailable()
        return cachedUa.ifEmpty {
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"
        }
    }

    private fun parseHeaderMap(headerJson: String): Map<String, String> {
        if (headerJson.isBlank()) return emptyMap()
        return kotlin.runCatching {
            val type = object : TypeToken<Map<String, Any?>>() {}.type
            val map: Map<String, Any?> = gson.fromJson(headerJson, type) ?: emptyMap()
            map.entries.mapNotNull { (k, v) ->
                if (k.isBlank() || v == null) null else k to v.toString()
            }.toMap()
        }.getOrDefault(emptyMap())
    }

    private fun rewriteWsUrl(rawWsUrl: String): String {
        return kotlin.runCatching {
            val base = URI(baseUrl())
            val ws = URI(rawWsUrl)
            val scheme = if (base.scheme.equals("https", true)) "wss" else "ws"
            val port = if (base.port > 0) ":${base.port}" else ""
            "$scheme://${base.host}$port${ws.rawPath}${if (ws.rawQuery != null) "?${ws.rawQuery}" else ""}"
        }.getOrDefault(rawWsUrl)
    }

    private fun createTarget(): Pair<String, String>? {
        val targetUrl = "${baseUrl()}/json/new?about:blank"
        val putReq = Request.Builder()
            .url(targetUrl)
            .put("".toRequestBody("text/plain".toMediaType()))
            .build()
        val respText = kotlin.runCatching {
            httpClient.newCall(putReq).execute().use { r ->
                if (r.isSuccessful) r.body?.string() else null
            }
        }.getOrNull() ?: kotlin.runCatching {
            val getReq = Request.Builder().url(targetUrl).get().build()
            httpClient.newCall(getReq).execute().use { r ->
                if (r.isSuccessful) r.body?.string() else null
            }
        }.getOrNull() ?: return null

        val obj = JsonParser.parseString(respText).asJsonObject
        val id = obj.get("id")?.asString ?: return null
        val wsUrl = obj.get("webSocketDebuggerUrl")?.asString ?: return null
        return id to rewriteWsUrl(wsUrl)
    }

    private fun closeTarget(targetId: String) {
        kotlin.runCatching {
            val req = Request.Builder().url("${baseUrl()}/json/close/$targetId").get().build()
            httpClient.newCall(req).execute().close()
        }
    }

    suspend fun fetch(
        html: String?,
        url: String?,
        js: String?,
        headerJson: String = "",
        body: String = "",
        urlRegex: String = "",
        overrideUrlRegex: String = "",
        timeoutMs: Long = 22_000L
    ): WebViewResult? = semaphore.withPermit {
        if (!isAvailable()) return@withPermit null
        val (targetId, wsUrl) = createTarget() ?: return@withPermit null

        val idSeq = AtomicInteger(1)
        val pending = ConcurrentHashMap<Int, CompletableDeferred<JsonObject>>()
        val loadFired = CompletableDeferred<Unit>()
        val sniffedUrl = CompletableDeferred<String>()
        val wsOpen = CompletableDeferred<WebSocket>()
        val regexPattern = urlRegex.takeIf { it.isNotBlank() }?.let {
            kotlin.runCatching { Regex(it) }.getOrNull()
        }
        val overridePattern = overrideUrlRegex.takeIf { it.isNotBlank() }?.let {
            kotlin.runCatching { Regex(it) }.getOrNull()
        }

        val listener = object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                wsOpen.complete(webSocket)
            }

            override fun onMessage(webSocket: WebSocket, text: String) {
                kotlin.runCatching {
                    val obj = JsonParser.parseString(text).asJsonObject
                    if (obj.has("id")) {
                        val cid = obj.get("id").asInt
                        pending.remove(cid)?.complete(obj)
                    } else if (obj.has("method")) {
                        val method = obj.get("method").asString
                        when (method) {
                            "Page.loadEventFired", "Page.frameStoppedLoading" -> {
                                if (!loadFired.isCompleted) loadFired.complete(Unit)
                            }
                            "Network.requestWillBeSent" -> {
                                val reqUrl = obj.getAsJsonObject("params")
                                    ?.getAsJsonObject("request")
                                    ?.get("url")?.asString.orEmpty()
                                if (reqUrl.isNotEmpty() && !sniffedUrl.isCompleted) {
                                    if ((regexPattern != null && regexPattern.containsMatchIn(reqUrl)) ||
                                        (overridePattern != null && overridePattern.containsMatchIn(reqUrl))
                                    ) {
                                        sniffedUrl.complete(reqUrl)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                if (!wsOpen.isCompleted) wsOpen.completeExceptionally(t)
                pending.values.forEach { it.completeExceptionally(t) }
                pending.clear()
            }
        }

        var ws: WebSocket? = null
        try {
            val req = Request.Builder().url(wsUrl).build()
            ws = httpClient.newWebSocket(req, listener)
            val activeWs = withTimeout(5_000L) { wsOpen.await() }

            suspend fun sendCmd(method: String, params: Map<String, Any?> = emptyMap()): JsonObject? {
                val cid = idSeq.getAndIncrement()
                val def = CompletableDeferred<JsonObject>()
                pending[cid] = def
                val payload = mapOf("id" to cid, "method" to method, "params" to params)
                activeWs.send(gson.toJson(payload))
                return withTimeoutOrNull(10_000L) { def.await() }
            }

            sendCmd("Page.enable")
            sendCmd("Network.enable")
            sendCmd("Runtime.enable")

            // 反检测脚本：隐藏 webdriver 特征
            sendCmd(
                "Page.addScriptToEvaluateOnNewDocument",
                mapOf(
                    "source" to """
                        Object.defineProperty(navigator, 'webdriver', { get: () => undefined });
                        window.chrome = window.chrome || { runtime: {} };
                    """.trimIndent()
                )
            )

            val headers = parseHeaderMap(headerJson)
            val ua = headers.entries.firstOrNull { it.key.equals("User-Agent", true) }?.value
                ?: getUserAgent()
            sendCmd("Emulation.setUserAgentOverride", mapOf("userAgent" to ua))

            val extraHeaders = headers.filterKeys {
                !it.equals("User-Agent", true) && !it.equals("Cookie", true) && !it.equals("Host", true)
            }
            if (extraHeaders.isNotEmpty()) {
                sendCmd("Network.setExtraHTTPHeaders", mapOf("headers" to extraHeaders))
            }

            // 注入 Cookie
            val cookieStr = headers.entries.firstOrNull { it.key.equals("Cookie", true) }?.value.orEmpty()
            val targetUrl = url?.trim().orEmpty()
            if (cookieStr.isNotBlank() && targetUrl.startsWith("http", true)) {
                cookieStr.split(";").forEach { pair ->
                    val idx = pair.indexOf('=')
                    if (idx > 0) {
                        val k = pair.substring(0, idx).trim()
                        val v = pair.substring(idx + 1).trim()
                        if (k.isNotEmpty()) {
                            sendCmd(
                                "Network.setCookie",
                                mapOf("url" to targetUrl, "name" to k, "value" to v)
                            )
                        }
                    }
                }
            }

            // 导航或加载 HTML
            if (!html.isNullOrBlank()) {
                val frameTree = sendCmd("Page.getFrameTree")
                val frameId = frameTree?.getAsJsonObject("result")
                    ?.getAsJsonObject("frameTree")
                    ?.getAsJsonObject("frame")
                    ?.get("id")?.asString
                if (!frameId.isNullOrBlank()) {
                    sendCmd("Page.setDocumentContent", mapOf("frameId" to frameId, "html" to html))
                }
                delay(400)
            } else if (targetUrl.isNotEmpty()) {
                if (body.isNotBlank()) {
                    // POST 请求：先切到同源或直接用 fetch 注入结果
                    val ct = headers.entries.firstOrNull { it.key.equals("Content-Type", true) }?.value
                        ?: "application/x-www-form-urlencoded"
                    val origin = kotlin.runCatching {
                        val u = URI(targetUrl)
                        "${u.scheme}://${u.authority}"
                    }.getOrDefault(targetUrl)
                    sendCmd("Page.navigate", mapOf("url" to origin))
                    withTimeoutOrNull(8_000L) { loadFired.await() }
                    val postScript = """
                        (async () => {
                          const r = await fetch(${gson.toJson(targetUrl)}, {
                            method: 'POST',
                            credentials: 'include',
                            headers: { 'Content-Type': ${gson.toJson(ct)} },
                            body: ${gson.toJson(body)}
                          });
                          return await r.text();
                        })()
                    """.trimIndent()
                    val evalResp = sendCmd(
                        "Runtime.evaluate",
                        mapOf("expression" to postScript, "awaitPromise" to true, "returnByValue" to true)
                    )
                    val postText = evalResp?.getAsJsonObject("result")
                        ?.getAsJsonObject("result")
                        ?.get("value")?.asString.orEmpty()
                    if (postText.isNotEmpty() && js.isNullOrBlank()) {
                        return@withPermit WebViewResult(targetUrl, postText)
                    }
                } else {
                    sendCmd("Page.navigate", mapOf("url" to targetUrl))
                    withTimeoutOrNull(timeoutMs) {
                        if (regexPattern != null || overridePattern != null) {
                            // 等待嗅探命中或页面加载完成
                            val winner = CompletableDeferred<Unit>()
                            val j1 = launch { loadFired.await(); delay(1200); winner.complete(Unit) }
                            val j2 = launch { sniffedUrl.await(); winner.complete(Unit) }
                            winner.await()
                            j1.cancel()
                            j2.cancel()
                        } else {
                            loadFired.await()
                        }
                    }
                }
            }

            if (sniffedUrl.isCompleted) {
                return@withPermit WebViewResult(targetUrl, sniffedUrl.await())
            }

            // 等待 SPA / JS 挑战跳转稳定
            delay(700)
            for (i in 0 until 4) {
                val titleResp = sendCmd(
                    "Runtime.evaluate",
                    mapOf("expression" to "document.title || ''", "returnByValue" to true)
                )
                val title = titleResp?.getAsJsonObject("result")
                    ?.getAsJsonObject("result")
                    ?.get("value")?.asString.orEmpty().lowercase()
                if (title.contains("just a moment") ||
                    title.contains("checking") ||
                    title.contains("请稍候") ||
                    title.contains("安全验证")
                ) {
                    delay(1500)
                } else {
                    break
                }
            }

            // 执行 webJs（若返回非空字符串则按 Legado 规范直接返回该值）
            var resultBody = ""
            if (!js.isNullOrBlank()) {
                val evalResp = sendCmd(
                    "Runtime.evaluate",
                    mapOf("expression" to js, "awaitPromise" to true, "returnByValue" to true)
                )
                val valEl = evalResp?.getAsJsonObject("result")
                    ?.getAsJsonObject("result")
                    ?.get("value")
                if (valEl != null && !valEl.isJsonNull) {
                    resultBody = if (valEl.isJsonPrimitive) valEl.asString else gson.toJson(valEl)
                }
            }

            if (resultBody.isBlank()) {
                val htmlResp = sendCmd(
                    "Runtime.evaluate",
                    mapOf(
                        "expression" to "document.documentElement ? document.documentElement.outerHTML : ''",
                        "returnByValue" to true
                    )
                )
                resultBody = htmlResp?.getAsJsonObject("result")
                    ?.getAsJsonObject("result")
                    ?.get("value")?.asString.orEmpty()
            }

            val locResp = sendCmd(
                "Runtime.evaluate",
                mapOf("expression" to "window.location.href || ''", "returnByValue" to true)
            )
            val finalUrl = locResp?.getAsJsonObject("result")
                ?.getAsJsonObject("result")
                ?.get("value")?.asString?.takeIf { it.startsWith("http", true) }
                ?: targetUrl

            // 回收最新 Cookie
            var outCookies = ""
            val cookieResp = sendCmd("Network.getCookies", mapOf("urls" to listOf(finalUrl)))
            val cookieArr = cookieResp?.getAsJsonObject("result")?.getAsJsonArray("cookies")
            if (cookieArr != null && cookieArr.size() > 0) {
                outCookies = cookieArr.mapNotNull { el ->
                    val o = el.asJsonObject
                    val n = o.get("name")?.asString ?: return@mapNotNull null
                    val v = o.get("value")?.asString ?: ""
                    "$n=$v"
                }.joinToString("; ")
            }

            logger.info("CDP WebView 渲染完成: url=$finalUrl, len=${resultBody.length}")
            WebViewResult(finalUrl = finalUrl, body = resultBody, cookies = outCookies)
        } catch (e: Exception) {
            logger.warn("CDP WebView 执行异常: url=$url, err=${e.message}")
            null
        } finally {
            kotlin.runCatching { ws?.close(1000, "done") }
            closeTarget(targetId)
        }
    }
}
