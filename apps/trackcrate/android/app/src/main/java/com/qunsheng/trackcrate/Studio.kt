package com.qunsheng.trackcrate

import android.app.*
import android.content.*
import android.content.res.Configuration
import android.graphics.*
import android.media.MediaPlayer
import android.media.MediaMetadataRetriever
import android.util.LruCache
import android.net.Uri
import android.provider.OpenableColumns
import android.widget.Toast
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.*
import androidx.core.content.FileProvider
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.google.android.play.core.review.ReviewManagerFactory
import java.io.File
import java.util.Locale
import java.util.UUID
import kotlinx.coroutines.*

val languages=linkedMapOf(
    "en" to "English", "zh-Hant" to "繁體中文", "zh-Hans" to "简体中文",
    "ja" to "日本語", "ko" to "한국어", "de" to "Deutsch", "fr" to "Français",
    "es" to "Español", "pt-BR" to "Português (Brasil)", "it" to "Italiano"
)

fun supportedLanguage(locale:Locale):String = when (locale.language) {
    "zh" -> if (locale.script=="Hant" || (locale.script.isEmpty() && locale.country in setOf("TW","HK","MO"))) "zh-Hant" else "zh-Hans"
    "pt" -> "pt-BR"
    else -> locale.language.takeIf { it in languages } ?: "en"
}

data class MediaKey(val source:String,val trackIndex:Int)
val Item.mediaKey get()=MediaKey(source,index)

const val PRIVACY="https://bigpump.cc/privacy/"
const val SUPPORT="mailto:lineascription@gmail.com"
enum class Page { DECK, SETTINGS, SHARE, PAYWALL, INSPECTOR }

class Studio(private val app:Application):AndroidViewModel(app) {
    private val prefs=app.getSharedPreferences("studio",Context.MODE_PRIVATE)
    val root:File=app.filesDir
    var page by mutableStateOf(Page.DECK)
    var previous=Page.DECK
    var batch by mutableStateOf(Batch())
    var busy by mutableStateOf(true)
    var working by mutableIntStateOf(-1)
    var inspect by mutableIntStateOf(0)
    var language by mutableStateOf(prefs.getString("lang",null)?.takeIf { it in languages } ?: supportedLanguage(Locale.getDefault()))
    var hideFilenames by mutableStateOf(true)
    var playing by mutableStateOf(false)
    // Keep decoded media across navigation and configuration changes. Never cache a failed read.
    val waveforms=LruCache<MediaKey,List<Double>>(64)
    val thumbnails=LruCache<MediaKey,Bitmap>(32)
    private val mediaDispatcher=Dispatchers.IO.limitedParallelism(2)

    suspend fun waveform(key:MediaKey):List<Double> = withContext(mediaDispatcher) {
        waveforms.get(key) ?: runCatching {
            Engine.preview(File(root,key.source),key.trackIndex)
        }.getOrDefault(emptyList()).also { if (it.isNotEmpty()) waveforms.put(key,it) }
    }

    suspend fun thumbnail(key:MediaKey):Bitmap? = withContext(mediaDispatcher) {
        thumbnails.get(key) ?: runCatching {
            val retriever=MediaMetadataRetriever()
            try {
                retriever.setDataSource(File(root,key.source).path)
                val scaled=if (android.os.Build.VERSION.SDK_INT>=27) {
                    runCatching {
                        retriever.getScaledFrameAtTime(0,MediaMetadataRetriever.OPTION_CLOSEST_SYNC,240,160)
                    }.getOrNull()
                } else null
                scaled ?: retriever.getFrameAtTime(0)?.let {Bitmap.createScaledBitmap(it,240,160,true)}
            } finally {retriever.release()}
        }.getOrNull()?.also {thumbnails.put(key,it)}
    }

