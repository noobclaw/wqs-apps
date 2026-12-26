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
