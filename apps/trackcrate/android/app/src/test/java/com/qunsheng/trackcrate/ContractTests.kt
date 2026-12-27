package com.qunsheng.trackcrate

import android.content.Context
import android.media.AudioFormat
import android.media.MediaFormat
import android.os.Looper
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.BillingClient.BillingResponseCode.*
import org.robolectric.Shadows.shadowOf
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.TimeUnit
import android.content.pm.PackageManager
import androidx.test.core.app.ApplicationProvider
import com.android.billingclient.api.Purchase
import java.io.ByteArrayOutputStream
import kotlin.math.*
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk=[34])
class ContractTests {
    private val ctx get()=ApplicationProvider.getApplicationContext<Context>()
    @Test fun TC_IAP_01() {
        val notices=mutableListOf<Int>()
        val billing=BillingManager(ctx) { notices.add(it) }
        fun transaction(state:Int)=Purchase("""{"productId":"$PRODUCT_ID","purchaseState":$state,"acknowledged":true,"purchaseToken":"test"}""","")
        billing.process(listOf(transaction(4)),true)
        assertFalse(billing.pro)
        assertTrue(R.string.pending in notices)
        billing.process(listOf(transaction(0)),false)
        assertTrue(billing.pro)
        val restored=BillingManager(ctx) {}
        assertTrue(restored.pro)
        restored.process(emptyList(),true)
        assertFalse(restored.pro)
        restored.process(listOf(transaction(0)),true)
        assertTrue(restored.pro)
        restored.close()
        billing.close()
        for (n in 0..4) assertEquals(max(0,3-n),Batch(used=n).left)
    }
    @Test fun workerCallbacksAcknowledgeAllTokensBeforePersisting() {
        val main=shadowOf(Looper.getMainLooper())
        val notices=mutableListOf<Int>()
        val billing=BillingManager(ctx) {
            assertSame(Looper.getMainLooper(),Looper.myLooper())
            notices.add(it)
        }
        billing.process(emptyList(),true)
        val callbacks=mutableMapOf<String,(Int)->Unit>()
        billing.acknowledge={token,callback->
            assertSame(Looper.getMainLooper(),Looper.myLooper())
            callbacks[token]=callback
        }
        val purchases=mutableListOf<Purchase>()
        for (token in listOf("a","b")) purchases.add(Purchase(
            """{"productId":"$PRODUCT_ID","purchaseState":0,"acknowledged":false,"purchaseToken":"$token","token":"$token"}""",""))
        fun worker(block:()->Unit) {Thread {block()}.apply {start();join()}}
        worker {billing.onPurchasesUpdated(BillingResult.newBuilder().setResponseCode(OK).build(),purchases)}
        assertTrue(callbacks.isEmpty())
        main.idle()
        assertEquals(setOf("a","b"),callbacks.keys)
        assertFalse(billing.pro)
        worker {callbacks.getValue("a")(SERVICE_UNAVAILABLE)}
        main.idle()
        assertFalse(billing.pro)
        assertFalse(ctx.getSharedPreferences("play",0).getBoolean("pro",false))
        worker {callbacks.getValue("b")(OK)}
        assertFalse(billing.pro)
        main.idle()
        assertTrue(billing.pro)
        assertTrue(ctx.getSharedPreferences("play",0).getBoolean("pro",false))
        assertEquals(listOf(R.string.saved),notices)
        billing.close()
    }

    @Test fun reconnectBackoffAndClose() {
        val billing=BillingManager(ctx) {}
        val main=shadowOf(Looper.getMainLooper())
        var connections=0
        billing.connect={connections++}
        billing.refresh()
        assertEquals(1,connections)
        val transient=BillingResult.newBuilder().setResponseCode(SERVICE_UNAVAILABLE).build()
        Thread {billing.onBillingSetupFinished(transient)}.apply {start();join()}
        main.idleFor(999,TimeUnit.MILLISECONDS)
        assertEquals(1,connections)
        main.idleFor(1,TimeUnit.MILLISECONDS)
        assertEquals(2,connections)
        Thread {billing.onBillingServiceDisconnected()}.apply {start();join()}
        main.idleFor(1999,TimeUnit.MILLISECONDS)
        assertEquals(2,connections)
        main.idleFor(1,TimeUnit.MILLISECONDS)
        assertEquals(3,connections)
        billing.onBillingServiceDisconnected()
        main.idle()
        billing.close()
        main.idleFor(60,TimeUnit.SECONDS)
        assertEquals(3,connections)
    }

