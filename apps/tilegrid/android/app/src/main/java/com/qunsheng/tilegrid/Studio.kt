package com.qunsheng.tilegrid

import android.content.*
import android.content.res.Configuration
import android.graphics.Bitmap
import android.net.Uri
import android.os.Environment
import android.provider.MediaStore
import androidx.activity.ComponentActivity
import androidx.browser.customtabs.CustomTabsIntent
import androidx.compose.runtime.*
import androidx.core.content.FileProvider
import androidx.lifecycle.lifecycleScope
import com.google.android.play.core.review.ReviewManagerFactory
import java.io.File
import java.util.Locale
import kotlinx.coroutines.*
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject

class Words(context:Context,lang:String) {
    private val localized=context.createConfigurationContext(Configuration(context.resources.configuration).apply {
        setLocale(Locale.forLanguageTag(lang))
    })
    private val strings=mutableMapOf<String,String>()
    @Synchronized operator fun invoke(key:String):String = strings.getOrPut(key) {
        val id=localized.resources.getIdentifier("tg_$key","string",localized.packageName)
        if(id==0) key else localized.getString(id)
    }
    fun title(r:Room)=if(r.isSample) invoke(r.id) else r.name.ifBlank { invoke("room") }
    fun area(p:Plan,u:Int)=area(p.area,u)
    fun area(value:Double,u:Int):String {
        val locale=localized.resources.configuration.locales[0]
        val amount=value/(if(u==2) 1550.0031000062 else 144.0)
        return String.format(locale,if(u==2) "%.2f m²" else "%.1f ft²",amount)
    }
}
val codec=Json { encodeDefaults=true }
class Storage(val file:File) {
    val bak=File(file.path+".bak")
    fun decode(text:String):Binder {
        val fields=codec.parseToJsonElement(text).jsonObject
        require(fields.keys.containsAll(listOf("rooms","selected","unit","lang")))
        return codec.decodeFromString<Binder>(text).also { require(it.valid) }
    }
    fun recover()=listOf(file,bak).firstNotNullOfOrNull { runCatching { decode(it.readText()) }.getOrNull() }
    private fun atomic(dest:File,text:String) {
        val tmp=File(dest.path+".tmp")
        tmp.outputStream().use { it.write(text.toByteArray()); it.fd.sync() }
        check(tmp.renameTo(dest))
    }
    fun write(b:Binder) {
        val text=codec.encodeToString(b)
        val old=runCatching { file.readText().also { decode(it) } }.getOrNull()
        if(old!=null || !bak.exists()) atomic(bak,old ?: text)
        atomic(file,text)
    }
}

internal fun initialLanguage(locale:Locale):String = when(locale.language) {
    "zh" -> if(locale.script=="Hant" || locale.country in setOf("TW","HK","MO")) "zh-Hant" else "zh-Hans"
    "pt" -> "pt-BR"
    else -> locale.language.takeIf { it in languages } ?: "en"
}

class Studio(val activity:ComponentActivity) {
    val store=Store(activity)
    private val storage=Storage(File(activity.filesDir,"rooms.json"))
    private val scope=activity.lifecycleScope
    private val prefs=activity.getSharedPreferences("review",0)
    private fun now()=System.currentTimeMillis()/1000
    private var start=now()
    private var clock=prefs.getString("clock",null)?.let {
        runCatching { codec.decodeFromString<ReviewClock>(it) }.getOrNull()
    } ?: ReviewClock(now())
    var book by mutableStateOf(storage.recover() ?: Binder(lang=initialLanguage(Locale.getDefault())))
    var words by mutableStateOf(Words(activity,book.lang))
    val r get()=book.room
    val unit get()=book.unit
    fun dim(n:Double)=show(n,unit)
    var plans by mutableStateOf<Map<String,Plan>>(emptyMap())
    val plan get()=plans[r.id]
    var tab by mutableIntStateOf(0)
    var panel by mutableStateOf("")
    var page by mutableIntStateOf(0)
    var draft by mutableStateOf(Room())
    var alert by mutableStateOf("")
    var confirm by mutableStateOf<(() -> Unit)?>(null)
    var exporting by mutableStateOf(false)
    private var job:Job?=null
    @Volatile private var generation=0L
    init { calculate() }

