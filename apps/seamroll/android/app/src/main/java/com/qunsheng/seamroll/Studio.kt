package com.qunsheng.seamroll

import android.app.Activity
import android.app.Application
import android.app.PendingIntent
import android.content.*
import android.graphics.*
import android.net.Uri
import android.provider.MediaStore
import android.util.AtomicFile
import androidx.compose.runtime.*
import androidx.core.content.FileProvider
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.google.android.play.core.review.ReviewManagerFactory
import kotlinx.coroutines.*
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import java.io.File
import java.util.*

val languages = listOf("en","zh-Hant","zh-Hans","ja","ko","de","fr","es","pt-BR","it")
val languageNames = listOf("English","繁體中文","简体中文","日本語","한국어","Deutsch","Français","Español","Português (Brasil)","Italiano")
val formats = listOf("png","jpeg","pdf")

class Disk(private val context: Context) {
    val base = File(context.noBackupFilesDir,"Roll").apply { mkdirs() }
    private val session = AtomicFile(File(base,"session.json"))
    val cache = File(context.cacheDir,"exports").apply { mkdirs() }
    fun output(kind: String) = File(cache,"SeamRoll-${UUID.randomUUID()}."+(if (kind=="jpeg") "jpg" else kind))
    fun save(roll: Roll) {
        val data = Json.encodeToString(roll).toByteArray()
        val out = session.startWrite()
        try { out.write(data); session.finishWrite(out) }
        catch (e: Exception) { session.failWrite(out); throw e }
    }
    fun restore(): Roll? = if (session.baseFile.exists()) Json.decodeFromString<Roll>(session.readFully().decodeToString()) else null
    fun cleanup(roll: Roll) {
        val keep = roll.frames.map { it.id }.toSet()
        base.listFiles()?.filter { it.name.length==36 && it.name !in keep }?.forEach { it.delete() }
    }
    fun matchAndSave(next: Roll,uris: List<Uri>): Roll {
        val imported = mutableListOf<Frame>()
        try {
            uris.mapTo(imported,::importFrame)
            val result = next.copy(frames=next.frames+imported).match(::load)
            save(result)
            return result
        } catch (e: Exception) {
            // A later file can fail after earlier copies have already decoded.
            imported.forEach { File(base,it.id).delete() }
            throw e
        }
    }
    fun importFrame(uri: Uri): Frame {
        val id = UUID.randomUUID().toString()
        val file = File(base,id)
        try {
            checkNotNull(context.contentResolver.openInputStream(uri)).use { input ->
                file.outputStream().use { input.copyTo(it) }
            }
            val image = decode(Frame(id,0,0))
            try { return Frame(id,image.width,image.height) }
            finally { image.recycle() }
        } catch (e: Exception) {
            file.delete()
            throw e
        }
    }
    fun load(frame: Frame): Bitmap = decode(frame)
    fun decode(frame: Frame,side: Int = 100000): Bitmap {
        val source = if (frame.isSample) ImageDecoder.createSource(context.assets,frame.id+".png")
            else ImageDecoder.createSource(File(base,frame.id))
        return ImageDecoder.decodeBitmap(source) { decoder,info,_ ->
            val w = info.size.width
            val h = info.size.height
            require(maxOf(w,h)<=100000 && w.toLong()*h<=32000000)
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.isMutableRequired = true
            decoder.setTargetColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
            val ratio = side.toDouble()/maxOf(w,h)
            if (ratio<1) decoder.setTargetSize(maxOf(1,(w*ratio).toInt()),maxOf(1,(h*ratio).toInt()))
        }
    }
    fun photos(file: File,mime: String) {
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME,file.name)
            put(MediaStore.Images.Media.MIME_TYPE,mime)
            put(MediaStore.Images.Media.RELATIVE_PATH,"Pictures/SeamRoll")
            put(MediaStore.Images.Media.IS_PENDING,1)
        }
        val uri = checkNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values))
        try {
            resolver.openOutputStream(uri)!!.use { out -> file.inputStream().use { it.copyTo(out) } }
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING,0)
            check(resolver.update(uri,values,null,null)>0)
        } catch (e: Exception) { resolver.delete(uri,null,null); throw e }
    }
}

