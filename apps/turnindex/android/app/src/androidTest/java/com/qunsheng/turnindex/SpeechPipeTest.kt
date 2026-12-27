package com.qunsheng.turnindex

import android.content.Context
import android.os.Bundle
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.annotation.RequiresApi
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import java.io.File
import kotlinx.coroutines.*
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion=33)
@RequiresApi(33)
class SpeechPipeTest {
    @Test(timeout=10000) fun earlyErrorWithFullPipeAndRetainedReader() = runBlocking {
        val ctx=ApplicationProvider.getApplicationContext<Context>()
        val file=File.createTempFile("long-turn",".wav",ctx.cacheDir)
        var peer:ParcelFileDescriptor?=null
        var errorDelivered=false
        var destroyedOnMain=false
        try {
            file.writeBytes(ByteArray(44+4*16000*2))
            val result=withTimeout(5000) {
                OfflineSpeech.stream(file,16000,Turn(0,4000,0),"en",destroy={
                    destroyedOnMain=errorDelivered && Looper.myLooper()===Looper.getMainLooper()
                }) { intent,listener ->
                    assertSame(Looper.getMainLooper(),Looper.myLooper())
                    val fd=requireNotNull(intent.getParcelableExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE,ParcelFileDescriptor::class.java))
                    val remote=ParcelFileDescriptor.dup(fd.fileDescriptor)
                    peer=remote
                    launch(Dispatchers.IO) {
                        // Read one byte, then let the 128 KB feed back up. Keep the
                        // duplicate open past destroy(), as a late service can do.
                        assertEquals(1,android.system.Os.read(remote.fileDescriptor,ByteArray(1),0,1))
                        delay(100)
                        withContext(Dispatchers.Main) {
                            errorDelivered=true
                            listener.onError(SpeechRecognizer.ERROR_CLIENT)
                        }
                    }
                }
            }
            assertNull(result)
            assertTrue(destroyedOnMain)
        } finally {
            peer?.close()
            file.delete()
        }
    }

    @Test fun streamsOnlyRequestedPCMAndHandlesModelErrors() = runBlocking {
        val ctx=ApplicationProvider.getApplicationContext<Context>()
        val file=File.createTempFile("recording",".wav",ctx.cacheDir)
        val bytes=ctx.assets.open("sample0.wav").use { it.readBytes() }
        file.writeBytes(bytes)
        try {
            val turn=Turn(100,1300,0)
            val received=CompletableDeferred<ByteArray>()
            val result=OfflineSpeech.stream(file,16000,turn,"zh-Hant") { intent,listener ->
                assertEquals("zh-TW",intent.getStringExtra(RecognizerIntent.EXTRA_LANGUAGE))
                assertTrue(intent.getBooleanExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE,false))
                assertEquals(16000,intent.getIntExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_SAMPLING_RATE,0))
                assertEquals(1,intent.getIntExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE_CHANNEL_COUNT,0))
                val fd=requireNotNull(intent.getParcelableExtra(RecognizerIntent.EXTRA_AUDIO_SOURCE,ParcelFileDescriptor::class.java))
                val peer=ParcelFileDescriptor.dup(fd.fileDescriptor)
                launch(Dispatchers.IO) {
                    received.complete(ParcelFileDescriptor.AutoCloseInputStream(peer).use { it.readBytes() })
                    listener.onSegmentResults(Bundle().apply {
                        putStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION,arrayListOf("recorded speech"))
                    })
                    listener.onEndOfSegmentedSession()
                }
            }
            assertEquals("recorded speech",result)
            assertArrayEquals(bytes.copyOfRange(44+3200,44+41600),received.await())
            val unavailable=OfflineSpeech.stream(file,16000,turn,"en") { _,listener ->
                listener.onError(SpeechRecognizer.ERROR_LANGUAGE_UNAVAILABLE)
            }
            assertNull(unavailable)
        } finally { file.delete() }
    }
}