    @Test fun decoderFormatsTimingAndSurround() {
        val f=MediaFormat.createAudioFormat("audio/mp4a-latm",22050,1)
        assertEquals(1.75,durationSeconds(f){1.75},0.0)
        f.setLong(MediaFormat.KEY_DURATION,2200000L)
        assertEquals(2.2,durationSeconds(f){error("unexpected fallback")},1e-8)
        var last= -1L
        val pts=listOf(-100L,-101L,-100L,230L).map {last=muxTime(it,-100L,last);last}
        assertEquals(listOf(0L,1L,2L,330L),pts)
        fun shorts(data:ByteBuffer)=ShortArray(data.remaining()/2).also {data.asShortBuffer().get(it)}
        fun bytes(n:Int)=ByteBuffer.allocate(n).order(ByteOrder.LITTLE_ENDIAN)
        val floats=bytes(12).putFloat(-1f).putFloat(.5f).putFloat(1.2f)
        floats.flip()
        assertArrayEquals(shortArrayOf(-32768,16384,32767),shorts(pcm16(floats,AudioFormat.ENCODING_PCM_FLOAT)))
        val packed=ByteBuffer.wrap(byteArrayOf(0,0,-128, -1,-1,127))
        assertArrayEquals(shortArrayOf(-32768,32767),shorts(pcm16(packed,AudioFormat.ENCODING_PCM_24BIT_PACKED)))
        val stream=PcmStream(encodingRate(22050),2)
        val samples=mutableListOf<Short>()
        fun receive(data:ByteBuffer) {while (data.hasRemaining()) samples.add(data.short)}
        for (value in listOf(0,10000,20000)) {
            val frame=bytes(12)
            repeat(6) {frame.putShort(if (it==2) value.toShort() else 0)}
            frame.flip()
            stream.push(frame,22050,6,::receive)
        }
        stream.finish(::receive)
        assertEquals(12,samples.size)
        assertEquals(2654.0,samples[4].toDouble(),2.0)
        assertEquals(samples[4]/2.0,samples[2].toDouble(),1.0)
        for (i in samples.indices step 2) assertEquals(samples[i],samples[i+1])
        assertEquals(listOf(32000,44100,48000,44100),listOf(32000,44100,48000,96000).map(::encodingRate))
    }

    @Test fun TC_REV_01() {
        assertTrue(Batch.shouldReview(300,2592000,false,false,false))
        assertFalse(Batch.shouldReview(299,2592000,false,false,false))
        assertFalse(Batch.shouldReview(300,2591999,false,false,false))
        assertFalse(Batch.shouldReview(300,2592000,true,false,false))
        assertFalse(Batch.shouldReview(300,2592000,false,true,false))
        assertFalse(Batch.shouldReview(300,2592000,false,false,true))
    }
    @Test fun TC_MTR_01() {
        val track=Track(0,"AAC",48000,2,10.0,96000)
        val row=Item("a","a.mp4",1200000L,listOf(track))
        // Ten seconds of payload plus container and encoder overhead.
        assertEquals(120000.0+2304+469*4,Format().estimate(track),0.01)
        assertEquals(240000.0+768+31,Format("mp3").estimate(track),0.01)
        assertEquals(1920000.0+44,Format("wav").estimate(track),0.01)
        val short=track.copy(seconds=2.005333)
        assertEquals(1.0,28065.0/Format().estimate(short),0.1)
        val hour=track.copy(seconds=3600.0)
        assertEquals(43877304.0,Format().estimate(hour),0.01)
        assertEquals(86400607.0,Format("mp3").estimate(hour),0.01)
        assertEquals(691200044.0,Format("wav").estimate(hour),0.01)
        assertEquals(-90,Payload(Batch(items=listOf(row)),emptyList(),false).change)
        assertFalse(Format().passthrough(track.copy(codec="PCM")))
        assertEquals("track-001.mp3",Batch().filename(0,"mp3"))
    }
    @Test fun TC_EXT_01_CBR() {
        for (rate in listOf(44100,48000)) for (kbps in listOf(128,192,320)) {
            val bytes=ByteArrayOutputStream()
            val encoder=LayerIII(rate,kbps,1,bytes)
            repeat(rate) {encoder.push((12000*sin(2*PI*it*330/rate)).toInt().toShort())}
            encoder.finish()
            val data=bytes.toByteArray()
            assertEquals("ID3",String(data,0,3))
            var offset=31
            while (offset<data.size) {
                assertEquals(-1,data[offset].toInt())
                assertEquals(-5,data[offset+1].toInt())
                offset+=144000*kbps/rate+((data[offset+2].toInt() shr 1) and 1)
            }
            assertEquals(data.size,offset)
            val input=Track(0,"AAC",rate,1,1.0,96000)
            assertEquals(data.size.toDouble(),Format("mp3",kbps).estimate(input),0.01)
            assertEquals(kbps*125.0,data.size.toDouble(),kbps*10.0)
        }
    }
    @Test fun TC_ISO_01() {
        assertEquals("com.qunsheng.trackcrate",ctx.packageName)
        assertEquals("https://bigpump.cc/privacy/",PRIVACY)
        assertEquals("mailto:lineascription@gmail.com",SUPPORT)
        assertTrue(ctx.packageManager.getPackageInfo(ctx.packageName,PackageManager.GET_PERMISSIONS)
            .requestedPermissions.orEmpty().contains("com.android.vending.BILLING"))
        assertEquals(10,languages.size)
        assertEquals("English",languages[supportedLanguage(java.util.Locale.US)])
        assertEquals("Deutsch",languages[supportedLanguage(java.util.Locale.GERMANY)])
        assertEquals("繁體中文",languages[supportedLanguage(java.util.Locale.TAIWAN)])
        assertEquals("简体中文",languages[supportedLanguage(java.util.Locale.CHINA)])
    }
}
