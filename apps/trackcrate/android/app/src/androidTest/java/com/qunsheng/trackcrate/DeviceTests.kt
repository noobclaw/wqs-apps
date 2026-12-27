package com.qunsheng.trackcrate

import android.content.ContentValues
import android.content.Context
import android.content.res.Configuration
import android.graphics.*
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.*
import android.provider.MediaStore
import androidx.activity.compose.setContent
import androidx.compose.runtime.*
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.*
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.Density
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.SdkSuppress
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith
import java.io.File
import java.security.MessageDigest
import java.util.zip.ZipFile

@RunWith(AndroidJUnit4::class)
class MediaTests {
    private val ctx get()=ApplicationProvider.getApplicationContext<Context>()
    private val root get()=File(ctx.cacheDir,"fixture")
    @Before fun setup() {
        root.mkdirs()
        repeat(3) {i->
            val name="sample$i.mp4"
            ctx.assets.open(name).use {src-> File(root,name).outputStream().use {src.copyTo(it)}}
        }
    }
    @After fun clean() {root.deleteRecursively()}
    private fun aac(file:File,index:Int):ByteArray {
        val extractor=MediaExtractor()
        val hash=MessageDigest.getInstance("SHA-256")
        try {
            extractor.setDataSource(file.path)
            val ids=(0 until extractor.trackCount).filter {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)==MediaFormat.MIMETYPE_AUDIO_AAC
            }
            extractor.selectTrack(ids[index])
            val bytes=ByteBuffer.allocateDirect(65536)
            var packets=0
            while (true) {
                bytes.clear()
                val n=extractor.readSampleData(bytes,0)
                if (n<0) break
                bytes.position(0).limit(n)
                hash.update(bytes)
                packets++
                extractor.advance()
            }
            assertTrue(packets>10)
            return hash.digest()
        } finally {extractor.release()}
    }
    @Test fun TC_EXT_01_PAS_01_MTR_01() {
        repeat(3) {i->
            val retriever=MediaMetadataRetriever()
            try {
                retriever.setDataSource(File(root,"sample$i.mp4").path)
                assertNotNull(retriever.getFrameAtTime(0))
            } finally {retriever.release()}
        }
        val src=File(root,"sample0.mp4")
        fun digest()=MessageDigest.getInstance("SHA-256").digest(src.readBytes())
        val before=digest()
        val tracks=Engine.inspect(src)
        assertEquals(listOf(48000,44100),tracks.map {it.rate})
        assertEquals(listOf(2,1),tracks.map {it.channels})
        val formats=listOf(Format(),Format("wav"))+listOf(128,192,320).flatMap {listOf(Format("mp3",it),Format("m4a",it,false))}
        for ((i,fmt) in formats.withIndex()) {
            val file=File(root,"out$i.${fmt.kind}")
            val r=Engine.extract(src,file,0,fmt)
            assertEquals(i==0,r.passthrough)
            if (r.passthrough) assertArrayEquals(aac(src,0),aac(file,0))
            assertEquals(tracks.first().seconds,r.seconds,0.5)
            assertTrue(r.rms>0.01 && r.peaks.max()>0.01)
            if (fmt.kind!="m4a" || fmt.direct) {
                assertEquals(1.0,r.bytes/fmt.estimate(tracks.first()),0.1)
            }
        }
        assertTrue(Engine.extract(src,File(root,"second.m4a"),1,Format()).passthrough)
        assertArrayEquals(aac(src,1),aac(File(root,"second.m4a"),0))
        assertArrayEquals(before,digest())
    }
    @Test fun decodedMp3Quality() {
        val hz=44100
        for (tones in listOf(listOf(440),listOf(220,660,1760,4400))) {
            val source=ShortArray(hz) {i->
                (tones.sumOf {sin(i*2*PI*it/hz)}*24000/tones.size).toInt().toShort()
            }
            val energy=source.sumOf {it.toDouble()*it}
            for (channels in 1..2) {
                var baseline=0.0
                for (kbps in listOf(128,192,320)) {
                    val file=File(root,"quality-$channels-$kbps.mp3")
                    file.outputStream().buffered().use {out->
                        val encoder=LayerIII(hz,kbps,channels,out)
                        for (v in source) repeat(channels) {encoder.push(v)}
                        encoder.finish()
                    }
                    val decoded=mutableListOf<Short>()
                    Engine.decodeFirst(file) {pcm,rate,ch->
                        assertEquals(hz,rate)
                        while (pcm.remaining()>=2*ch) {
                            decoded.add(pcm.short)
                            pcm.position(pcm.position()+2*(ch-1))
                        }
                    }
                    assertTrue(decoded.size>=source.size)
                    fun error(lag:Int,n:Int,step:Int):Double {
                        var sum=0.0
                        for (i in 0 until n step step) {
                            val e=decoded[i+lag].toDouble()-source[i]
                            sum+=e*e
                        }
                        return sum
                    }
                    val lag=(0..min(2304,decoded.size-hz)).minBy {error(it,2048,11)}
                    val noise=error(lag,hz,1)
                    val rms=sqrt(noise/hz)/32768
                    val snr=10*log10(energy/noise)
                    val label="$tones $channels ch $kbps kbps lag=$lag SNR=$snr RMS=$rms"
                    if (kbps==128) baseline=rms
                    if (kbps==192) assertTrue(label,snr>=32)
                    if (kbps==320) assertTrue(label,snr>=38 && rms<baseline)
                }
            }
        }
    }

    @Test fun actualDecoderLayoutDrivesEveryEncoder() {
        for (kind in listOf("mp3","wav","m4a")) {
            val file=File(root,"layout.$kind")
            val hz=if (kind=="wav") 48000 else 22050
            val channels=if (kind=="wav") 2 else 6
            Engine.encodeDecoded(file,Format(kind,192,false)) {consume->
                // One second of decoded PCM, deliberately split off frame boundaries
                // of the *encoder*. In surround the only signal is in the center.
                var start=0
                while (start<hz) {
                    val end=min(hz,start+317)
                    val bytes=ByteBuffer.allocate((end-start)*channels*2).order(ByteOrder.LITTLE_ENDIAN)
                    for (i in start until end) repeat(channels) { c->
                        val v=if (channels==2 || c==2) 14000*sin(440*2*PI*i/hz) else 0.0
                        bytes.putShort(v.toInt().toShort())
                    }
                    bytes.flip()
                    consume(bytes,hz,channels)
                    start=end
                }
            }
            val result=Engine.verify(file,kind,false,1.0)
            assertEquals(1.0,result.seconds,0.12)
            assertTrue(result.rms>0.05)
            val ex=MediaExtractor()
            try {
                ex.setDataSource(file.path)
                val fmt=ex.getTrackFormat(0)
                assertEquals(if (kind=="wav") hz else 44100,fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE))
                assertEquals(2,fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT))
            } finally {ex.release()}
        }
    }

    @Test fun samplesStayFreeEvenAtQuota() {
        val rows=List(3) {i->Item.read(File(root,"sample$i.mp4"),"demo").copy(sample=true)}
        val (done,ok)=Batch(rows).runSerial(root,false)
        assertTrue(ok)
        assertEquals(3,done.items.count {it.report!=null})
        assertEquals(0,done.used)
        assertEquals(3,done.left)
        val blocked=rows.first().copy(sample=false)
        val (mixed,all)=Batch(listOf(blocked,rows[1]),used=3).runSerial(root,false)
        assertFalse(all)
        assertNull(mixed.items.first().report)
        assertNotNull(mixed.items.last().report)
        assertEquals(3,mixed.used)
    }

    @Test fun quietEditListAndDamagedOutput() {
        val file=File(root,"quiet.wav")
        val header=ByteBuffer.allocate(44+88200).order(ByteOrder.LITTLE_ENDIAN)
        header.put("RIFF".toByteArray()).putInt(88236).put("WAVEfmt ".toByteArray())
        header.putInt(16).putShort(1).putShort(1).putInt(44100).putInt(88200).putShort(2).putShort(16)
        header.put("data".toByteArray()).putInt(88200)
        repeat(44100) {header.putShort(if (it%2==0) 32 else -32)}
        file.writeBytes(header.array())
        assertEquals(32.0/32768,Engine.verify(file,"wav",false,1.9).rms,1e-6)
        assertTrue(runCatching {Engine.verify(file,"wav",false,2.1)}.isFailure)
        header.array().fill(0,44)
        file.writeBytes(header.array())
        assertTrue(runCatching {Engine.verify(file,"wav",false,1.0)}.isFailure)
        file.writeBytes(ByteArray(44))
        assertTrue(runCatching {Engine.verify(file,"wav",false,1.0)}.isFailure)
    }

    @Test fun TC_BAT_01_IAP_01() {
        val items=List(12) { i->
            val src=File(root,"sample${i%3}.mp4").copyTo(File(root,"in$i.mp4"))
            Item.read(src,src.name)
        }
        val broken=File(root,items[3].source)
        broken.writeText("damaged")
        val b=Batch(items,Format("mp3"),"clip")
        val (limited,all)=b.runSerial(root,false)
        assertFalse(all)
        assertEquals(3,limited.used)
        assertEquals(3,limited.items.count {it.report!=null})
        val order=mutableListOf<Int>()
        val (next,done)=b.runSerial(root,true) {_,i->order.add(i)}
        assertTrue(done)
        assertEquals((0..11).toList(),order)
        assertEquals(next,Batch.load(root))
        assertTrue(next.items[3].failed)
        assertEquals(11,next.items.count {it.report!=null})
        File(root,"sample0.mp4").copyTo(broken,true)
        order.clear()
        val fixed=next.runSerial(root,true,true){_,i->order.add(i)}.first
        assertEquals(listOf(3),order)
        assertTrue(fixed.items.all {it.report!=null})
        ZipFile(fixed.export(root,true).single()).use { zip ->
            assertEquals(12,zip.size())
            for ((i,row) in fixed.items.withIndex()) {
                val entry=zip.getEntry("clip-"+(i+1).toString().padStart(3,'0')+".mp3")
                val bytes=zip.getInputStream(entry).use {it.readBytes()}
                assertEquals("ID3",String(bytes,0,3))
                assertArrayEquals(row.result(root,"mp3").readBytes(),bytes)
            }
        }
    }
    @Test fun TC_SHR_01() {
        val row=Item.read(File(root,"sample0.mp4"),"private.mp4")
        val data=Payload(Batch(listOf(row)),listOf(.12,.77,.61),false)
        val bitmap=data.card(ctx,"Space saved")
        assertEquals(1080,bitmap.width)
        assertEquals(1350,bitmap.height)
        assertNotEquals(bitmap.getPixel(0,0),bitmap.getPixel(920,1200))
        assertTrue(bitmap.sameAs(data.card(ctx,"Space saved",true)))
        assertFalse(bitmap.sameAs(data.card(ctx,"Space saved",false)))
        assertNotNull(ctx.resources.getFont(R.font.plus_jakarta_sans_semibold))
    }
}