    fun resume() { start=now(); store.refresh() }
    fun pause() {
        clock=clock.copy(active=clock.active+maxOf(0L,now()-start))
        prefs.edit().putString("clock",codec.encodeToString(clock)).apply()
        start=now()
    }
    private fun milestone() {
        pause()
        if(!clock.due(now())) return
        clock=clock.copy(last=now()); pause()
        val manager=ReviewManagerFactory.create(activity)
        manager.requestReviewFlow().addOnSuccessListener(activity) { manager.launchReviewFlow(activity,it) }
    }
    private fun calculate() {
        job?.cancel()
        val old=plans; val rooms=book.rooms
        job=scope.launch {
            plans=withContext(Dispatchers.Default) {
                rooms.associate { room ->
                    ensureActive()
                    room.id to (old[room.id]?.updated(room) ?: Geometry.compute(room))
                }
            }
        }
    }
    fun save(b:Binder,review:Boolean=false) {
        if(!b.valid) { alert="invalid"; return }
        if(book.lang!=b.lang) words=Words(activity,b.lang)
        book=b; calculate()
        val id=++generation
        writer.execute {
            if(!review && generation!=id) return@execute
            try {
                storage.write(b)
                if(review && Geometry.compute(b.room).tiles.size>1) scope.launch { milestone() }
            } catch(_:Exception) { scope.launch { alert="error" } }
        }
    }
    fun change(room:Room)=save(book.put(room))
    fun edit(index:Int,room:Room=r) {
        draft=if(room.isSample) room.copy(id=java.util.UUID.randomUUID().toString(),isSample=false,name=words.title(room)) else room
        page=index; panel="dimensions"
    }
    fun submit(room:Room) {
        val b=book.put(room)
        if(!b.valid) { alert="invalid"; return }
        if(!b.allows(store.pro)) { panel="unlock"; return }
        save(b,true); panel=""; tab=0
    }
    fun restore(uri:Uri) {
        work {
            val b=withContext(Dispatchers.IO) {
                storage.decode(activity.contentResolver.openInputStream(uri)!!.bufferedReader().use { it.readText() })
            }
            if(!b.allows(store.pro)) panel="unlock"
            else { alert="replace"; confirm={ save(b) } }
        }
    }
    fun privacy() = browse("https://bigpump.cc/privacy/")
    fun terms() = browse("https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")
    private fun browse(address:String) {
        runCatching { CustomTabsIntent.Builder().build().launchUrl(activity,Uri.parse(address)) }
            .onFailure { alert="error" }
    }
    fun link(address:String) {
        runCatching { activity.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse(address))) }.onFailure { alert="error" }
    }
    fun work(block:suspend ()->Unit) {
        scope.launch {
            try { block() } catch(e:CancellationException) { throw e } catch(_:Exception) { alert="error" }
        }
    }
    fun export(kind:String,bitmap:Bitmap?=null) {
        if(kind=="pdf" && !store.pro) { panel="unlock"; return }
        if(exporting) return
        val b=book; val t=words
        exporting=true
        work {
            try {
                val file=withContext(Dispatchers.IO) {
                    val folder=File(activity.cacheDir,"exports").apply { mkdirs() }
                    val file=File(folder,"TileGrid.$kind")
                    file.outputStream().use { out ->
                        when(kind) {
                            "png" -> check(bitmap!!.compress(Bitmap.CompressFormat.PNG,100,out))
                            "pdf" -> Drawing.pdf(Geometry.compute(b.room),t,b.unit,out)
                            else -> out.write(codec.encodeToString(b).toByteArray())
                        }
                    }
                    file
                }
                val uri=FileProvider.getUriForFile(activity,activity.packageName+".exports",file)
                val intent=Intent(Intent.ACTION_SEND).setType(if(kind=="png") "image/png" else "application/$kind")
                    .putExtra(Intent.EXTRA_STREAM,uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                intent.clipData=ClipData.newRawUri(null,uri)
                activity.startActivity(Intent.createChooser(intent,null))
                if(kind=="pdf") milestone()
            } finally { exporting=false }
        }
    }
    fun savePhoto(bitmap:Bitmap)=work {
        withContext(Dispatchers.IO) {
            val resolver=activity.contentResolver
            val values=ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME,"TileGrid-${now()}.png")
                put(MediaStore.Images.Media.MIME_TYPE,"image/png")
                put(MediaStore.Images.Media.RELATIVE_PATH,Environment.DIRECTORY_PICTURES+"/TileGrid")
                put(MediaStore.Images.Media.IS_PENDING,1)
            }
            val uri=checkNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values))
            try {
                resolver.openOutputStream(uri)!!.use { check(bitmap.compress(Bitmap.CompressFormat.PNG,100,it)) }
                values.clear(); values.put(MediaStore.Images.Media.IS_PENDING,0)
                resolver.update(uri,values,null,null)
            } catch(e:Exception) { resolver.delete(uri,null,null); throw e }
        }
        alert="saved"
    }
    companion object { private val writer=java.util.concurrent.Executors.newSingleThreadExecutor() }
}
