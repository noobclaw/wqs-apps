package com.qunsheng.trackcrate

import android.content.Context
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
