package com.qunsheng.turnindex

import android.app.Application
import android.graphics.Bitmap
import android.media.MediaPlayer
import android.media.AudioManager
import android.media.AudioFocusRequest
import android.media.AudioAttributes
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
        val samples=app.assets.open("samples.json").bufferedReader().use { codec.decodeFromString<List<Project>>(it.readText()) }
        val lang=app.resources.configuration.locales[0]
        val tag=when(lang.language) {
            "zh" -> if(lang.country in listOf("TW","HK","MO") || lang.script=="Hant") "zh-Hant" else "zh-Hans"
            "pt" -> "pt-BR"
            else -> lang.language.takeIf { it in tags } ?: "en"
        }
        val fresh=Library(samples,language=tag)
        return try { journal.loadOrRecover(fresh) } catch(_:Exception) {
            journalReadable=false
            error=R.string.error_message
            fresh
        }
    }
    var state by mutableStateOf(load())
        private set
    var index by mutableIntStateOf(state.projects.indexOfFirst { !it.complete }.coerceAtLeast(0))
    val p get()=state.projects[index]
    var page by mutableStateOf(Page.HOME)
    private var previous=Page.HOME
    var importing by mutableStateOf(false)
    var running by mutableStateOf(false)
    private var resumeJob:Job?=null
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
    fun select(i:Int) { if(!running && !importing && i in state.projects.indices) { stop(); index=i } }
    fun delete(id:String) {
        if(running || importing || p.sample || p.id!=id || state.projects.size<=1) return
        val file=File(root,p.audio)
        stop()
        index=0
        if(update(state.delete(id)) && file.exists() && !file.delete()) error=R.string.error_message
    }
    fun open(uri:Uri,label:String) {
        if(importing || running) return
        importing=true
        viewModelScope.launch {
            val id=UUID.randomUUID().toString()
            val file=File(root,"$id.wav")
            val src=File(app.cacheDir,"$id.input")
            try {
                if(!billing.pro) {
                    val duration=withContext(Dispatchers.IO) { Audio.probe(app,uri) }
                    if(duration!=null && !state.permits(duration,billing.pro)) { paywall(); return@launch }
                }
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
                    importing=false
                    resume()
                } else file.delete()
            } catch(e:Exception) { file.delete(); error=R.string.error_message }
            finally { src.delete(); importing=false }
        }
    }
    fun pause() { resumeJob?.cancel() }
    fun resume() {
        if(running || importing || p.complete) return
        running=true
        resumeJob=viewModelScope.launch {
            try {
                val language=state.language
                val file=File(root,p.audio)
                var item=p.copy(speechUnavailable=false)
                while(isActive && !item.complete) {
                    val indexed=withContext(Dispatchers.Default) { Audio.chunk(file,item) }
                    val next=OfflineSpeech.transcribe(app,file,item,indexed,language)
                    ensureActive()
                    item=next
                    if(!update(state.replace(next))) break
                }
            } catch(e:CancellationException) { throw e }
            catch(_:Exception) { error=R.string.error_message }
            finally { running=false }
        }
    }
    private val manager=requireNotNull(app.getSystemService(AudioManager::class.java))
    private val attributes=AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
    private val focus=AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
        .setAudioAttributes(attributes).setWillPauseWhenDucked(true)
        .setOnAudioFocusChangeListener { change -> if(change<0) pausePlayback() }.build()
    private var preparing=false

    fun pausePlayback() {
        ticker?.cancel()
        if(preparing) {
            player?.release()
            player=null
            preparing=false
        } else if(playing) {
            runCatching { player?.pause() }
        }
        playing=false
        manager.abandonAudioFocusRequest(focus)
    }
    fun stop() {
        pausePlayback()
        player?.release()
        player=null
        position=0
    }
    fun seek(ms:Long) {
        position=ms.coerceIn(0L,p.duration-1)
        if(!preparing) player?.seekTo(position,MediaPlayer.SEEK_CLOSEST)
    }
    fun configure() {
        if(preparing) return
        player?.let {
            if(playing) try {
                it.playbackParams=it.playbackParams.setSpeed(speed)
            } catch(_:RuntimeException) { speed=1f }
            val gain=if(muted) 0f else 1f
            it.setVolume(gain,gain)
        }
    }
    private fun start(current:MediaPlayer) {
        if(player!==current) return
        preparing=false
        try {
            check(manager.requestAudioFocus(focus)==AudioManager.AUDIOFOCUS_REQUEST_GRANTED)
            seek(position)
            current.start()
            playing=true
            configure()
            ticker?.cancel()
            ticker=viewModelScope.launch {
                while(isActive && playing) { delay(50); position=current.currentPosition.toLong() }
            }
        } catch(_:Exception) { stop(); error=R.string.error_message }
    }
    fun play(t:Turn?=null) {
        if(preparing || (playing && (t==null || position in t.startMs until t.endMs))) {
            pausePlayback()
            return
        }
        position=t?.startMs ?: position
        val current=player
        if(current!=null) { start(current); return }
        try {
            val mp=MediaPlayer()
            player=mp
            preparing=true
            mp.setAudioAttributes(attributes)
            if(p.sample) app.assets.openFd(p.audio).use { mp.setDataSource(it.fileDescriptor,it.startOffset,it.length) }
            else mp.setDataSource(File(root,p.audio).path)
            mp.setOnCompletionListener { if(it===player) stop() }
            mp.setOnErrorListener { failed,_,_ ->
                if(failed===player) { stop(); error=R.string.error_message }
                true
            }
            mp.setOnPreparedListener { start(it) }
            mp.prepareAsync()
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
