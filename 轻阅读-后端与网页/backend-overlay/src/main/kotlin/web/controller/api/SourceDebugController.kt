package web.controller.api

import book.WBook.Debugger
import book.webBook.WBook
import kotlinx.coroutines.runBlocking
import org.noear.solon.annotation.Body
import org.noear.solon.annotation.Controller
import org.noear.solon.annotation.Mapping
import org.noear.solon.core.util.DataThrowable
import org.noear.solon.web.cors.annotation.CrossOrigin
import web.response.JsonResponse
import web.response.NOT_BANK
import web.util.CdpWebViewClient

/**
 * 提供同步 HTTP 书源调试接口（支持按已保存 URL 或直接传未保存的 sourceJson 调试），
 * 方便客户端和 AI 调试工具直接获取结构化调试日志并实时迭代书源规则；
 * 同时提供 Headless Chromium (CDP) 状态探测接口。
 */
@Controller
@Mapping(routepath)
@CrossOrigin(origins = "*")
open class SourceDebugController : BaseController() {

    class DebugSourceRequest {
        var url: String? = null
        var key: String? = null
        var sourceJson: String? = null
    }

    @Mapping("/debugSource")
    open fun debugSource(
        accessToken: String?,
        @Body req: DebugSourceRequest?
    ) = runBlocking {
        val user = getuserbytocken(accessToken)
        val key = req?.key?.trim().orEmpty()
        if (key.isBlank()) {
            throw DataThrowable().data(JsonResponse(false, "请输入搜索关键词或书籍链接"))
        }
        val rawJson: String = if (!req?.sourceJson.isNullOrBlank()) {
            req!!.sourceJson!!.trim()
        } else {
            val srcUrl = req?.url?.trim().orEmpty()
            if (srcUrl.isBlank()) {
                throw DataThrowable().data(JsonResponse(false, NOT_BANK))
            }
            val bookSource = if (user.source == 2) {
                userBookSourceMapper.getBookSource(srcUrl, user.id!!)?.toBaseSource()
            } else {
                bookSourceMapper.getBookSource(srcUrl)?.toBaseSource()
            } ?: throw DataThrowable().data(JsonResponse(false, "未找到对应书源"))
            bookSource.json
        }

        val logs = mutableListOf<String>()
        val startMs = System.currentTimeMillis()
        var success = true
        var errorMsg = ""
        val debugger = Debugger { msg ->
            synchronized(logs) {
                logs.add(msg)
            }
        }
        runCatching {
            val webBook = WBook(rawJson, user.id!!, accessToken, true)
            debugger.startDebug(webBook, key)
        }.onFailure { err ->
            success = false
            errorMsg = err.message ?: err.javaClass.simpleName
            synchronized(logs) {
                logs.add("× 调试异常: $errorMsg")
            }
        }
        val elapsedMs = System.currentTimeMillis() - startMs
        JsonResponse(true).Data(
            mapOf(
                "success" to success,
                "errorMsg" to errorMsg,
                "elapsedMs" to elapsedMs,
                "cdpAvailable" to CdpWebViewClient.isAvailable(),
                "logs" to logs
            )
        )
    }

    @Mapping("/cdpStatus")
    open fun cdpStatus(accessToken: String?) = run {
        getuserbytocken(accessToken)
        val ok = CdpWebViewClient.isAvailable(force = true)
        JsonResponse(true).Data(
            mapOf(
                "available" to ok,
                "endpoint" to CdpWebViewClient.baseUrl(),
                "userAgent" to if (ok) CdpWebViewClient.getUserAgent() else ""
            )
        )
    }
}
