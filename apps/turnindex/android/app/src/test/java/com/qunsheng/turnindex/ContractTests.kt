package com.qunsheng.turnindex

import android.content.Context
import android.graphics.BitmapFactory
import androidx.test.core.app.ApplicationProvider
import com.android.billingclient.api.AcknowledgePurchaseResponseListener
import com.android.billingclient.api.BillingClient.BillingResponseCode
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.Purchase
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.serialization.decodeFromString
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File
import java.security.MessageDigest
import java.util.zip.ZipFile
import javax.xml.parsers.DocumentBuilderFactory

@RunWith(RobolectricTestRunner::class)
@Config(sdk=[34])
class ContractTests {
    private lateinit var ctx:Context
    private lateinit var root:File
    private lateinit var samples:List<Project>
    private lateinit var journal:Journal
    @Before fun setUp() {
        ctx=ApplicationProvider.getApplicationContext()
        root=File(ctx.cacheDir,"tests").apply { mkdirs() }
        samples=ctx.assets.open("samples.json").bufferedReader().use { codec.decodeFromString<List<Project>>(it.readText()) }
        journal=Journal(File(root,"library.json"))
    }
    @After fun tearDown() { root.deleteRecursively() }
    private fun source(p:Project):File {
        val file=File(root,p.audio)
        ctx.assets.open(p.audio).use { input -> file.outputStream().use { input.copyTo(it) } }
        return file
    }
    @Test fun TC_TRN_01() {
        for(seed in samples) {
            val wav=File(root,"working.wav")
            val empty=Audio.decode(source(seed),wav,seed.title,"Speaker")
            var p=Audio.chunk(wav,empty,75)
            assertEquals(1,p.turns.size)
            assertTrue(p.active>0)
            while(!p.complete) {
                val before=p.turns
                journal.save(Library(listOf(p)))
                p=Audio.chunk(wav,journal.read().projects.single(),25)
                assertEquals(before,p.turns.take(before.size))
            }
            assertEquals(Audio.chunk(wav,empty),p)
            assertTrue(p.turns.size>=3)
            assertEquals(seed.turns.map { it.startMs },p.turns.map { it.startMs })
            assertTrue(p.turns.all { it.startMs<it.endMs })
            assertTrue(p.turns.zipWithNext().all { (a,b) -> a.endMs<=b.startMs })
        }
    }
    @Test fun TC_SPK_01() {
        val initial=samples.first().change(Speaker(0,"Speaker 1",0))
        val renamed=initial.change(Speaker(0,"Dr. Sarah Lin",0))
        journal.save(Library(listOf(renamed)))
        val p=journal.read().projects.single()
        assertEquals(2,p.turns.count { p.person(it).name=="Dr. Sarah Lin" })
        assertFalse(p.transcript().contains("Speaker 1"))
        val merged=p.merge(2,1)
        assertEquals(2,merged.speakers.size)
        assertEquals(2,merged.turns.count { it.speaker==1 })
        assertEquals(100,merged.percentages().sum())
    }
    @Test fun TC_GLS_01() {
        val file=source(samples[2])
        fun hash()=MessageDigest.getInstance("SHA-256").digest(file.readBytes())
        val original=hash()
        val lib=Library(samples,rules=listOf(Rule("kubernets","Kubernetes")))
        assertEquals(lib,lib.applyRules("sample0"))
        val after=lib.applyRules(null)
        assertTrue(after.projects[2].transcript().contains("Kubernetes"))
        journal.save(after)
        assertEquals(samples.map { it.turns },journal.read().restore().projects.map { it.turns })
        assertArrayEquals(original,hash())
    }
    @Test fun TC_EXP_01() {
        val projects=samples.map { it.change(Speaker(0,"Dr. Sarah Lin & <Team>",0)) }
        val archive=File(root,"TurnIndex-Backup.zip")
        archive.writeBytes(Export.backup(projects,Library(projects).rules))
        ZipFile(archive).use { z ->
            assertNotNull(z.getEntry("metadata.json"))
            for(p in projects) {
                val json=z.getInputStream(z.getEntry(p.id+".json")).bufferedReader().use { it.readText() }
                assertEquals(p,codec.decodeFromString<Project>(json))
                assertArrayEquals(p.transcript().toByteArray(),z.getInputStream(z.getEntry(p.id+".txt")).use { it.readBytes() })
                for(md in listOf(false,true)) {
                    val file=File(root,if(md) "test.md" else "test.txt")
                    file.writeText(p.transcript(md))
                    assertTrue(file.readText().contains(if(md) "**[00:00] Dr. Sarah Lin" else "[00:00] Dr. Sarah Lin"))
                }
                val word=File(root,"test.docx")
                word.writeBytes(Export.docx(p))
                ZipFile(word).use { doc ->
                    assertNotNull(doc.getEntry("[Content_Types].xml"))
                    assertNotNull(doc.getEntry("_rels/.rels"))
                    val xml=doc.getInputStream(doc.getEntry("word/document.xml")).use { it.readBytes() }
                    val body=String(xml)
                    DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(xml.inputStream())
                    assertTrue(body.contains("[00:00] Dr. Sarah Lin &amp; &lt;Team&gt;"))
                    assertTrue(body.contains(p.turns.first().text))
                }
            }
        }
    }
    @Test fun TC_IAP_01_REV_01() {
        val lib=Library(listOf(samples.first().copy(sample=false)),first=1_700_000_000_000L)
        assertTrue(lib.permits(1196000,false))
        assertFalse(lib.permits(1196001,false))
        assertTrue(lib.permits(1196001,true))
        assertFalse(lib.review(lib.first+299999,true,false))
        assertFalse(lib.review(lib.first+300000,false,false))
        assertFalse(lib.review(lib.first+300000,true,true))
        assertTrue(lib.review(lib.first+300000,true,false))
        val done=lib.copy(last=lib.first+300000)
        assertFalse(done.review(done.last+10000,true,false))
        assertTrue(done.review(done.last+30L*86400000,true,false))
    }
    @Test @GraphicsMode(GraphicsMode.Mode.NATIVE)
    fun TC_SHR_01_L10N_01_ISO_01() {
        assertEquals("com.qunsheng.turnindex",ctx.packageName)
        assertNotNull(ctx.resources.getFont(R.font.space_grotesk_semibold))
        assertTrue(Library(samples).anonymize)
        val p=samples[0].change(samples[0].turns[1].copy(text="Maya Chen mentioned Q4 Product Review"))
        assertEquals("Speaker A mentioned …",p.quote(true))
        val card=QuoteCard.make(p)
        val png=File(root,"quote.png")
        png.outputStream().use { assertTrue(card.compress(android.graphics.Bitmap.CompressFormat.PNG,100,it)) }
        val image=requireNotNull(BitmapFactory.decodeFile(png.path))
        assertEquals(1080,image.width)
        assertEquals(1350,image.height)
        assertNotEquals(image.getPixel(0,0),image.getPixel(120,840))
    }
    @Test fun TC_IAP_02_pendingOwnedRestore() {
        val ctx = ApplicationProvider.getApplicationContext<Context>()
        val billing = BillingManager(ctx) {}
        fun transaction(state: Int) = Purchase("""{"productId":"$PRODUCT_ID","purchaseState":$state,"acknowledged":true,"purchaseToken":"test"}""","")
        billing.process(listOf(transaction(4)),true)
        assertFalse(billing.pro)
        billing.process(listOf(transaction(0)),false)
        assertTrue(billing.pro)
        val restored = BillingManager(ctx) {}
        assertTrue(restored.pro)
        restored.process(emptyList(),true)
        assertFalse(restored.pro)
        restored.process(listOf(transaction(0)),true)
        assertTrue(restored.pro)
        restored.close()
        billing.close()
    }
    @Test @org.robolectric.annotation.LooperMode(org.robolectric.annotation.LooperMode.Mode.PAUSED)
    fun purchaseWaitsForSuccessfulAcknowledgement() {
        val events=mutableListOf<Int>()
        val billing=BillingManager(ctx) { events.add(it) }
        val prefs=ctx.getSharedPreferences("play",Context.MODE_PRIVATE)
        val owned=Purchase("""{"productId":"$PRODUCT_ID","purchaseState":0,"acknowledged":false,"purchaseToken":"test"}""","")
        try {
            billing.process(emptyList(),true)
            for(code in listOf(BillingResponseCode.ERROR,BillingResponseCode.OK)) {
                events.clear()
                lateinit var reply:AcknowledgePurchaseResponseListener
                billing.process(listOf(owned),false) { params,listener ->
                    assertEquals("test",params.purchaseToken)
                    reply=listener
                }
                assertFalse(billing.pro)
                assertFalse(prefs.getBoolean("pro",false))
                assertTrue(events.isEmpty())
                reply.onAcknowledgePurchaseResponse(BillingResult.newBuilder().setResponseCode(code).build())
                org.robolectric.Shadows.shadowOf(android.os.Looper.getMainLooper()).idle()
                val granted=code==BillingResponseCode.OK
                assertEquals(granted,billing.pro)
                assertEquals(granted,prefs.getBoolean("pro",false))
                assertEquals(listOf(if(granted) R.string.saved else R.string.error_message),events)
            }
        } finally { billing.close() }
    }

