package com.qunsheng.seamroll

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.*
import com.android.billingclient.api.*

class Store(context: Context) {
    private val handler = Handler(Looper.getMainLooper())
    companion object {
        internal const val sku = "com.qunsheng.seamroll.pro_yearly"
        internal const val type = BillingClient.ProductType.SUBS

        internal fun grantsPro(products: List<String>, state: Int, acknowledged: Boolean, ackResult: Int? = null) =
            sku in products && state == Purchase.PurchaseState.PURCHASED &&
                (acknowledged || ackResult == BillingClient.BillingResponseCode.OK)
    }

    // Only Play can establish that the current account has an active subscription.
    var pro by mutableStateOf(false)
        private set
    var loading by mutableStateOf(false)
        private set
    var message by mutableStateOf<String?>(null)
    private var product by mutableStateOf<ProductDetails?>(null)
    private val offerDetails get() = product?.subscriptionOfferDetails?.firstOrNull()
    val displayPrice: String? get() = offerDetails?.pricingPhases?.pricingPhaseList?.lastOrNull()
        ?.takeIf { it.billingPeriod == "P1Y" && it.recurrenceMode == ProductDetails.RecurrenceMode.INFINITE_RECURRING }
        ?.formattedPrice?.takeIf { it.isNotBlank() }
    private val ok = BillingClient.BillingResponseCode.OK
    private var connecting = false
    private var closed = false
    private var generation = 0
    private var ownershipRevision = 0
    private var acknowledging: String? = null
    private var restoring = false
    private val client = BillingClient.newBuilder(context.applicationContext)
        // Billing v7 requires this flag even when the catalog contains only subscriptions.
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .setListener { result,purchases -> main {
            if (result.responseCode==ok && purchases!=null) process(purchases,false,false)
            else if (result.responseCode!=BillingClient.BillingResponseCode.USER_CANCELED) message="failure"
        } }.build()

    private fun main(block: () -> Unit) {
        handler.post { if (!closed) block() }
    }
    private fun ownership(value: Boolean) {
        ownershipRevision++
        pro = value
        acknowledging = null
        if (value || message == "active") message = null
    }
    private fun process(list: List<Purchase>,snapshot: Boolean,restore: Boolean) {
        val item = list.firstOrNull { sku in it.products && it.purchaseState==Purchase.PurchaseState.PURCHASED }
        if (item == null) {
            if (snapshot) ownership(false)
            if (list.any { sku in it.products && it.purchaseState==Purchase.PurchaseState.PENDING }) message="pending"
            else if (restore) message="none"
            return
        }
        if (grantsPro(item.products,item.purchaseState,item.isAcknowledged)) {
            ownership(true)
            if (restore) message="active"
            return
        }
        // A listener and a resume query may deliver the same token before Play replies.
        val token = item.purchaseToken
        if (acknowledging == token) {
            restoring = restoring || restore
            return
        }
        ownership(false)
        acknowledging = token
        restoring = restore
        val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build()
        client.acknowledgePurchase(params) { result -> main {
            // A newer subscription snapshot may have removed or replaced this purchase.
            if (acknowledging != token) return@main
            val granted = grantsPro(item.products,item.purchaseState,item.isAcknowledged,result.responseCode)
            ownership(granted)
            if (!granted) message="failure"
            else if (restoring) message="active"
        } }
    }
    fun refresh(restore: Boolean = false) {
        if (closed || connecting) return
        generation++
        loading = true
        if (client.isReady) query(restore)
        else {
            connecting = true
            client.startConnection(object : BillingClientStateListener {
                override fun onBillingSetupFinished(result: BillingResult) = main {
                    connecting = false
                    if (result.responseCode==ok) query(restore)
                    else { loading=false; product=null; if (restore) message="failure" }
                }
                override fun onBillingServiceDisconnected() = main {
                    generation++
                    connecting=false
                    loading=false
                    product=null
                }
            })
        }
    }
    private fun query(restore: Boolean) {
        val requestGeneration = generation
        val revision = ownershipRevision
        var remaining = 2
        fun finished() {
            remaining--
            if (remaining==0) loading=false
        }
        val request = QueryProductDetailsParams.Product.newBuilder().setProductId(sku).setProductType(type).build()
        val details = QueryProductDetailsParams.newBuilder().setProductList(listOf(request)).build()
        client.queryProductDetailsAsync(details) { result,items -> main {
            if (requestGeneration!=generation) return@main
            product = if (result.responseCode==ok) items.firstOrNull { it.productId==sku && it.productType==type } else null
            finished()
        } }
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(type).build()) { result,items -> main {
            if (requestGeneration!=generation) return@main
            // A listener or acknowledgement may already have superseded this snapshot.
            if (revision==ownershipRevision) {
                if (result.responseCode==ok) process(items,true,restore)
                else if (restore) message="failure"
            }
            finished()
        } }
    }
    fun buy(activity: Activity) {
        val item = product ?: return refresh()
        val offer = offerDetails ?: return refresh()
        if (displayPrice == null) return refresh()
        message = null
        val details = BillingFlowParams.ProductDetailsParams.newBuilder()
            .setProductDetails(item).setOfferToken(offer.offerToken).build()
        val params = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(details)).build()
        if (client.launchBillingFlow(activity,params).responseCode!=ok) message="failure"
    }
    fun close() {
        closed = true
        handler.removeCallbacksAndMessages(null)
        client.endConnection()
    }
}
