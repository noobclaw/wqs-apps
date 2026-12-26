package com.qunsheng.turnindex

import android.app.Application
import android.graphics.Bitmap
import android.media.MediaPlayer
import android.net.Uri
import android.provider.OpenableColumns
import androidx.compose.runtime.*
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.*
import kotlinx.serialization.decodeFromString
import java.io.File
import java.util.UUID

enum class Page { HOME, SETTINGS, PAYWALL, OUTPUT, SPEAKERS, GLOSSARY, CARD }
class Workbench(private val app:Application):AndroidViewModel(app) {
    private val root=app.filesDir
    private val disk=File(root,"library.json")
    private val journal=Journal(disk)
    var error by mutableIntStateOf(0)
    val billing=BillingManager(app) { error=it }
    private var journalReadable=true
    private fun load():Library {
        if(disk.exists()) try { return journal.read() } catch(_:Exception) { journalReadable=false; error=R.string.error_message }
        val samples=app.assets.open("samples.json").bufferedReader().use { codec.decodeFromString<List<Project>>(it.readText()) }
        val lang=app.resources.configuration.locales[0]
        val tag=when(lang.language) {
            "zh" -> if(lang.country in listOf("TW","HK","MO") || lang.script=="Hant") "zh-Hant" else "zh-Hans"
            "pt" -> "pt-BR"
            else -> lang.language.takeIf { it in tags } ?: "en"
        }
        return Library(samples,language=tag).also { if(!disk.exists()) journal.save(it) }
    }
    var state by mutableStateOf(load())
        private set
    var index by mutableIntStateOf(state.projects.indexOfFirst { !it.complete }.coerceAtLeast(0))
    val p get()=state.projects[index]
    var page by mutableStateOf(Page.HOME)
    private var previous=Page.HOME
    var importing by mutableStateOf(false)
    var running by mutableStateOf(false)
    private var pauseRequested=false
    var share by mutableStateOf<File?>(null)
    var eligible=false
    var review by mutableStateOf(false)
    var position by mutableLongStateOf(0L)
    var playing by mutableStateOf(false)
    var speed by mutableFloatStateOf(1f)
    var muted by mutableStateOf(false)
    private var player:MediaPlayer?=null
    private var ticker:Job?=null

    fun update(next:Library):Boolean = try {
        check(journalReadable)
        journal.save(next)
        state=next
        true
    } catch(_:Exception) { error=R.string.error_message; false }
    fun edit(item:Project) { if(!running) update(state.replace(item)) }
    fun paywall() { previous=page; page=Page.PAYWALL }
    fun back() { page=if(page==Page.PAYWALL) previous else Page.HOME }
    fun select(i:Int) { if(!running && !importing) { stop(); index=i } }
    fun open(uri:Uri,label:String) {
        if(importing || running) return
        importing=true
        viewModelScope.launch {
            val id=UUID.randomUUID().toString()
            val file=File(root,"$id.wav")
            val src=File(app.cacheDir,"$id.input")
            try {
                val item=withContext(Dispatchers.IO) {
                    val resolver=app.contentResolver
                    val name=resolver.query(uri,arrayOf(OpenableColumns.DISPLAY_NAME),null,null,null)?.use {
                        if(it.moveToFirst()) it.getString(0) else null
                    } ?: id
                    requireNotNull(resolver.openInputStream(uri)).use { input -> src.outputStream().use { input.copyTo(it) } }
                    Audio.decode(src,file,name,label)
                }
                if(!state.permits(item.duration,billing.pro)) { file.delete(); paywall() }
                else if(update(state.copy(projects=listOf(item)+state.projects))) {
                    stop()
                    index=0
                    resume()
                } else file.delete()
            } catch(e:Exception) { file.delete(); error=R.string.error_message }
            finally { src.delete(); importing=false }
        }
    }
    fun pause() { pauseRequested=true }
    fun resume() {
        if(running || p.complete) return
        running=true
        pauseRequested=false
        viewModelScope.launch {
            try {
                while(!p.complete && !pauseRequested) {
                    val item=p
                    val next=withContext(Dispatchers.Default) { Audio.chunk(File(root,item.audio),item) }
                    if(!update(state.replace(next))) break
                }
            } catch(_:Exception) { error=R.string.error_message }
            finally { running=false }
        }
    }
    fun stop() {
        ticker?.cancel()
        player?.release()
        player=null
        position=0
        playing=false
    }
    fun seek(ms:Long) {
        position=ms.coerceIn(0L,p.duration-1)
        player?.seekTo(position,MediaPlayer.SEEK_CLOSEST)
    }
    fun configure() {
        player?.let {
            if(playing) it.playbackParams=it.playbackParams.setSpeed(speed)
            val gain=if(muted) 0f else 1f
            it.setVolume(gain,gain)
        }
    }
    fun play(t:Turn?=null) {
        try {
            val current=player ?: MediaPlayer().also { mp ->
                player=mp
                if(p.sample) app.assets.openFd(p.audio).use { mp.setDataSource(it.fileDescriptor,it.startOffset,it.length) }
                else mp.setDataSource(File(root,p.audio).path)
                mp.prepare()
                mp.setOnCompletionListener { stop() }
            }
            if(playing && (t==null || position in t.startMs until t.endMs)) {
                current.pause()
                ticker?.cancel()
                playing=false
                return
            }
            seek(t?.startMs ?: position)
            current.start()
            playing=true
            configure()
            ticker?.cancel()
            ticker=viewModelScope.launch {
                while(isActive && playing) { delay(50); position=current.currentPosition.toLong() }
            }
        } catch(_:Exception) { stop(); error=R.string.error_message }
    }
    fun send(format:String,image:Bitmap?=null) {
        try {
            val dir=File(root,"out").apply { mkdirs() }
            val dest=File(dir,if(format=="all") "TurnIndex-Backup.zip" else "TurnIndex.$format")
            when(format) {
                "png" -> dest.outputStream().use { check(requireNotNull(image).compress(Bitmap.CompressFormat.PNG,100,it)) }
                "docx" -> dest.writeBytes(Export.docx(p))
                "all","zip" -> dest.writeBytes(Export.backup(if(format=="all") state.projects else listOf(p),state.rules))
                else -> dest.writeText(p.transcript(format=="md"))
            }
            eligible=format!="png" && !p.sample && p.complete && p.edited
            share=dest
        } catch(_:Exception) { error=R.string.error_message }
    }
    override fun onCleared() { stop(); billing.close() }
}
