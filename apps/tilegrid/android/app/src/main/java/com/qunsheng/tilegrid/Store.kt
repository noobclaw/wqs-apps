package com.qunsheng.tilegrid

import android.app.Activity
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.*
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode.OK

class Store(private val activity:Activity) {
    var pro by mutableStateOf(activity.getSharedPreferences("purchase",0).getBoolean(PRODUCT,false))
        private set
    var details by mutableStateOf<ProductDetails?>(null)
        private set
    val displayPrice get()=details?.oneTimePurchaseOfferDetails?.formattedPrice
    var loading by mutableStateOf(true)
        private set
    var failed by mutableStateOf(false)
        private set
    private val main=Handler(Looper.getMainLooper())
    private var connecting=false
    private var pendingRestore=false
    private var pendingQueries=0
    private val acknowledging=mutableSetOf<String>()
    private var closed=false
    private var connectionVersion=0
    private var entitlementVersion=0
    private fun dispatch(action:()->Unit) { main.post { if(!closed) action() } }
    private val client=BillingClient.newBuilder(activity)
        .setListener { result,purchases -> dispatch {
            if(result.responseCode==OK) purchases?.forEach { accept(it) }
            else if(result.responseCode!=BillingClient.BillingResponseCode.USER_CANCELED) failed=true
        } }
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build()).build()

    private fun entitlement(enabled:Boolean) {
        entitlementVersion++
        pro=enabled
        activity.getSharedPreferences("purchase",0).edit().putBoolean(PRODUCT,enabled).apply()
    }
    private fun accept(p:Purchase) {
        if(PRODUCT !in p.products || p.purchaseState!=Purchase.PurchaseState.PURCHASED) return
        if(p.isAcknowledged) { entitlement(true); return }
        if(!acknowledging.add(p.purchaseToken)) return
        loading=true
        val params=AcknowledgePurchaseParams.newBuilder().setPurchaseToken(p.purchaseToken).build()
        client.acknowledgePurchase(params) { result -> dispatch {
            acknowledging.remove(p.purchaseToken)
            if(result.responseCode==OK) entitlement(true) else failed=true
            finishIfIdle()
        } }
    }
    private fun finishIfIdle() {
        if(connecting || pendingQueries>0 || acknowledging.isNotEmpty()) return
        if(pendingRestore && !pro) failed=true
        pendingRestore=false
        loading=false
    }
    private fun connectionFailed() {
        connecting=false
        details=null
        if(pendingRestore) failed=true
        finishIfIdle()
    }
    fun refresh(restore:Boolean=false) {
        if(closed) return
        pendingRestore=pendingRestore || restore
        if(connecting || pendingQueries>0) return
        loading=true; failed=false
        if(client.isReady) return query()
        connecting=true
        val id=++connectionVersion
        main.postDelayed({
            if(!closed && connectionVersion==id && connecting) connectionFailed()
        },10000)
        client.startConnection(object:BillingClientStateListener {
            override fun onBillingServiceDisconnected()=dispatch {
                if(id==connectionVersion && !client.isReady) connectionFailed()
            }
            override fun onBillingSetupFinished(result:BillingResult)=dispatch {
                if(id!=connectionVersion || !connecting) return@dispatch
                if(result.responseCode==OK) {
                    connecting=false
                    query()
                } else connectionFailed()
            }
        })
    }
    private fun query() {
        pendingQueries=2
        val type=BillingClient.ProductType.INAPP
        val product=QueryProductDetailsParams.Product.newBuilder().setProductId(PRODUCT).setProductType(type).build()
        val params=QueryProductDetailsParams.newBuilder().setProductList(listOf(product)).build()
        client.queryProductDetailsAsync(params) { result,items -> dispatch {
            details=if(result.responseCode==OK && client.isReady) items.firstOrNull { it.productId==PRODUCT } else null
            pendingQueries--
            finishIfIdle()
        } }
        val beforeQuery=entitlementVersion
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(type).build()) { result,purchases ->
            dispatch {
                // A purchase update or acknowledgement can arrive before this older snapshot.
                if(beforeQuery==entitlementVersion && result.responseCode==OK) {
                    val found=purchases.firstOrNull { PRODUCT in it.products && it.purchaseState==Purchase.PurchaseState.PURCHASED }
                    if(found!=null) accept(found) else if(acknowledging.isEmpty()) entitlement(false)
                } else if(beforeQuery==entitlementVersion && pendingRestore) failed=true
                pendingQueries--
                finishIfIdle()
            }
        }
    }
    fun buy() {
        if(!client.isReady) return refresh()
        val p=details ?: return refresh()
        val item=BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(p).build()
        val params=BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(item)).build()
        failed=client.launchBillingFlow(activity,params).responseCode!=OK
    }
    fun close() { closed=true; main.removeCallbacksAndMessages(null); client.endConnection() }
}