    @Test fun unusedSpeakersSurviveUntilFinalChunk() {
        val roster=listOf(Speaker(0,"First",0),Speaker(1,"Second",1))
        val p=Project("audio","memo","audio.wav",false,16000,640,roster)
        val partial=p.consume(ShortArray(320))
        assertEquals(roster,partial.speakers)
        assertEquals(roster.take(1),partial.consume(ShortArray(320)).speakers)
    }

    @Test fun twoVoicesAndCheckpointConsistency() {
        fun tone(hz:Int)=ShortArray(9600) { (131*kotlin.math.sin(2*Math.PI*hz*it/16000)).toInt().toShort() }
        val low=tone(130)
        val pause=ShortArray(8000)
        val pcm=low+pause+tone(260)+pause+low
        val initial=Project("audio","memo","audio.wav",false,16000,pcm.size.toLong(),listOf(Speaker(0,"Speaker 1",0)))
        val whole=initial.consume(pcm)
        assertEquals(listOf(0,1,0),whole.turns.map { it.speaker })
        assertEquals(2,whole.speakers.size)
        var checkpoint=initial
        for(i in pcm.indices step 3200) {
            checkpoint=checkpoint.consume(pcm.copyOfRange(i,minOf(pcm.size,i+3200)))
            journal.save(Library(listOf(checkpoint)))
            checkpoint=journal.read().projects.single()
        }
        assertEquals(whole,checkpoint)
        val single=low+ShortArray(4000)+low
        val p=initial.copy(frames=single.size.toLong()).consume(single)
        assertEquals(1,p.speakers.size)
        assertEquals(1,p.turns.size)
        assertEquals("Speaker A has 10 minutes",p.change(p.turns.first().copy(text="Speaker 1 has 10 minutes")).quote(true))
        val lib=Library(samples+p)
        journal.save(lib.delete(p.id).delete(p.id))
        assertEquals(lib.used,journal.read().used)
        assertEquals(samples,journal.read().projects)
    }

