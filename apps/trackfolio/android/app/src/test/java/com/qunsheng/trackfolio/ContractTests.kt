package com.qunsheng.trackfolio

import android.content.Context
import android.os.Looper
import androidx.test.core.app.ApplicationProvider
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode.*
import java.io.File
import java.util.concurrent.TimeUnit
import org.junit.*
import org.junit.Assert.*
import org.junit.runner.RunWith
import org.robolectric.*
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk=[34])
class ContractTests {
    private val ctx get()=ApplicationProvider.getApplicationContext<Context>()
    @Test fun TC_DAT_01() {
        val root=File(ctx.filesDir,"test")
        val raw=ctx.assets.open(samples.first()).use { it.readBytes() }
        val t=RouteReader.parse(raw)
        val vault=Vault(root)
        assertArrayEquals(raw,vault.copyImport(raw.inputStream(),96))
        vault.save(t,raw)
        vault.index(listOf(t))
        assertEquals(listOf(t),Vault(root).load())
        File(root,"library.json").writeText("bad")
        assertEquals(listOf(t),vault.load())
        assertEquals("bad",File(root,"library.json.bak").readText())
        assertEquals(listOf(t),Vault(root).load())
        assertEquals("bad",File(root,"library.json.bak").readText())
        val archive=vault.backup()
        vault.remove(t)
        assertEquals(listOf(t),vault.restore(archive,emptyList()))
        assertArrayEquals(raw,File(root,t.id+".raw").readBytes())
        assertEquals(listOf(t),vault.restore(archive,listOf(t)))
        assertTrue(runCatching { vault.restore(byteArrayOf(1),emptyList()) }.isFailure)
        assertEquals(listOf(t),vault.load())
        val edited=t.copy(name="Edited")
        vault.save(edited)
        val versions=vault.restore(archive,listOf(edited))
        assertEquals(2,versions.size)
        assertNotEquals(t.id,versions.first().id)
        assertEquals(edited,vault.load().last())
    }
    @Test fun priceRetry() {
        val notices=mutableListOf<Int>()
        val billing=BillingManager(ctx) { notices.add(it) }
        var count=0
        billing.connect={ count++ }
        billing.refresh(true)
        assertTrue(billing.loading)
        val error=BillingResult.newBuilder().setResponseCode(BILLING_UNAVAILABLE).build()
        Thread { billing.onBillingSetupFinished(error) }.apply { start(); join() }
        assertTrue(billing.loading)
        shadowOf(Looper.getMainLooper()).idle()
        assertFalse(billing.loading)
        assertNull(billing.displayPrice)
        assertEquals(listOf(R.string.unavailable),notices)
        billing.refresh()
        assertEquals(2,count)
        billing.close()
    }
    @Test fun yearlyOfferUsesRecurringPhaseAndMatchingToken() {
        assertEquals("com.qunsheng.trackfolio.pro_yearly", PRODUCT_ID)
        // Billing v7 constructs ProductDetails from the Play service JSON.
        val constructor = ProductDetails::class.java.getDeclaredConstructor(String::class.java)
        constructor.isAccessible = true
        fun details(period: String) = constructor.newInstance("""
            {"productId":"$PRODUCT_ID","type":"${BillingClient.ProductType.SUBS}",
             "title":"TrackFolio Pro Annual","name":"TrackFolio Pro Annual","description":"Exports",
             "subscriptionOfferDetails":[{"basePlanId":"annual","offerIdToken":"annual-token",
             "pricingPhases":[{"billingPeriod":"P1W","recurrenceMode":2,"formattedPrice":"Free"},
                              {"billingPeriod":"$period","recurrenceMode":1,"formattedPrice":"EUR 15,49"}]}]}
        """)
        val offer = requireNotNull(details("P1Y").annualOffer())
        assertEquals("annual-token", offer.offerToken)
        assertEquals("EUR 15,49", offer.pricingPhases.pricingPhaseList.last().formattedPrice)
        assertNull(details("P1M").annualOffer())
    }
    @Test fun TC_IAP_01() {
        ctx.getSharedPreferences("play",0).edit().putBoolean("pro",true).putBoolean("acknowledged",true).apply()
        val notices=mutableListOf<Int>()
        val billing=BillingManager(ctx) { notices.add(it) }
        assertFalse(billing.pro)
        fun transaction(state:Int)=Purchase("""{"productId":"$PRODUCT_ID","purchaseState":$state,"acknowledged":true,"purchaseToken":"test"}""","")
        billing.process(listOf(transaction(4)),true)
        assertFalse(billing.pro)
        assertTrue(R.string.pending in notices)
        billing.process(listOf(transaction(0)),false)
        assertTrue(billing.pro)
        val restored=BillingManager(ctx) {}
        assertFalse(restored.pro)
        restored.process(listOf(transaction(0)),true)
        assertTrue(restored.pro)
        restored.process(emptyList(),true)
        assertFalse(restored.pro)
        restored.process(listOf(transaction(0)),true)
        assertTrue(restored.pro)
        restored.close()
        billing.close()
    }
    @Test fun workerCallbacksAcknowledgeAllTokensBeforeGrantingAccess() {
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
        worker {callbacks.getValue("b")(OK)}
        assertFalse(billing.pro)
        main.idle()
        assertTrue(billing.pro)
        assertEquals(listOf(R.string.owned),notices)
        billing.close()
    }

    @Test fun expiredInventoryIgnoresLateAcknowledgement() {
        val billing = BillingManager(ctx) {}
        lateinit var finish: (Int) -> Unit
        billing.acknowledge = { _, callback -> finish = callback }
        val purchase = Purchase("""{"productId":"$PRODUCT_ID","purchaseState":0,"acknowledged":false,"token":"expired"}""","")
        billing.process(listOf(purchase), true)
        billing.process(emptyList(), true)
        finish(OK)
        shadowOf(Looper.getMainLooper()).idle()
        assertFalse(billing.pro)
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

}
