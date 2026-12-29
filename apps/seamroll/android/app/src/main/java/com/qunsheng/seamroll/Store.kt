package com.qunsheng.seamroll

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.*
import com.android.billingclient.api.*

class Store(context: Context) {
    private val handler = Handler(Looper.getMainLooper())
    private val sku = "com.qunsheng.seamroll.pro_unlock"
    private val prefs = context.getSharedPreferences("store",Context.MODE_PRIVATE)
    var pro by mutableStateOf(prefs.getBoolean("owned",false))
        private set
    var loading by mutableStateOf(false)
        private set
    var message by mutableStateOf<String?>(null)
    private var product by mutableStateOf<ProductDetails?>(null)
    val displayPrice get() = product?.oneTimePurchaseOfferDetails?.formattedPrice
    private val ok = BillingClient.BillingResponseCode.OK
    private var connecting = false
    private var closed = false
    private var generation = 0
    private var ownershipRevision = 0
    private val acknowledging = mutableSetOf<String>()
    private val client = BillingClient.newBuilder(context.applicationContext)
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
        prefs.edit().putBoolean("owned",value).apply()
    }
    private fun process(list: List<Purchase>,snapshot: Boolean,restore: Boolean) {
        val item = list.firstOrNull { sku in it.products && it.purchaseState==Purchase.PurchaseState.PURCHASED }
        if (item == null) {
            if (snapshot && acknowledging.isNotEmpty()) return
            if (snapshot) ownership(false)
            if (list.any { sku in it.products && it.purchaseState==Purchase.PurchaseState.PENDING }) message="pending"
            else if (restore) message="none"
            return
        }
        if (item.isAcknowledged) {
            ownership(true)
            if (restore) message="active"
            return
        }
        // The purchase listener and an onResume query can deliver the same token.
        val token = item.purchaseToken
        if (!acknowledging.add(token)) return
        val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build()
        client.acknowledgePurchase(params) { result -> main {
            acknowledging.remove(token)
            if (result.responseCode==ok) {
                ownership(true)
                if (restore) message="active"
            } else message="failure"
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
        val type = BillingClient.ProductType.INAPP
        val request = QueryProductDetailsParams.Product.newBuilder().setProductId(sku).setProductType(type).build()
        val details = QueryProductDetailsParams.newBuilder().setProductList(listOf(request)).build()
        client.queryProductDetailsAsync(details) { result,items -> main {
            if (requestGeneration!=generation) return@main
            product = if (result.responseCode==ok) items.firstOrNull { it.productId==sku } else null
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
        val details = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(item).build()
        val params = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(details)).build()
        if (client.launchBillingFlow(activity,params).responseCode!=ok) message="failure"
    }
    fun close() {
        closed = true
        handler.removeCallbacksAndMessages(null)
        client.endConnection()
    }
}