    @Test fun wavDepthFloatExtensibleAndQuotaProbe() {
        for((tag,bits) in listOf(1 to 8,1 to 16,1 to 24,1 to 32,3 to 32,0xfffe to 24,0xfffe to 32)) {
            val ext=tag==0xfffe
            val float=tag==3 || (ext && bits==32)
            val stride=bits/8
            val fmt=if(ext) 40 else 16
            val data=java.nio.ByteBuffer.allocate(28+fmt+4*stride).order(java.nio.ByteOrder.LITTLE_ENDIAN)
            data.put("RIFF".toByteArray()).putInt(data.capacity()-8).put("WAVEfmt ".toByteArray()).putInt(fmt)
                .putShort(tag.toShort()).putShort(1).putInt(16000).putInt(16000*stride).putShort(stride.toShort()).putShort(bits.toShort())
            if(ext) data.putShort(22).putShort(bits.toShort()).putInt(0).putInt(if(float) 3 else 1)
                .putInt(0x00100000).putInt(0xaa000080.toInt()).putInt(0x719b3800)
            data.put("data".toByteArray()).putInt(4*stride)
            val expected=shortArrayOf(-32768,-16384,0,16384)
            for(v in expected) when {
                float -> data.putFloat(v/32768f)
                bits==8 -> data.put((128+v/256).toByte())
                bits==16 -> data.putShort(v)
                bits==24 -> data.put(0.toByte()).putShort(v)
                else -> data.putInt(v.toInt() shl 16)
            }
            val src=File(root,"raw.wav").apply { writeBytes(data.array()) }
            val dst=File(root,"decoded.wav")
            val p=Audio.decode(src,dst,"audio","Speaker")
            assertEquals(4L,p.frames)
            assertEquals(1L,src.inputStream().use { Audio.headerDuration(it) }!!)
            val actual=ShortArray(4)
            java.nio.ByteBuffer.wrap(dst.readBytes(),44,8).order(java.nio.ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(actual)
            assertArrayEquals(expected,actual)
            // A header alone must be enough to reject 30 minutes before any PCM copy.
            data.putInt(24+fmt,1800*16000*stride)
            val duration=Audio.headerDuration(data.array().copyOf(28+fmt).inputStream())!!
            assertEquals(1800000L,duration)
            assertFalse(Library(samples).permits(duration,false))
        }
        val caf=java.nio.ByteBuffer.allocate(52).put("caff".toByteArray()).putInt(0)
            .put("desc".toByteArray()).putLong(32).putDouble(44100.0).put("aac ".toByteArray())
        assertNull(Audio.headerDuration(caf.array().inputStream()))
    }

    @Test fun corruptJournalIsQuarantinedAndWritable() {
        val disk=File(root,"library.json")
        disk.writeText("{invalid")
        val fresh=Library(samples)
        assertEquals(fresh,journal.loadOrRecover(fresh))
        assertEquals("{invalid",File(root,"library.json.bak").readText())
        journal.save(fresh.copy(language="de"))
        assertEquals("de",journal.read().language)
    }

    @Test fun cancellationStopsBeforeTheNextTurn() = kotlinx.coroutines.runBlocking {
        var calls=0
        val job=launch {
            OfflineSpeech.recognizeTurns(samples.first(),0) {
                calls++
                cancel()
                "first turn"
            }
        }
        job.join()
        assertTrue(job.isCancelled)
        assertEquals(1,calls)
    }

    @Test fun recognitionKeepsTurnIdentityAndSurvivesUnavailablePack() = kotlinx.coroutines.runBlocking {
        val source=samples.first()
        val indexed=source.copy(turns=source.turns.map { it.copy(text="") })
        val result=OfflineSpeech.recognizeTurns(indexed,0) { "word at ${it.startMs}" }
        assertEquals(indexed.turns.map { "word at ${it.startMs}" },result.turns.map { it.text })
        assertFalse(result.speechUnavailable)
        val missing=OfflineSpeech.recognizeTurns(indexed,0) { null }
        assertTrue(missing.speechUnavailable)
        assertEquals(indexed.turns,missing.turns)
        assertEquals(indexed.speakers,missing.speakers)
    }

    @Test @org.robolectric.annotation.LooperMode(org.robolectric.annotation.LooperMode.Mode.PAUSED)
    fun billingWorkerCallbacksWaitForMainLooper() {
        val main=android.os.Looper.getMainLooper()
        val events=mutableListOf<Pair<Int,Boolean>>()
        val billing=BillingManager(ctx) { events.add(it to (android.os.Looper.myLooper()===main)) }
        billing.process(emptyList(),true)
        val ok=com.android.billingclient.api.BillingResult.newBuilder().setResponseCode(0).build()
        val owned=Purchase("""{"productId":"$PRODUCT_ID","purchaseState":0,"acknowledged":true,"purchaseToken":"worker"}""","")
        Thread { billing.onPurchasesUpdated(ok,mutableListOf(owned)) }.apply { start(); join() }
        assertFalse(billing.pro)
        assertTrue(events.isEmpty())
        org.robolectric.Shadows.shadowOf(main).idle()
        assertTrue(billing.pro)
        assertEquals(listOf(R.string.saved to true),events)
        Thread { billing.onBillingServiceDisconnected() }.apply { start(); join() }
        org.robolectric.Shadows.shadowOf(main).idle()
        assertFalse(billing.loading)
        billing.close()
        org.robolectric.Shadows.shadowOf(main).idleFor(java.time.Duration.ofSeconds(2))
        assertFalse(billing.loading)
    }
}
