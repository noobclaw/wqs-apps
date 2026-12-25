package com.qunsheng.billstead

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import com.android.billingclient.api.Purchase
import com.qunsheng.billstead.billing.BillingManager
import com.qunsheng.billstead.core.*
import com.qunsheng.billstead.data.*
import com.qunsheng.billstead.model.*
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk=[34])
class QuotaAndReviewTest {
    private val prefs get() = ApplicationProvider.getApplicationContext<Context>().getSharedPreferences("test",0)

    @Test fun TC_IAP_01_onlyConfirmedUniqueExportsCount() {
        prefs.edit().clear().commit()
        val q = QuotaManager(prefs)
        repeat(5) { assertTrue(q.allowed("failed",false)) }
        assertEquals(0,q.used.size)
        repeat(3) {
            val id = "$it"
            assertTrue(q.allowed(id,false))
            assertTrue(q.complete(id))
            assertFalse(q.complete(id))
            if (it == 1) {
                prefs.edit().putString("print","job").putString("printDoc","next").commit()
                assertFalse(q.allowed("another",false))
                assertTrue(q.allowed("next",false))
                prefs.edit().remove("print").commit()
                assertTrue(q.allowed("another",false))
            }
        }
        assertFalse(q.allowed("4",false))
        assertTrue(QuotaManager(prefs).allowed("1",false))
        assertTrue(q.allowed("4",true))
        assertEquals(3,QuotaManager(prefs).used.size)
    }

    @Test fun TC_IAP_02_ownedInventoryPersistsAndRestoresWithoutGrantingPending() {
        val ctx = ApplicationProvider.getApplicationContext<Context>()
        val play = ctx.getSharedPreferences("play",0)
        play.edit().clear().commit()
        val manager = BillingManager(ctx) {}
        fun purchase(state: Int) = Purchase(
            """{"productId":"${AppConfig.PRODUCT}","purchaseState":$state,"acknowledged":true,"purchaseToken":"unit"}""", "")
        manager.process(listOf(purchase(4)),inventory=true)
        assertFalse(manager.pro)
        val purchased = purchase(0)
        manager.process(listOf(purchased),inventory=false)
        assertTrue(manager.pro)
        manager.close()
        val reopened = BillingManager(ctx) {}
        assertTrue(reopened.pro)
        reopened.process(emptyList(),inventory=true)
        assertFalse(reopened.pro)
        reopened.process(listOf(purchased),inventory=true)
        assertTrue(reopened.pro)
        reopened.close()
        play.edit().clear().commit()
    }

    @Test fun TC_REV_01_guardsAndCooldown() {
        prefs.edit().clear().commit()
        var now = 0L
        val m = ReviewPromptManager(prefs) { now }
        now = 299999
        assertFalse(m.eligible(2,false))
        now++
        assertTrue(m.eligible(2,false))
        assertFalse(m.eligible(2,false,true))
        assertFalse(m.eligible(0,true))
        m.suppress()
        now+=299999
        assertFalse(m.eligible(2,false))
        now++
        assertTrue(m.eligible(2,false))
        now=ReviewPromptManager.DAY*3
        assertTrue(m.eligible(0,true))
        assertFalse(m.eligible(3,false))
        prefs.edit().putLong("last",now).commit()
        now+=ReviewPromptManager.COOLDOWN-1
        assertFalse(m.eligible(2,false))
        now++
        assertTrue(m.eligible(2,false))
    }
}
