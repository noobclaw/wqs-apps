package com.qunsheng.turnindex

import android.content.Context
import android.graphics.BitmapFactory
import androidx.test.core.app.ApplicationProvider
import com.android.billingclient.api.Purchase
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
}
