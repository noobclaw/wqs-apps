package com.qunsheng.trackfolio

import android.app.*
import android.content.*
import android.net.Uri
import android.os.*
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.runtime.*
import androidx.lifecycle.*
import com.google.android.play.core.review.ReviewManagerFactory
import java.io.File
import kotlinx.coroutines.*

class MainActivity: ComponentActivity() {
    val studio by viewModels<Studio>()
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        lifecycle.addObserver(LifecycleEventObserver { _,event ->
            when(event) {
                Lifecycle.Event.ON_RESUME -> { studio.visit(true); studio.store.refresh() }
                Lifecycle.Event.ON_PAUSE -> studio.visit(false)
                else -> Unit
            }
        })
        setContent { Root(studio,this) }
    }
}

enum class Page { Library, Settings, Merge, Rename, Mark, Share, Pro }
val languages=listOf("en","zh-Hant","zh-Hans","ja","ko","de","fr","es","pt-BR","it")
val languageNames=listOf("English","繁體中文","简体中文","日本語","한국어","Deutsch","Français","Español","Português (Brasil)","Italiano")
const val SUPPORT="lineascription@gmail.com"

class Studio(val app: Application): AndroidViewModel(app) {
    private val prefs=app.getSharedPreferences("studio",Context.MODE_PRIVATE)
    private val vault=Vault(File(app.filesDir,"vault"))
    private fun now()=System.currentTimeMillis()/1000
    private var started=0L
    var limits by mutableStateOf(Limits(prefs.getInt("used",0),prefs.getLong("installed",now()),
        prefs.getLong("active",0),prefs.getLong("reviewed",0)))
    var message by mutableIntStateOf(0)
    val store=BillingManager(app) { message=it }
    var language by mutableStateOf(prefs.getString("language",null) ?: defaultLanguage())
    var imperial by mutableStateOf(prefs.getBoolean("imperial",false))
    val unit get()=Units(imperial)
    var busy by mutableStateOf(false)
    var items by mutableStateOf(emptyList<Track>())
    var stats by mutableStateOf<Analysis?>(null)
    var page by mutableStateOf<Page?>(null)
    var tab by mutableIntStateOf(0)
    var detent by mutableIntStateOf(1)
    var index by mutableIntStateOf(0)
    var mode by mutableIntStateOf(0)
    var from by mutableIntStateOf(0)
    var to by mutableIntStateOf(1)
    var keep by mutableStateOf(true)
    var focus by mutableIntStateOf(-1)
    var target: Track?=null
    var restoring=false
    var format=""
    var card: File?=null
    var choose: (Boolean)->Unit={}
    var destination: (String)->Unit={}
    private fun defaultLanguage(): String {
        val locale=app.resources.configuration.locales[0]
        return when(locale.language) {
            "zh" -> if (locale.script=="Hant" || locale.country in listOf("TW","HK","MO")) "zh-Hant" else "zh-Hans"
            "pt" -> "pt-BR"
            else -> locale.language.takeIf { it in languages } ?: "en"
        }
    }
    fun configure(locale: String=language,miles: Boolean=imperial) {
        language=locale
        imperial=miles
        prefs.edit().putString("language",locale).putBoolean("imperial",miles).apply()
    }
    fun visit(active: Boolean) {
        val current=SystemClock.elapsedRealtime()
        if (started!=0L) {
            limits=limits.copy(active=limits.active+(current-started)/1000)
            prefs.edit().putLong("active",limits.active).apply()
        }
        started=if (active) current else 0L
    }
    init {
        prefs.edit().putLong("installed",limits.installed).apply()
        update {
            File(app.cacheDir,"cards").listFiles()?.forEach { it.delete() }
            val existing=vault.load().toMutableList()
            if (!prefs.getBoolean("seeded",false)) {
                for ((number,file) in samples.withIndex()) {
                    val raw=app.assets.open(file).use { it.bounded() }
                    val t=RouteReader.parse(raw).copy(isSample=true,id="00000031-0000-4000-8000-00000000000$number")
                    if (existing.none { it.isSample && it.name==t.name }) {
                        vault.save(t,raw)
                        existing.add(t)
                    }
                }
            }
            val chosen=prefs.getString("selected",null)
            existing.sortedByDescending { it.id==chosen }
        }
    }
    private fun update(work: (List<Track>)->List<Track>) {
        if (busy) return
        page=null
        busy=true
        val old=items
        viewModelScope.launch {
            try {
                val (list,analysis)=withContext(Dispatchers.IO) {
                    val result=work(old)
                    vault.index(result)
                    result to result.firstOrNull()?.let { Analysis(it) }
                }
                items=list
                stats=analysis
                prefs.edit().putBoolean("seeded",true).putString("selected",list.firstOrNull()?.id).apply()
                tab=0; detent=1; focus=-1; keep=true
                from=0; to=analysis?.points?.lastIndex ?: 1; index=to/2
            } catch (e: Exception) { message=R.string.error_file }
            finally { busy=false }
        }
    }
    fun receive(uri: Uri) {
        val zip=restoring
        update { old ->
            val bytes=requireNotNull(app.contentResolver.openInputStream(uri)).use {
                vault.copyImport(it,if (zip) 512 else 96)
            }
            if (zip) vault.restore(bytes,old)
            else {
                val name=app.contentResolver.query(uri,arrayOf(android.provider.OpenableColumns.DISPLAY_NAME),null,null,null)?.use {
                    if (it.moveToFirst()) it.getString(0)?.substringBeforeLast('.') else null
                }
                val t=RouteReader.parse(bytes,name.orEmpty().trim().ifBlank { "TrackFolio" })
                vault.save(t,bytes)
                listOf(t)+old
            }
        }
    }
    fun select(t: Track)=update { old -> listOf(t)+old.filterNot { it.id==t.id } }
    fun save(tracks: List<Track>)=update { old ->
        tracks.forEach { vault.save(it) }
        tracks+old.filterNot { t -> tracks.any { it.id==t.id } }
    }
    fun delete(t: Track)=update { old ->
        vault.remove(t)
        old.filterNot { it.id==t.id }
    }
    fun export(type: String) {
        val t=items.firstOrNull()
        if (type!="zip" && t!=null && !limits.allowed(t.isSample,store.pro)) { page=Page.Pro; return }
        format=type
        destination((if (type=="zip") "TrackFolio" else t?.name?.replace('/','-')?.take(50) ?: "TrackFolio")+"."+type)
    }
    fun write(activity: Activity,uri: Uri) {
        val type=format
        if (type !in listOf("png","gpx","kml","zip")) { message=R.string.error_file; return }
        val t=items.firstOrNull()
        val pro=store.pro
        if (type in listOf("gpx","kml") && (t==null || !limits.allowed(t.isSample,pro))) {
            page=Page.Pro; return
        }
        val image=card
        busy=true
        viewModelScope.launch {
            try {
                withContext(Dispatchers.IO) {
                    val bytes=when(type) {
                        "png" -> requireNotNull(image).readBytes()
                        "zip" -> vault.backup()
                        else -> requireNotNull(t).export(type=="kml")
                    }
                    requireNotNull(app.contentResolver.openOutputStream(uri,"wt")).use { it.write(bytes) }
                }
                if (type in listOf("gpx","kml") && t!=null) {
                    visit(true)
                    val next=limits.copy()
                    val review=next.complete(true,t.isSample,pro,now())
                    limits=next
                    prefs.edit().putInt("used",limits.used).putLong("reviewed",limits.reviewed).apply()
                    if (review) {
                        val manager=ReviewManagerFactory.create(activity)
                        manager.requestReviewFlow().addOnSuccessListener(activity) { manager.launchReviewFlow(activity,it) }
                    }
                }
                message=R.string.saved
            } catch (e: Exception) { message=R.string.error_file }
            finally { busy=false }
        }
    }
    override fun onCleared() {
        choose={}; destination={}; store.close()
    }
}