    private var player:MediaPlayer?=null
    private val start=System.currentTimeMillis()/1000
    private var error=false
    private val context:Context get()=app.createConfigurationContext(Configuration(app.resources.configuration).apply {
        setLocale(Locale.forLanguageTag(language))
    })
    fun l(id:Int):String = context.getString(id)
    private val main=Handler(Looper.getMainLooper())
    fun notice(id:Int) { main.post {Toast.makeText(app,l(id),Toast.LENGTH_SHORT).show()} }
    val billing=BillingManager(app,::notice)
    init {
        viewModelScope.launch {
            try {
                batch=withContext(Dispatchers.IO) {
                    File(root,"exports").deleteRecursively()
                    if (File(root,"queue.json").exists()) {
                        Batch.load(root).also {restored->restored.items.forEach {it.cleanOutputs(root)}}
                    } else {
                        val names=listOf("Alpine Lake.mp4","Violet Ridge.mp4","Coastline.mp4")
                        Batch(names.mapIndexed { i,name ->
                            val file=File(root,"sample$i.mp4")
                            app.assets.open(file.name).use { src->file.outputStream().use {src.copyTo(it)} }
                            Item.read(file,name).copy(sample=true)
                        }).also {it.save(root)}
                    }
                }
            } catch (_:Exception) { fail() } finally {busy=false}
        }
    }
    private fun fail() { error=true;notice(R.string.error_message) }
    fun language(code:String) {
        language=code
        prefs.edit().putString("lang",code).apply()
    }
    fun stop() {
        player?.release()
        player=null
        playing=false
    }
    fun play(row:Item) {
        if (playing) {stop();return}
        try {
            val mp=MediaPlayer()
            player=mp
            val output=row.report?.let {row.result(root,it.kind)}
            mp.setDataSource((output ?: File(root,row.source)).path)
            mp.setOnCompletionListener { if (player===it) stop() }
            mp.setOnErrorListener { source,_,_->if (player===source) {stop();fail()};true }
            mp.setOnPreparedListener {
                if (player !== it) return@setOnPreparedListener
                runCatching {
                    if (output==null) {
                        val ids=it.trackInfo.indices.filter { i->it.trackInfo[i].trackType==MediaPlayer.TrackInfo.MEDIA_TRACK_TYPE_AUDIO }
                        it.selectTrack(ids[row.index])
                    }
                    it.start()
                }.onFailure {stop();fail()}
            }
            playing=true
            mp.prepareAsync()
        } catch (_:Exception) {stop();fail()}
    }
    fun navigate(to:Page) {
        stop()
        if (to==Page.PAYWALL) previous=page
        page=to
    }
    fun back()=navigate(if (page==Page.PAYWALL) previous else Page.DECK)
    fun update(next:Batch) {
        if (busy) return
        try {next.save(root);batch=next} catch (_:Exception) {fail()}
    }
    fun remove(row:Item) {
        back()
        update(batch.copy(items=batch.items-row))
        if (row !in batch.items) {
            File(root,row.source).delete()
            listOf("mp3","m4a","wav").forEach {row.result(root,it).delete()}
        }
    }
    fun add(uris:List<Uri>) {
        if (busy || uris.isEmpty()) return
        busy=true
        stop()
        viewModelScope.launch {
            val added=mutableListOf<Item>()
            try {
                for (uri in uris) {
                    try {
                        added+=withContext(Dispatchers.IO) {
                            require(uri.scheme==ContentResolver.SCHEME_CONTENT)
                            val name=app.contentResolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)?.use {
                                if (it.moveToFirst()) it.getString(0) else null
                            } ?: "Video.mp4"
                            val file=File(root,"${UUID.randomUUID()}.mp4")
                            try {
                                requireNotNull(app.contentResolver.openInputStream(uri)).use { src->file.outputStream().use {src.copyTo(it)} }
                                Item.read(file,name).also {require(it.tracks.isNotEmpty())}
                            } catch (e:Exception) {
                                file.delete()
                                throw e
                            }
                        }
                    } catch (_:Exception) {fail()}
                }
            } finally {busy=false}
            if (added.isNotEmpty()) {
                val next=batch.copy(items=batch.items.map {it.copy(selected=false)}+added)
                update(next)
                if (batch!=next) added.forEach {File(root,it.source).delete()}
            }
        }
    }
    fun extract(retry:Boolean=false) {
        if (busy) return
        if (page==Page.INSPECTOR) {
            val next=batch.copy(items=batch.items.mapIndexed { i,item->item.copy(selected=i==inspect) })
            update(next)
            if (batch!=next) return
        }
        if (batch.selection.isEmpty()) return
        val pro=billing.pro
        if (!pro && batch.left==0 && batch.selection.none {it.sample && (!retry || it.failed)}) {navigate(Page.PAYWALL);return}
        stop()
        busy=true
        val initial=batch
        viewModelScope.launch {
            try {
                val (next,all)=withContext(Dispatchers.IO) {
                    initial.runSerial(root,pro,retry) {state,i->
                        // A child of withContext: completion waits for all progress updates.
                        launch(Dispatchers.Main) {batch=state;working=i}
                    }
                }
                batch=next
                val i=next.items.indexOfFirst { it.selected && it.report!=null }
                when {
                    !all -> navigate(Page.PAYWALL)
                    i>=0 -> {inspect=i;navigate(Page.INSPECTOR)}
                    else -> navigate(Page.DECK)
                }
            } catch (_:Exception) {fail()} finally {busy=false;working= -1}
        }
    }
    fun share(activity:Activity,zip:Boolean=false,card:Bitmap?=null) {
        if (busy) return
        busy=true
        error=false
        viewModelScope.launch {
            try {
                val files=withContext(Dispatchers.IO) {
                    if (card==null) batch.export(root,zip) else {
                        File(root,"exports").deleteRecursively()
                        val file=File(root,"exports/TrackCrate.png")
                        file.parentFile?.mkdirs()
                        file.outputStream().use {check(card.compress(Bitmap.CompressFormat.PNG,100,it))}
                        listOf(file)
                    }
                }
                val uris=ArrayList(files.map { FileProvider.getUriForFile(app,app.packageName+".files",it) })
                val intent=Intent().apply {
                    type=when {card!=null->"image/png";zip->"application/zip";else->"audio/*"}
                    if (uris.size==1) {action=Intent.ACTION_SEND;putExtra(Intent.EXTRA_STREAM,uris.first())}
                    else {action=Intent.ACTION_SEND_MULTIPLE;putParcelableArrayListExtra(Intent.EXTRA_STREAM,uris)}
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                busy=false
                activity.startActivity(Intent.createChooser(intent,null))
                if (card==null && batch.selection.all {it.report!=null}) reviewDue=true
            } catch (_:Exception) {fail()} finally {busy=false}
        }
    }
    private var reviewDue=false
    fun resume(activity:Activity) {
        if (!reviewDue) return
        reviewDue=false
        val now=System.currentTimeMillis()/1000
        if (Batch.shouldReview(now-start,now-prefs.getLong("review",0),error || batch.items.any {it.failed},busy,page==Page.PAYWALL)) {
            prefs.edit().putLong("review",now).apply()
            review(activity)
        }
    }
    fun review(activity:Activity) {
        val manager=ReviewManagerFactory.create(activity)
        manager.requestReviewFlow().addOnSuccessListener {manager.launchReviewFlow(activity,it)}
    }
    override fun onCleared() {stop();billing.close()}
}

