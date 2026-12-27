package com.qunsheng.turnindex

import android.content.Context
import android.content.Intent
import android.media.AudioFormat
import android.os.Build
import android.os.Bundle
import android.os.ParcelFileDescriptor
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import androidx.annotation.RequiresApi
import java.io.File
import java.io.RandomAccessFile
import kotlinx.coroutines.*

// One bounded utterance per request keeps text attached to the correct
// speaker even on API 33, where word timestamps are unavailable.
object OfflineSpeech {
    fun available(ctx:Context):Boolean {
        if(Build.VERSION.SDK_INT < 33) return false
        return isOnDeviceAvailableApi33(ctx)
    }

    @RequiresApi(33)
    private fun isOnDeviceAvailableApi33(ctx:Context):Boolean = try {
        SpeechRecognizer.isOnDeviceRecognitionAvailable(ctx)
    } catch(_:RuntimeException) { false }

    suspend fun transcribe(ctx:Context,file:File,previous:Project,next:Project,language:String):Project {
        if(Build.VERSION.SDK_INT < 33) return next.copy(speechUnavailable=true)
        return transcribeApi33(ctx,file,previous,next,language)
    }

    @RequiresApi(33)
    private suspend fun transcribeApi33(ctx:Context,file:File,previous:Project,next:Project,language:String):Project {
        if(previous.speechUnavailable || !available(ctx)) return next.copy(speechUnavailable=true)
        return recognizeTurns(next,previous.turns.size) { turn ->
            val session=OnDeviceSession(ctx)
            stream(file,next.rate,turn,language,session::destroy,session::start)
        }
    }

    @RequiresApi(33)
    private class OnDeviceSession(private val ctx:Context) {
        private var service:SpeechRecognizer?=null

        fun start(intent:Intent,listener:RecognitionListener) {
            val recognizer=SpeechRecognizer.createOnDeviceSpeechRecognizer(ctx)
            service=recognizer
            recognizer.setRecognitionListener(listener)
            recognizer.startListening(intent)
        }

        fun destroy() { service?.destroy() }
    }

    internal suspend fun recognizeTurns(project:Project,first:Int,recognize:suspend (Turn)->String?):Project {
        val turns=project.turns.toMutableList()
        for(i in first until turns.size) {
            currentCoroutineContext().ensureActive()
            val words=try { recognize(turns[i]) }
            catch(e:CancellationException) { throw e }
            catch(_:Exception) { null }
            if(words==null) return project.copy(turns=turns,speechUnavailable=true)
            if(words.isNotBlank()) turns[i]=turns[i].copy(text=words)
        }
        return project.copy(turns=turns)
    }

    @RequiresApi(33)
    internal suspend fun stream(file:File,rate:Int,turn:Turn,language:String,
                                destroy:()->Unit = {}, start:(Intent,RecognitionListener)->Unit):String? = coroutineScope {
        val (reader,output)=ParcelFileDescriptor.createPipe()
        val answer=CompletableDeferred<String?>()
        var feed:Job?=null
        try {
            val tag=when(language) {
                "en" -> "en-US"
                "ja" -> "ja-JP"
                "ko" -> "ko-KR"
                "de" -> "de-DE"
                "fr" -> "fr-FR"
                "es" -> "es-ES"
                "it" -> "it-IT"
                "zh-Hans" -> "zh-CN"
                "zh-Hant" -> "zh-TW"
                else -> language
            }
            val intent=Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL,RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                putExtra(RecognizerIntent.EXTRA_LANGUAGE,tag)
                putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE,true)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE,reader)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT,1)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_ENCODING,AudioFormat.ENCODING_PCM_16BIT)
                putExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE,rate)
                putExtra(RecognizerIntent.EXTRA_SEGMENTED_SESSION,RecognizerIntent.EXTRA_AUDIO_SOURCE)
            }
            val listener=object:RecognitionListener {
                val segments=mutableListOf<String>()
                fun best(bundle:Bundle?)=bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)?.firstOrNull()
                override fun onSegmentResults(segmentResults:Bundle) { best(segmentResults)?.let { segments.add(it) } }
                override fun onEndOfSegmentedSession() { answer.complete(segments.joinToString(" ")) }
                override fun onResults(results:Bundle?) { answer.complete(best(results) ?: segments.joinToString(" ")) }
                override fun onError(error:Int) {
                    answer.complete(when(error) {
                        SpeechRecognizer.ERROR_NO_MATCH,SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> segments.joinToString(" ")
                        else -> null
                    })
                }
                override fun onReadyForSpeech(params:Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB:Float) {}
                override fun onBufferReceived(buffer:ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onPartialResults(partialResults:Bundle?) {}
                override fun onEvent(eventType:Int,params:Bundle?) {}
            }
            withContext(Dispatchers.Main.immediate) { start(intent,listener) }
            feed=launch(Dispatchers.IO) {
                try {
                    writeTurn(file,rate,turn,output)
                } catch(e:CancellationException) { throw e }
                catch(_:Exception) { answer.complete(null) }
                finally { runCatching { output.close() } } // Signal EOF on a normal feed.
            }
            withTimeoutOrNull(35000) { answer.await() }
        } finally {
            // Release the service's duplicate reader before waiting for the writer.
            withContext(NonCancellable) {
                withContext(Dispatchers.Main.immediate) { runCatching { destroy() } }
                withContext(Dispatchers.IO) {
                    feed?.cancelAndJoin()
                    runCatching { reader.close() }
                    runCatching { output.close() } // Also covers failure before launch.
                }
            }
        }
    }

    // destroy() may return before the remote service actually closes its FD.
    // A full pipe must still let us observe cancellation.
    @RequiresApi(33)
    private suspend fun writeTurn(file:File,rate:Int,turn:Turn,output:ParcelFileDescriptor) {
        val fd=output.fileDescriptor
        val flags=Os.fcntlInt(fd,OsConstants.F_GETFL,0)
        Os.fcntlInt(fd,OsConstants.F_SETFL,flags or OsConstants.O_NONBLOCK)
        RandomAccessFile(file,"r").use { input ->
            val first=turn.startMs*rate/1000
            val last=minOf(turn.endMs*rate/1000,(input.length()-44)/2)
            input.seek(44+first*2)
            val bytes=ByteArray(8192)
            var left=(last-first)*2
            while(left>0) {
                val size=minOf(left,bytes.size.toLong()).toInt()
                input.readFully(bytes,0,size)
                var offset=0
                while(offset<size) {
                    currentCoroutineContext().ensureActive()
                    try {
                        offset+=Os.write(fd,bytes,offset,size-offset)
                    } catch(e:ErrnoException) {
                        if(e.errno!=OsConstants.EAGAIN) throw e
                        delay(10)
                    }
                }
                left-=size
            }
        }
    }
}
