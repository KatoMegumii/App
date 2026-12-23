package web.controller.api

import book.appCtx
import book.model.Book
import book.util.FileUtils
import book.webBook.localBook.EpubFile
import book.webBook.localBook.LocalBook
import org.noear.solon.annotation.Controller
import org.noear.solon.annotation.Inject
import org.noear.solon.annotation.Mapping
import org.noear.solon.core.handle.UploadedFile
import org.noear.solon.core.util.DataThrowable
import org.noear.solon.web.cors.annotation.CrossOrigin
import web.mapper.BooklistMapper
import web.model.Booklist
import web.response.*
import web.util.cache.getlocalpath
import web.util.hash.Md5
import java.io.File
import java.net.URLDecoder
import kotlin.concurrent.thread

@Controller
@Mapping(routepath)
@CrossOrigin(origins = "*")
open class LocalBookController:BaseController() {

    private val imagesDir = FileUtils.createFolderIfNotExist(appCtx.externalFiles, "assets","images")

    @Inject
    lateinit var booklistMapper: BooklistMapper


    @Mapping("/importBookPreview")
    open fun importBookPreview(accessToken:String?, file: UploadedFile?)=run{
        if(file == null) throw DataThrowable().data(JsonResponse(false, NOT_BANK))
        if (file.isEmpty) {
            throw DataThrowable().data(JsonResponse(false, NOT_BANK))
        }
        val user=getuserbytocken(accessToken)
        if(user.AllowUpTxt != true) {
            throw DataThrowable().data(JsonResponse(false,NOT_ALLOW_TXT))
        }
        val lowerName = file.name.lowercase()
        if(!lowerName.endsWith(".txt") && !lowerName.endsWith(".epub") && !lowerName.endsWith(".cbz") && !lowerName.endsWith(".zip")){
            throw DataThrowable().data(JsonResponse(false, "仅支持上传 TXT / EPUB / CBZ / ZIP 格式"))
        }
        var f1=file.name
        kotlin.runCatching {
            f1= URLDecoder.decode( f1, "UTF-8" )
        }
        val unifiedPath = f1.replace("\\", "/")
        f1= unifiedPath.substringAfterLast('/').replace("..", "_").replace(Regex("[\\r\\n]"), "").trim()
        if (f1.isBlank()) {
            throw DataThrowable().data(JsonResponse(false, NOT_BANK))
        }
        val  uploadDir = getlocalpath(user.username?:"")
        val ufile= File(uploadDir)
        if(!ufile.exists()){ufile.mkdirs()}
        val localpath= "$uploadDir/$f1"
        EpubFile.evict(localpath)
        val  uploadedFile =  File(localpath)
        uploadedFile.writeBytes(file.contentAsBytes)
        val book = Book.initLocalBook(localpath, localpath, "")
        val chapters = LocalBook.getChapterList(book)
        val booklist= Booklist().create().bookto(book)
        booklistMapper.getbook(user.id!!,book.bookUrl)?.let {
           // booklist.durChapterTime=it.durChapterTime
            booklist.durChapterTitle=it.durChapterTitle
            booklist.durChapterPos=it.durChapterPos
            booklist.durChapterIndex=it.durChapterIndex
            booklistMapper.deleteById(it.id)
        }
        booklist.originName = when {
            lowerName.endsWith(".cbz") || lowerName.endsWith(".zip") -> "本地 · 漫画"
            lowerName.endsWith(".epub") -> "本地 · EPUB"
            else -> "本地 · TXT"
        }
        if (lowerName.endsWith(".cbz") || lowerName.endsWith(".zip")) {
            booklist.type = 2
            if (booklist.bookgroup.isNullOrBlank()) booklist.bookgroup = "漫画"
        }
        booklist.userid=user.id
        booklist.lastCheckTime=System.currentTimeMillis()
        booklist.lastCheckCount=chapters.size
        booklist.totalChapterNum=chapters.size
        booklist.latestChapterTitle=chapters.lastOrNull()?.title ?: ""
        booklist.latestChapterTime=System.currentTimeMillis()
        booklistMapper.insert(booklist)
        web.notification.Book.sendNotification(user)
        thread {
            ReadController.removeChapterListbycache(book.bookUrl,user.id!!)
            ReadController.removeallBookContentbycache(book.bookUrl,user.id!!)
            ReadController.setChapterListbycache(book.bookUrl,chapters,user.id!!)
        }
        return@run JsonResponse(true,SUCCESS).Data(mapOf("books" to book,"chapters" to chapters))
    }

    @Mapping("/uploadimage")
    open fun  uploadimage(accessToken:String?, file: UploadedFile?)= run{
        if(file == null) throw DataThrowable().data(JsonResponse(false, NOT_BANK))
        if (file.isEmpty) {
            throw DataThrowable().data(JsonResponse(false, NOT_BANK))
        }
        val fb=file.contentAsBytes;
        val f1="${Md5(fb)}.png"
        val valueFile = FileUtils.createFileIfNotExist(imagesDir,f1)
        valueFile.writeBytes(fb)
        JsonResponse(true).Data("http//assets/images/"+f1)
    }

}