package com.qunsheng.lotmatte

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.android.billingclient.api.Purchase
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File

class PolicyTest {
    @Test fun demoPhotosAreFree() {
        val s = Session(items=listOf(Item(id="demo",name="sample",sample=true)))
        val ids = listOf("demo","1","2","3","4","5")
        assertTrue(s.permits(ids,false))
        assertEquals(5,s.billable(ids).size)
        assertFalse(s.permits(ids+"6",false))
    }

    @Test fun export48MPKeepsExactAspectAndFitsMemory() {
        val heap = 256L*1024*1024
        assertEquals(4096 to 3072,Format.fit(8064,6048))
        assertEquals(4096 to 4096,ExportPlan.make(8064,6048,Format(),heap).size)
        assertEquals(3276 to 4095,ExportPlan.make(8064,6048,Format(ratio=1),heap).size)
        assertEquals(3072 to 4096,ExportPlan.make(6048,8064,Format(ratio=2),heap).size)
        for (mb in listOf(64,96,128,256,512)) for (ratio in 0..2) {
            val bytes = mb*1024L*1024
            val plan = ExportPlan.make(8064,6048,Format(ratio=ratio),bytes)
            val (w,h) = plan.size
            assertTrue(w in 1..4096 && h in 1..4096 && plan.decodeLimit in 1..4096)
            if (ratio == 0) assertEquals(w,h)
            if (ratio == 1) assertEquals(w*5,h*4)
            val input = 4L*plan.decodeLimit*plan.decodeLimit
            assertTrue(input+maxOf(input,input/4+4L*w*h) <= minOf(128L*1024*1024,bytes*3/4))
        }
    }

    private fun checkSegmentation(white: Boolean) {
        val w = 160
        val h = 120
        val expected = ByteArray(w*h)
        val rgb = IntArray(w*h) { i ->
            val x = i%w
            val y = i/w
            val subject = if (white) x in 33..126 && y in 20..99 else (x-76)*(x-76)+(y-55)*(y-55) <= 40*40
            if (subject) expected[i] = -1
            val shade = when {
                !subject && white -> 220+(x+y)/10
                !subject -> 40+x+y/3
                x in 64..88 && y in 34..79 -> 234 // same as the perimeter median
                x < 54 -> 249
                else -> 255
            }
            if (subject && !white) 0xffcc3423.toInt() else 0xff000000.toInt() or (shade*0x010101)
        }
        assertArrayEquals(expected,Matte.segment(rgb,w,h))
    }
    @Test fun whiteSpecularProductHasNoHoles() = checkSegmentation(true)
    @Test fun shadedBackdropIsRemoved() = checkSegmentation(false)

    @Test fun noisySoftWhiteProduct() {
        val w = 160
        val h = 120
        var seed = 42
        fun depth(x: Int, y: Int) = minOf(x-32,127-x,y-24,95-y)
        val rgb = IntArray(w*h) { i ->
            // Four intermediate shades and deterministic ±3 camera noise.
            val step = (depth(i%w,i/w)+5).coerceIn(0,5)
            seed = (seed*25173+13849) % 65536
            val shade = 228 + (22*step+2)/5 + seed%7 - 3
            0xff000000.toInt() or (shade*0x010101)
        }
        val mask = Matte.segment(rgb,w,h)
        var retained = 0
        var background = 0
        for (i in mask.indices) {
            val d = depth(i%w,i/w)
            if (d >= 0 && mask[i].toInt() == -1) retained++
            if (d <= -5 && mask[i].toInt() != 0) background++
        }
        assertTrue(retained > 0.85*96*72)
        assertEquals(0,background)
    }

    @Test fun TC_IAP_01() {
        val free = Session(counted=(1..5).map { it.toString() }.toSet())
        assertTrue(free.permits(listOf("1","1"),false))
        assertFalse(free.permits(listOf("6"),false))
        assertTrue(free.permits(listOf("6"),true))
        assertFalse(Session().permits((1..6).map { it.toString() },false))
    }
    @Test fun TC_REV_01() {
        val s = Session(first=1000)
        assertFalse(s.review(301000,false))
        val done = s.copy(batchDone=true)
        assertFalse(done.review(300999,false))
        assertFalse(done.review(301000,true))
        assertTrue(done.review(301000,false))
        val shown = done.copy(last=301000)
        assertFalse(shown.review(500000,false))
        assertTrue(shown.review(301000+30L*86400000,false))
    }
    @Test fun framingAndNames() {
        assertEquals(120 to 120,Format().size(120,100))
        assertEquals(96 to 120,Format(ratio=1).size(120,100))
        assertEquals(120 to 100,Format(ratio=2).size(120,100))
        assertEquals("sku-001.png",Format(prefix="../sku").name(1))
        assertEquals("sku-100.jpg",Format(kind=2).name(100))
    }
}

@RunWith(RobolectricTestRunner::class)
@Config(sdk=[34])
class JournalTest {
    @Test fun allFailedZipLeavesNoArchiveOrCharges() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val disk = Studio(File(context.cacheDir,"failed-zip"))
        val items = List(2) { Item(name="missing$it",stage=Stage.READY) }
        val result = disk.deliver(Session(items),"",Delivery.ZIP,disk.root,{ fail() }) { _,_ ->
            assertFalse(disk.file("LotMatte.zip").exists())
        }
        assertTrue(result.failed)
        assertNull(result.zip)
        assertFalse(disk.file("LotMatte.zip").exists())
        assertTrue(result.session.items.all { it.stage == Stage.FAILED })
        assertTrue(result.session.counted.isEmpty())
        assertEquals(result.session,disk.load())
    }

    @Test fun corruptJournalCanBeReplaced() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val disk = Studio(File(context.cacheDir,"corrupt"))
        disk.file("queue.json").writeText("{broken")
        assertNull(disk.load())
        val next = Session()
        disk.persist(next)
        assertEquals(next,disk.load())
    }

    @Test fun passiveInventoryIsSilentAndExplicitRestoreGivesFeedback() {
        val notices = mutableListOf<Int>()
        val billing = BillingManager(ApplicationProvider.getApplicationContext<Context>()) { notices.add(it) }
        fun purchase(state: Int) = Purchase("""{"productId":"$PRODUCT_ID","purchaseState":$state,"acknowledged":true,"purchaseToken":"test"}""","")
        billing.process(listOf(purchase(4)),true)
        assertTrue(notices.isEmpty())
        billing.process(listOf(purchase(4)),true,true)
        billing.process(emptyList(),true,true)
        billing.process(listOf(purchase(0)),true,true)
        assertEquals(listOf(R.string.pending,R.string.nothing_to_restore,R.string.restored),notices)
        billing.close()
    }

    @Test fun TC_DAT_01() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val folder = File(context.cacheDir,"queue")
        val disk = Studio(folder)
        val recipe = Recipe(listOf(Stroke(false,0.1f,listOf(Dot(0.5f,0.5f)))))
        val state = Session(items=List(100) { Item(name="item$it",recipe=recipe) },
            format=Format(prefix="stock"),counted=setOf("first"),language="de")
        disk.persist(state)
        assertEquals(state,Studio(folder).load())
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
