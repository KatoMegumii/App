package web.util

import book.appCtx
import book.model.Book
import book.model.BookChapter
import book.util.FileUtils
import book.util.MD5Utils
import java.io.File

object BigDataHelp {
    private val ruleDataDir = FileUtils.createFolderIfNotExist(appCtx.externalFiles, "cache")
    private val bookData = FileUtils.createFolderIfNotExist(ruleDataDir, "book")

    fun putChapterList(bookUrl: String, userid: String, value: List<BookChapter>?) {
        val md5BookUrl = MD5Utils.md5Encode(bookUrl)
        val file = "chapter.txt"
        if (value == null) {
            FileUtils.delete(FileUtils.getPath(bookData, userid, md5BookUrl, file), true)
        } else {
            val json = web.util.BookChapter.toBookChapterJson(value)
            val valueFile = FileUtils.createFileIfNotExist(bookData, userid, md5BookUrl, file)
            valueFile.writeText(json)
            val bookUrlFile = File(FileUtils.getPath(bookData, userid, md5BookUrl, "bookUrl.txt"))
            if (!bookUrlFile.exists()) {
                bookUrlFile.writeText(bookUrl)
            }
        }
    }

    fun getChapterList(bookUrl: String, userid: String): List<BookChapter>? {
        val md5BookUrl = MD5Utils.md5Encode(bookUrl)
        val valueFile = File(FileUtils.getPath(bookData, userid, md5BookUrl, "chapter.txt"))
        if (!valueFile.exists() || valueFile.length() == 0L) return null
        var list: List<BookChapter>? = null
        kotlin.runCatching {
            list = web.util.BookChapter.toBookChapterList(valueFile.readText())
        }.onFailure {
            it.printStackTrace()
        }
        return list
    }

    fun putBookContent(bookUrl: String, userid: String, index: Int, value: String?) {
        val md5BookUrl = MD5Utils.md5Encode(bookUrl)
        val file = "$index.txt"
        if (value == null) {
            FileUtils.delete(FileUtils.getPath(bookData, userid, md5BookUrl, "content", file), true)
        } else {
            val valueFile = FileUtils.createFileIfNotExist(bookData, userid, md5BookUrl, "content", file)
            valueFile.writeText(value)
            val bookUrlFile = File(FileUtils.getPath(bookData, userid, md5BookUrl, "bookUrl.txt"))
            if (!bookUrlFile.exists()) {
                bookUrlFile.writeText(bookUrl)
            }
        }
    }

    fun getBookContent(bookUrl: String, userid: String, index: Int): String? {
        val md5BookUrl = MD5Utils.md5Encode(bookUrl)
        val valueFile = File(FileUtils.getPath(bookData, userid, md5BookUrl, "content", "$index.txt"))
        if (!valueFile.exists() || valueFile.length() == 0L) return null
        return valueFile.readText()
    }

    fun putBookInfo(bookUrl: String, userid: String, value: Book?) {
        val md5BookUrl = MD5Utils.md5Encode(bookUrl)
        val file = "info.txt"
        if (value == null) {
            FileUtils.delete(FileUtils.getPath(bookData, userid, md5BookUrl, file), true)
        } else {
            val json = web.util.Book.toBookJson(value)
            val valueFile = FileUtils.createFileIfNotExist(bookData, userid, md5BookUrl, file)
            valueFile.writeText(json)
            val bookUrlFile = File(FileUtils.getPath(bookData, userid, md5BookUrl, "bookUrl.txt"))
            if (!bookUrlFile.exists()) {
                bookUrlFile.writeText(bookUrl)
            }
        }
    }

    fun getBookInfo(bookUrl: String, userid: String): Book? {
        val md5BookUrl = MD5Utils.md5Encode(bookUrl)
        val valueFile = File(FileUtils.getPath(bookData, userid, md5BookUrl, "info.txt"))
        if (!valueFile.exists() || valueFile.length() == 0L) return null
        var book: Book? = null
        kotlin.runCatching {
            book = web.util.Book.toBook(valueFile.readText())
        }.onFailure {
            it.printStackTrace()
        }
        return book
    }

    fun removeAllBookContent(bookUrl: String, userid: String) {
        val md5BookUrl = MD5Utils.md5Encode(bookUrl)
        FileUtils.delete(FileUtils.getPath(bookData, userid, md5BookUrl, "content"), true)
    }

    fun removeBookAllCache(bookUrl: String, userid: String) {
        val md5BookUrl = MD5Utils.md5Encode(bookUrl)
        FileUtils.delete(FileUtils.getPath(bookData, userid, md5BookUrl), true)
    }
}
