package com.qunsheng.lotmatte

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.*
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode.*

const val PRODUCT_ID = "com.qunsheng.lotmatte.pro_unlock"

class BillingManager(context: Context, private val notice: (Int) -> Unit) : BillingClientStateListener {
    private val main = Handler(Looper.getMainLooper())
    private val prefs = context.getSharedPreferences("play", Context.MODE_PRIVATE)
    var pro by mutableStateOf(prefs.getBoolean("pro", false))
        private set
    private var product by mutableStateOf<ProductDetails?>(null)
    val price get() = product?.oneTimePurchaseOfferDetails?.formattedPrice
    var loading by mutableStateOf(false)
        private set
    private var purchasing by mutableStateOf(false)
    private var restoring by mutableStateOf(false)
    val busy get() = purchasing || restoring
    private var connecting = false
    private var closed = false
    private var generation = 0
    private var retryDelay = 1000L
    private val reconnect = Runnable { refresh() }

    private fun onMain(action: () -> Unit) {
        main.post { if (!closed) action() }
    }

    private val client = BillingClient.newBuilder(context.applicationContext)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .setListener { result, purchases ->
            onMain {
                val active = purchasing
                purchasing = false
                when (result.responseCode) {
                    OK -> {
                        process(purchases.orEmpty(),inventory=false,interactive=active)
                        // Supersede any inventory snapshot taken before completion.
                        refresh()
                    }
                    ITEM_ALREADY_OWNED -> refresh(true)
                    USER_CANCELED -> Unit
                    else -> notice(R.string.error_message)
                }
            }
        }.build()

    fun refresh(restore: Boolean = false) {
        if (closed) return
        main.removeCallbacks(reconnect)
        restoring = restoring || restore
        loading = true
        if (!client.isReady) {
            if (!connecting) {
                connecting = true
                client.startConnection(this)
            }
            return
        }
        val request = ++generation
        val query = QueryProductDetailsParams.Product.newBuilder()
            .setProductId(PRODUCT_ID).setProductType(BillingClient.ProductType.INAPP).build()
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder()
            .setProductList(listOf(query)).build()) { result, products ->
            onMain {
                if (request != generation) return@onMain
                loading = false
                product = if (result.responseCode == OK) products.find { it.productId == PRODUCT_ID } else null
            }
        }
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder()
            .setProductType(BillingClient.ProductType.INAPP).build()) { result, purchases ->
            onMain {
                if (request != generation) return@onMain
                if (result.responseCode == OK) process(purchases,inventory=true,interactive=restoring)
                else if (restoring) notice(R.string.error_message)
                restoring = false
            }
        }
    }

    internal fun process(purchases: List<Purchase>, inventory: Boolean, interactive: Boolean = false) {
        val matches = purchases.filter { PRODUCT_ID in it.products }
        val owned = matches.find { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        if (owned != null || inventory) {
            pro = owned != null
            prefs.edit().putBoolean("pro", pro).apply()
        }
        if (owned != null) {
            if (!owned.isAcknowledged) {
                val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(owned.purchaseToken).build()
                client.acknowledgePurchase(params) { result ->
                    onMain { if (result.responseCode != OK) notice(R.string.error_message) }
                }
            }
            if (interactive && inventory) notice(R.string.restored)
        } else if (interactive && matches.any { it.purchaseState == Purchase.PurchaseState.PENDING }) {
            notice(R.string.pending)
        } else if (interactive && inventory) notice(R.string.nothing_to_restore)
    }

    fun unlock(activity: Activity) {
        if (busy) return
        val details = product
        if (!client.isReady || details == null || price == null) {
            refresh()
            return
        }
        purchasing = true
        val item = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(details).build()
        val result = client.launchBillingFlow(activity, BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(listOf(item)).build())
        if (result.responseCode != OK) {
            purchasing = false
            if (result.responseCode == ITEM_ALREADY_OWNED) refresh(true)
            else if (result.responseCode != USER_CANCELED) notice(R.string.error_message)
        }
    }

    override fun onBillingSetupFinished(result: BillingResult) {
        onMain {
            connecting = false
            if (result.responseCode == OK) {
                retryDelay = 1000L
                refresh()
            } else {
                loading = false
                if (restoring) notice(R.string.error_message)
                restoring = false
                if (result.responseCode == SERVICE_DISCONNECTED || result.responseCode == SERVICE_UNAVAILABLE) scheduleReconnect()
            }
        }
    }

    private fun scheduleReconnect() {
        main.removeCallbacks(reconnect)
        main.postDelayed(reconnect,retryDelay)
        retryDelay = minOf(retryDelay*2,60000L)
    }

    override fun onBillingServiceDisconnected() {
        onMain {
            generation++
            connecting = false
            loading = false
            purchasing = false
            product = null
            scheduleReconnect()
        }
    }

    fun close() {
        closed = true
        main.removeCallbacksAndMessages(null)
        client.endConnection()
    }
}
