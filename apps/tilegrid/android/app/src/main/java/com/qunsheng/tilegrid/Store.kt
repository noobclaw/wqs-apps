package com.qunsheng.tilegrid

import android.app.Activity
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.*
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode.OK

internal const val PRODUCT = "com.qunsheng.tilegrid.pro_yearly"
internal const val PRODUCT_TYPE = BillingClient.ProductType.SUBS

private fun purchased(products:List<String>,state:Int) =
    PRODUCT in products && state==Purchase.PurchaseState.PURCHASED

internal fun grantsPro(products:List<String>,state:Int,acknowledged:Boolean,ackResponse:Int?=null) =
    purchased(products,state) && (acknowledged || ackResponse==OK)

class Store(private val activity:Activity) {
    var pro by mutableStateOf(false)
        private set
    private var details by mutableStateOf<ProductDetails?>(null)
    private val annualOffer get()=details?.subscriptionOfferDetails?.firstOrNull()?.takeIf { offer ->
        val phase=offer.pricingPhases.pricingPhaseList.lastOrNull() ?: return@takeIf false
        offer.offerToken.isNotBlank() && phase.billingPeriod=="P1Y" &&
            phase.recurrenceMode==ProductDetails.RecurrenceMode.INFINITE_RECURRING
    }
    val displayPrice get()=annualOffer?.pricingPhases?.pricingPhaseList?.lastOrNull()?.formattedPrice?.takeIf { it.isNotBlank() }
    var loading by mutableStateOf(true)
        private set
    var status by mutableStateOf<String?>(null)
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
            else if(result.responseCode!=BillingClient.BillingResponseCode.USER_CANCELED) status="error"
        } }
        // Billing v7 requires this acknowledgement of pending payments even for SUBS.
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build()).build()

    private fun entitlement(enabled:Boolean) {
        entitlementVersion++
        pro=enabled
    }
    private fun accept(p:Purchase) {
        if(!purchased(p.products,p.purchaseState)) return
        if(grantsPro(p.products,p.purchaseState,p.isAcknowledged)) { entitlement(true); return }
        if(!acknowledging.add(p.purchaseToken)) return
        entitlement(false)
        loading=true
        val params=AcknowledgePurchaseParams.newBuilder().setPurchaseToken(p.purchaseToken).build()
        client.acknowledgePurchase(params) { result -> dispatch {
            acknowledging.remove(p.purchaseToken)
            if(grantsPro(p.products,p.purchaseState,p.isAcknowledged,result.responseCode)) entitlement(true)
            else status="error"
            finishIfIdle()
        } }
    }
    private fun finishIfIdle() {
        if(connecting || pendingQueries>0 || acknowledging.isNotEmpty()) return
        if(pendingRestore) status=when {
            status!=null -> "restore_error"
            pro -> "restored"
            else -> "inactive"
        }
        pendingRestore=false
        loading=false
    }
    private fun connectionFailed() {
        connecting=false
        details=null
        if(pendingRestore) status="error"
        finishIfIdle()
    }
    fun refresh(restore:Boolean=false) {
        if(closed) return
        pendingRestore=pendingRestore || restore
        if(connecting || pendingQueries>0) return
        loading=true; status=null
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
        val product=QueryProductDetailsParams.Product.newBuilder().setProductId(PRODUCT).setProductType(PRODUCT_TYPE).build()
        val params=QueryProductDetailsParams.newBuilder().setProductList(listOf(product)).build()
        client.queryProductDetailsAsync(params) { result,items -> dispatch {
            details=if(result.responseCode==OK && client.isReady) items.firstOrNull { it.productId==PRODUCT } else null
            pendingQueries--
            finishIfIdle()
        } }
        val beforeQuery=entitlementVersion
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(PRODUCT_TYPE).build()) { result,purchases ->
            dispatch {
                // A purchase update or acknowledgement can arrive before this older snapshot.
                if(beforeQuery==entitlementVersion && result.responseCode==OK) {
                    val found=purchases.firstOrNull { purchased(it.products,it.purchaseState) }
                    if(found!=null) accept(found) else if(acknowledging.isEmpty()) entitlement(false)
                } else if(beforeQuery==entitlementVersion && pendingRestore) status="error"
                pendingQueries--
                finishIfIdle()
            }
        }
    }
    fun buy() {
        if(!client.isReady) return refresh()
        val item=details ?: return refresh()
        val offer=annualOffer ?: return refresh()
        val product=BillingFlowParams.ProductDetailsParams.newBuilder()
            .setProductDetails(item).setOfferToken(offer.offerToken).build()
        val params=BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(product)).build()
        status=if(client.launchBillingFlow(activity,params).responseCode==OK) null else "error"
    }
    fun close() { closed=true; main.removeCallbacksAndMessages(null); client.endConnection() }
}