@RunWith(AndroidJUnit4::class)
@SdkSuppress(minSdkVersion=35)
class Screens {
    @get:Rule val compose=createAndroidComposeRule<MainActivity>()
    private fun capture(name:String) {
        if (name.startsWith("deck-")) {
            compose.waitUntil(45000) {
                compose.onAllNodesWithTag("thumbnail-loaded",useUnmergedTree=true)
                    .fetchSemanticsNodes().size==3 &&
                    compose.onAllNodesWithTag("waveform-loaded",useUnmergedTree=true)
                        .fetchSemanticsNodes().size==1
            }
        }
        compose.waitForIdle()
        val bitmap=compose.onRoot().captureToImage().asAndroidBitmap()
        val values=ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME,"$name.png")
            put(MediaStore.MediaColumns.MIME_TYPE,"image/png")
            put(MediaStore.MediaColumns.RELATIVE_PATH,"Pictures/TrackCrate")
        }
        val resolver=compose.activity.contentResolver
        val uri=requireNotNull(resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,values))
        requireNotNull(resolver.openOutputStream(uri)).use {check(bitmap.compress(Bitmap.CompressFormat.PNG,100,it))}
    }
    @Test fun TC_L10N_01() {
        val activity=compose.activity
        val vm=activity.vm
        var dark by mutableStateOf(false)
        var scale by mutableFloatStateOf(1f)
        compose.runOnUiThread {
            vm.language="en"
            activity.setContent {
                val density=LocalDensity.current
                val config=Configuration(LocalConfiguration.current).apply {fontScale=scale}
                CompositionLocalProvider(LocalConfiguration provides config,LocalDensity provides Density(density.density,scale)) {
                    activity.Root(dark)
                }
            }
        }
        compose.waitUntil(90000) {!vm.busy && vm.batch.items.size==3}
        assertTrue(vm.hideFilenames)
        compose.onNodeWithTag("share").assertIsDisplayed()
        capture("deck-light")
        compose.runOnIdle {dark=true}
        capture("deck-dark")
        compose.runOnIdle {dark=false;vm.extract()}
        compose.waitUntil(90000) {!vm.busy && vm.page==Page.INSPECTOR}
        assertTrue(vm.batch.items.all {it.report!=null})
        assertEquals(0,vm.batch.used)
        assertEquals(-1,vm.working)
        capture("inspector")
        compose.runOnIdle {vm.back()}
        compose.onNodeWithTag("settings").performClick()
        compose.onNodeWithText("Language").assertIsDisplayed()
        compose.onNodeWithText("English",useUnmergedTree=true).assertIsDisplayed()
        compose.onNodeWithTag("card").assertExists()
        compose.onNodeWithText("Privacy Policy").assertIsDisplayed()
        capture("settings")
        compose.runOnIdle {vm.back()}
        compose.onNodeWithTag("share").performClick()
        compose.onNodeWithTag("card").assertExists()
        capture("share")
        val initial=vm.batch
        compose.runOnIdle {
            vm.back()
            vm.batch=initial.copy(items=initial.items.map {it.copy(sample=false)},used=3)
            vm.extract()
            assertEquals(Page.PAYWALL,vm.page)
        }
        compose.onNodeWithTag("card").assertDoesNotExist()
        capture("paywall")
        for (lang in listOf("zh-Hant","ja","de")) {
            compose.runOnIdle {vm.batch=initial;vm.page=Page.DECK;vm.language=lang}
            capture("deck-$lang")
        }
        compose.runOnIdle {scale=2f}
        for (rate in listOf(128,192,320,0)) {
            compose.onNodeWithTag("bitrate-$rate").assertIsDisplayed().assertHasClickAction()
        }
        compose.onNodeWithTag("bitrate-320").performClick().assertIsSelected()
        compose.onNodeWithTag("bitrate-0").assertTextEquals("Direktkopie").performClick().assertIsSelected()
        compose.runOnIdle {assertTrue(vm.batch.format.direct)}
        capture("deck-de-2.0x-large")
        compose.runOnIdle {vm.navigate(Page.SETTINGS)}
        compose.onNodeWithText("Sprache").assertIsDisplayed()
        compose.onNodeWithText("Deutsch",useUnmergedTree=true).assertIsDisplayed()
        capture("settings-de-2.0x-large")
    }
}
