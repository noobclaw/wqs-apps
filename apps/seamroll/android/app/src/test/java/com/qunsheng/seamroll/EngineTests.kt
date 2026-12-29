package com.qunsheng.seamroll

import android.content.Context
import android.graphics.*
import android.net.Uri
import androidx.test.core.app.ApplicationProvider
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.Purchase
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.*
import java.security.MessageDigest
import java.util.zip.*

@RunWith(RobolectricTestRunner::class)
@Config(sdk=[34])
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class EngineTests {
    private val context get() = ApplicationProvider.getApplicationContext<Context>()
    private val disk by lazy { Disk(context) }
    private fun sample(id: String) = Frame(id,720,1230,true)
    private fun fixture(name: String,wide: Boolean): Bitmap {
        val image = context.assets.open("$name.png").use { BitmapFactory.decodeStream(it)!! }
        if (!wide) return image
        val matrix = Matrix().apply { setValues(floatArrayOf(0f,1f,0f,1f,0f,0f,0f,0f,1f)) }
        return Bitmap.createBitmap(image,0,0,image.width,image.height,matrix,false)
    }

    @Test fun matcherAndLoupe() {
        for (name in listOf("chat","log")) for (wide in listOf(false,true)) {
            val a = fixture(name+"0",wide)
            val b = fixture(name+"1",wide)
            val s = Matcher.find(a,b,wide,true)
            assertEquals(120,s.top)
            assertEquals(90,s.bottom)
            assertTrue(s.auto && kotlin.math.abs(180-s.overlap)<=2)
            val g = ghost(a,b,s,wide,true)
            for (y in 0 until g.height) for (x in 0 until g.width) assertEquals(Color.BLACK,g.getPixel(x,y))
            for (overlap in listOf(1,45,95,96)) {
                val strip = ghost(a,b,s.copy(overlap=overlap),wide,true)
                assertEquals(96,if (wide) strip.width else strip.height)
                strip.recycle()
            }
            val off = Matcher.find(a,b,wide,false)
            assertEquals(0,off.top+off.bottom)
            val frames = List(2) { Frame(name+it,a.width,a.height,true) }
            val roll = Roll(frames,wide).edit(0,s)
            for (delta in listOf(-10,-1,1,10)) {
                val edited = roll.edit(0,s.copy(overlap=s.overlap+delta,auto=false))
                assertEquals(roll.length-delta,edited.length)
                disk.save(edited)
                assertEquals(edited,Disk(context).restore())
            }
        }
    }
    @Test fun clockTickInFixedHeader() {
        val a = fixture("chat0",false)
        val b = checkNotNull(fixture("chat1",false).copy(Bitmap.Config.ARGB_8888,true))
        // Replace the last minute digit at 9:41 with a block '2'.
        val digit = listOf("111","001","111","100","111")
        for (y in 0 until 20) for (x in 0 until 12) {
            b.setPixel(72+x,19+y,if (digit[y/4][x/4]=='1') Color.BLACK else Color.WHITE)
        }
        val seam = Matcher.find(a,b,false,true)
        assertEquals(120,seam.top)
        assertEquals(90,seam.bottom)
        assertTrue(seam.auto && kotlin.math.abs(180-seam.overlap)<=2)
    }
    @Test fun failedImportLeavesNoCopy() {
        val valid = File.createTempFile("valid",".png",context.cacheDir)
        val source = File.createTempFile("invalid",".png",context.cacheDir)
        try {
            valid.writeBytes(context.assets.open("chat0.png").use { it.readBytes() })
            source.writeText("invalid image")
            val before = disk.base.listFiles()!!.toSet()
            val batch = listOf(Uri.fromFile(valid),Uri.fromFile(source))
            assertThrows(Exception::class.java) { disk.matchAndSave(Roll(),batch) }
            assertEquals(before,disk.base.listFiles()!!.toSet())
        } finally { valid.delete(); source.delete() }
    }
    @Test fun mixedSequence() {
        val frames = listOf("chat0","chat1","log0","chat2","chat3").map(::sample)
        val roll = Roll(frames).match(disk::load)
        assertEquals(frames,roll.frames)
        assertTrue(roll[0].auto && roll[3].auto)
        assertEquals(Seam(),roll[1])
        assertEquals(Seam(),roll[2])
    }
    @Test fun orderAndAmbiguousFrames() {
        val frames = (1..5).map { Frame(it.toString(),100,210) }
        var calls = 0
        fun load(f: Frame): Bitmap {
            calls++
            return Bitmap.createBitmap(100,210,Bitmap.Config.ARGB_8888).apply { eraseColor(Color.rgb(f.id.toInt()*30,0,0)) }
        }
        val roll = Roll(frames).match(::load)
        assertEquals(listOf("1","2","3","4","5"),roll.frames.map { it.id })
        assertEquals(1050,roll.height)
        for (i in roll.indices) assertEquals(Seam(),roll[i])
        calls=0
        val next = roll.edit(0,Seam(overlap=7)).copy(frames=frames.take(3)+frames.takeLast(2).reversed()).match(::load)
        assertEquals(4,calls)
        assertEquals(7,next[0].overlap)
        val changed = next.copy(frames=next.frames.reversed()-frames[2]).match(::load)
        assertEquals(listOf("4","5","2","1"),changed.frames.map { it.id })
    }
    @Test fun privacyAndCard() {
        val bytes = context.assets.open("chat0.png").use { it.readBytes() }
        val file = File(disk.base,"original").apply { writeBytes(bytes) }
        val hash = MessageDigest.getInstance("SHA-256")
        val before = hash.digest(file.readBytes())
        val frame = Frame("original",720,1230,bars=listOf(Bar(0f,.3f)))
        val e = Exporter(Roll(listOf(frame)),disk::load)
        val png = disk.output("png")
        e.png(png)
        val a = disk.load(frame)
        val b = BitmapFactory.decodeFile(png.path)!!
        assertFalse(a.sameAs(b))
        assertEquals(a.getPixel(52,800),b.getPixel(52,800))
        assertArrayEquals(before,hash.digest(file.readBytes()))
        val card = e.card(true,"1","SeamRoll")
        assertEquals(1080,card.width)
        assertEquals(1350,card.height)
        assertFalse(card.sameAs(e.card(false,"1","SeamRoll")))
    }
    @Test fun horizontal() {
        val r = Roll(List(3) { Frame("wide$it",1230,720,true) },true).match(disk::load)
        assertEquals(2910,r.width)
        val file = disk.output("png")
        Exporter(r,disk::load).png(file)
        val image = BitmapFactory.decodeFile(file.path)!!
        for (part in r.layout) {
            val source = disk.load(part.frame)
            for (i in 0 until part.length) assertEquals(source.getPixel(part.start+i,200),image.getPixel(part.position+i,200))
        }
    }
    @Test fun thirtyFrameStream() {
        val r = Roll((1..30).map { Frame(it.toString(),1080,2400) })
        val e = Exporter(r) { frame ->
            Bitmap.createBitmap(1080,2400,Bitmap.Config.ARGB_8888).apply { eraseColor(Color.rgb(frame.id.toInt(),135,64)) }
        }
        val file = disk.output("png")
        e.png(file)
        val payload = ByteArrayOutputStream()
        DataInputStream(file.inputStream().buffered()).use { input ->
            assertEquals(-8552249625308161526L,input.readLong())
            while (true) {
                val bytes = ByteArray(input.readInt())
                val tag = ByteArray(4)
                input.readFully(tag)
                input.readFully(bytes)
                val crc = CRC32().apply { update(tag); update(bytes) }
                assertEquals(crc.value.toInt(),input.readInt())
                when (tag.decodeToString()) {
                    "IHDR" -> DataInputStream(bytes.inputStream()).use {
                        assertEquals(1080,it.readInt())
                        assertEquals(72000,it.readInt())
                    }
                    "IDAT" -> payload.write(bytes)
                    "IEND" -> break
                }
            }
        }
        DataInputStream(InflaterInputStream(payload.toByteArray().inputStream()).buffered()).use { data ->
            val row = ByteArray(4321)
            for (y in 0 until 72000) {
                data.readFully(row)
                assertEquals(0,row[0].toInt())
                assertEquals(y/2400+1,row[1].toInt())
                assertEquals(135,row[2].toInt() and 255)
            }
            assertEquals(-1,data.read())
        }
    }
    @Test fun annualSubscriptionRequiresPurchaseAndAcknowledgement() {
        assertEquals(BillingClient.ProductType.SUBS,Store.type)
        assertEquals("com.qunsheng.seamroll.pro_yearly",Store.sku)
        val products = listOf(Store.sku)
        val purchased = Purchase.PurchaseState.PURCHASED
        val ok = BillingClient.BillingResponseCode.OK
        assertFalse(Store.grantsPro(products,Purchase.PurchaseState.PENDING,true,ok))
        assertFalse(Store.grantsPro(listOf("unrelated"),purchased,true))
        assertFalse(Store.grantsPro(products,purchased,false))
        assertFalse(Store.grantsPro(products,purchased,false,BillingClient.BillingResponseCode.ERROR))
        assertTrue(Store.grantsPro(products,purchased,false,ok))
        assertTrue(Store.grantsPro(products,purchased,true))
    }
    @Test fun quotaAndClock() {
        val day = 86400000L
        val initial = Usage(first=0)
        var usage = initial
        repeat(6) { usage = usage.completed(true,0) }
        assertEquals(initial,usage)
        repeat(3) {
            assertTrue(usage.allowed(false,false))
            usage = usage.completed(false,0)
            assertNull(usage.lastReview)
        }
        assertEquals(0,initial.exports)
        assertEquals(usage,initial.completed(false,0,3))
        assertFalse(usage.allowed(false,false))
        assertTrue(usage.allowed(true,false))
        assertTrue(usage.allowed(false,true))
        assertNull(usage.completed(false,3*day).lastReview)
        usage = usage.copy(active=300000)
        assertNull(usage.completed(false,2*day).lastReview)
        usage = usage.completed(false,3*day)
        assertEquals(3*day,usage.lastReview)
        assertEquals(3*day,usage.completed(false,32*day).lastReview)
        assertEquals(33*day,usage.completed(false,33*day).lastReview)
    }
}