fun mb(bytes:Double)=String.format(Locale.US,if (bytes<1e6) "%.3f MB" else "%.1f MB",bytes/1e6)
fun duration(sec:Double)=String.format(Locale.US,"%02d:%02d",sec.toInt()/60,sec.toInt()%60)

class Payload(batch:Batch,preview:List<Double>,actual:Boolean) {
    private val rows=batch.selection
    val ready=actual && rows.isNotEmpty() && rows.all {it.report!=null}
    val source=rows.sumOf {it.size.toDouble()}
    val result=rows.sumOf {if (ready) it.report!!.bytes.toDouble() else it.track?.let(batch.format::estimate) ?: 0.0}
    val change=if (source>0) Math.round((result/source-1)*100).toInt() else 0
    val peaks=rows.flatMap {it.report?.peaks.orEmpty()}.let {points->
        if (points.isEmpty()) preview else List(80){points[it*points.size/80]}
    }
    private val format=if (ready) rows.map {it.report!!.kind}.distinct().joinToString(" / ") else batch.format.kind
    fun card(context:Context,title:String,hideFilenames:Boolean=true):Bitmap {
        val image=Bitmap.createBitmap(1080,1350,Bitmap.Config.ARGB_8888)
        val canvas=Canvas(image)
        val paint=Paint(Paint.ANTI_ALIAS_FLAG)
        paint.shader=LinearGradient(0f,0f,680f,1350f,intArrayOf(0xffb396ff.toInt(),0xff6d28d9.toInt(),0xff211043.toInt()),null,Shader.TileMode.CLAMP)
        canvas.drawPaint(paint)
        paint.shader=null
        paint.color=Color.WHITE
        paint.typeface=context.resources.getFont(R.font.plus_jakarta_sans_semibold)
        paint.textAlign=Paint.Align.CENTER
        fun text(s:String,y:Float,size:Float) {
            paint.textSize=size
            if (paint.measureText(s)>980) paint.textSize*=980f/paint.measureText(s)
            canvas.drawText(s,540f,y,paint)
        }
        text("TrackCrate",152f,68f)
        text("${kotlin.math.abs(change)}%",450f,218f)
        text(title,590f,62f)
        peaks.forEachIndexed { i,v->
            val h=5+120*minOf(1f,v.toFloat()*1.6f)
            val x=65+950f*i/peaks.size
            canvas.drawRoundRect(x,790-h,x+7,790+h,3f,3f,paint)
        }
        text("${mb(source)}  →  ${mb(result)}",1020f,55f)
        text(format.uppercase(),1110f,45f)
        if (!hideFilenames) text(rows.joinToString(" · "){it.name}.take(58),1180f,34f)
        text("Made with TrackCrate",1280f,36f)
        return image
    }
}