// The system invokes this one-shot sender only after a target is selected.
// Persist the receipt even if the process is recreated while the chooser is up.
class ShareSelected : BroadcastReceiver() {
    override fun onReceive(context: Context,intent: Intent) {
        val prefs = context.getSharedPreferences("studio",Context.MODE_PRIVATE)
        prefs.edit().putInt("receipts",prefs.getInt("receipts",0)+1).apply()
    }
}

class Studio(val app: Application) : AndroidViewModel(app) {
    val disk = Disk(app)
    val store = Store(app)
    private val storage = Json { encodeDefaults = true }
    private val prefs = app.getSharedPreferences("studio",Context.MODE_PRIVATE)
    var usage by mutableStateOf(Json.decodeFromString<Usage>(prefs.getString("usage","{}")!!))
    var roll by mutableStateOf(Roll())
    var busy by mutableStateOf(false)
    var selected by mutableIntStateOf(0)
    var seam by mutableStateOf<Int?>(null)
    var panel by mutableStateOf("")
    var message by mutableStateOf<String?>(null)
    var preset by mutableStateOf<String?>(null)
    private var since: Long? = null
    private val locale = Locale.getDefault()
    private val initial = when (locale.language) {
        "zh" -> if (locale.script=="Hant" || locale.country in listOf("TW","HK","MO")) "zh-Hant" else "zh-Hans"
        "pt" -> "pt-BR"
        else -> locale.language.takeIf { it in languages } ?: "en"
    }
    var lang by mutableStateOf(prefs.getString("language",initial)!!)
        private set
    var format by mutableStateOf(prefs.getString("format","png")!!)
        private set
    fun language(tag: String) { lang = tag; prefs.edit().putString("language",tag).apply() }
    fun choose(key: String) { format = key; prefs.edit().putString("format",key).apply() }
    private val localized = mutableMapOf<String,Context>()
    private val strings = mutableMapOf<String,Int>()
    fun t(key: String): String {
        val tag = lang
        val context = localized.getOrPut(tag) {
            val config = android.content.res.Configuration(app.resources.configuration)
            config.setLocale(Locale.forLanguageTag(tag))
            app.createConfigurationContext(config)
        }
        val id = strings.getOrPut(key) {
            app.resources.getIdentifier("sr_"+key.lowercase(Locale.ROOT),"string",app.packageName)
        }
        if (id == 0) return ""
        return context.getString(id)
    }
    fun count() = "${roll.frames.size} "+t(if (roll.frames.size==1) "frame" else "frames")
    init {
        disk.cache.listFiles()?.filter { System.currentTimeMillis()-it.lastModified()>86400000L }?.forEach { it.delete() }
        try {
            val restored = disk.restore()
            if (restored!=null) { roll=restored; disk.cleanup(roll) } else demo("chat")
        } catch (_: Exception) { message="failure" }
    }
    private fun recordTime(on: Boolean,now: Long) {
        since?.let { usage = usage.copy(active=usage.active+maxOf(0,now-it)) }
        since = if (on) now else null
    }
    fun active(on: Boolean) {
        recordTime(on,System.currentTimeMillis())
        prefs.edit().putString("usage",storage.encodeToString(usage)).apply()
        if (on) store.refresh()
    }
    override fun onCleared() { store.close() }
    fun update(next: Roll,select: Int = 0,uris: List<Uri> = emptyList()) {
        if (busy) return
        busy = true
        seam = null
        viewModelScope.launch {
            try {
                val result = withContext(Dispatchers.IO) {
                    val r = disk.matchAndSave(next,uris)
                    disk.cleanup(r)
                    r
                }
                selected = select.coerceIn(0,maxOf(0,result.frames.lastIndex))
                roll = result
            } catch (_: Exception) { message = if (uris.isEmpty()) "failure" else "importError" }
            finally { busy = false }
        }
    }
    fun importing(uris: List<Uri>) {
        if (uris.isEmpty()) return
        val next = if (roll.isSample) Roll(horizontal=roll.horizontal,strip=roll.strip) else roll
        update(next,next.frames.size,uris)
    }
    fun demo(name: String) {
        val wide = name=="wide"
        val frames = List(if (wide) 3 else 4) {
            Frame(name+it,if (wide) 1230 else 720,if (wide) 720 else 1230,true)
        }
        update(Roll(frames,wide,roll.strip))
    }
    fun edit(next: Roll) {
        roll = next
        try { disk.save(next) } catch (_: Exception) { message="failure" }
    }
    fun bars(frame: Frame,change: MutableList<Bar>.()->Unit) {
        val frames = roll.frames.toMutableList()
        val current = frames.getOrNull(selected) ?: return
        if (current.id!=frame.id || current.bars.size!=frame.bars.size) return
        frames[selected] = current.copy(bars=current.bars.toMutableList().apply(change))
        edit(roll.copy(frames=frames))
    }
    fun move(action: String) {
        val frames = roll.frames.toMutableList()
        var index = selected
        if (index !in frames.indices) return
        when (action) {
            "reverse" -> { frames.reverse(); index = frames.lastIndex-selected }
            "remove" -> frames.removeAt(index)
            else -> {
                index += if (action=="left") -1 else 1
                if (index !in frames.indices) return
                Collections.swap(frames,selected,index)
            }
        }
        update(roll.copy(frames=frames),index)
    }
    fun collectShares(activity: Activity) {
        val count = prefs.getInt("receipts",0)
        if (count>0) complete(activity,count)
    }
    private fun complete(activity: Activity,count: Int) {
        val now = System.currentTimeMillis()
        recordTime(since!=null,now)
        val previousReview = usage.lastReview
        usage = usage.completed(false,now,count)
        prefs.edit().putString("usage",storage.encodeToString(usage)).remove("receipts").apply()
        if (usage.lastReview!=previousReview) {
            val manager = ReviewManagerFactory.create(app)
            manager.requestReviewFlow().addOnSuccessListener(activity) { manager.launchReviewFlow(activity,it) }
        }
    }
    fun export(activity: Activity,kind: String,save: Boolean,card: Bitmap? = null) {
        if (busy) return
        val snapshot = roll
        if (card==null && !usage.allowed(snapshot.isSample,store.pro)) { panel="paywall"; return }
        busy=true
        viewModelScope.launch {
            try {
                val file = disk.output(kind)
                val mime = if (kind=="pdf") "application/pdf" else "image/$kind"
                withContext(Dispatchers.IO) {
                    val engine = Exporter(snapshot,disk::load)
                    when {
                        card!=null -> file.outputStream().use { check(card.compress(Bitmap.CompressFormat.PNG,100,it)) }
                        kind=="jpeg" -> engine.jpeg(file)
                        kind=="pdf" -> engine.pdf(file)
                        else -> engine.png(file)
                    }
                    if (save) disk.photos(file,mime)
                }
                if (!save) {
                    val uri = FileProvider.getUriForFile(app,"com.qunsheng.seamroll.files",file)
                    val send = Intent(Intent.ACTION_SEND).setType(mime).putExtra(Intent.EXTRA_STREAM,uri)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    val chooser = if (card!=null || snapshot.isSample) Intent.createChooser(send,null)
                    else {
                        val receipt = Intent(app,ShareSelected::class.java).setAction(file.name)
                        val flags = PendingIntent.FLAG_ONE_SHOT or PendingIntent.FLAG_IMMUTABLE
                        val pending = PendingIntent.getBroadcast(app,0,receipt,flags)
                        Intent.createChooser(send,null,pending.intentSender)
                    }
                    activity.startActivity(chooser)
                } else {
                    message="saved"
                    if (card==null && !snapshot.isSample) complete(activity,1)
                }
                panel=""
            } catch (_: Exception) { message="failure" }
            finally { busy=false }
        }
    }
}
