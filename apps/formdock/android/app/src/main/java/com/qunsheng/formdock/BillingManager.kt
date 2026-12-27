package com.qunsheng.formdock

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.*
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode.*
import com.qunsheng.formdock.AppConfig
import com.qunsheng.formdock.R

class BillingManager(context: Context, private val notice: (Int) -> Unit) : BillingClientStateListener {
    private val prefs = context.getSharedPreferences("play", Context.MODE_PRIVATE)
    var pro by mutableStateOf(prefs.getBoolean("pro", false))
        private set
    private var product by mutableStateOf<ProductDetails?>(null)
    val price get() = product?.oneTimePurchaseOfferDetails?.formattedPrice
    private var connecting = false
    private var restoring = false
    var purchasing by mutableStateOf(false)
        private set
    private val main = Handler(Looper.getMainLooper())
    private var closed = false
    private var request = 0
    private val reconnect = Runnable { refresh() }
    private var retryDelay = 1000L

    private fun onMain(action: () -> Unit) {
        main.post { if (!closed) action() }
    }

    internal val updates = PurchasesUpdatedListener { result, purchases ->
        onMain {
            purchasing = false
            when (result.responseCode) {
                OK -> {
                    // An older inventory query must not revoke a newly completed purchase.
                    request++
                    process(purchases.orEmpty(), false)
                    if (restoring || (product == null && !pro)) refresh()
                }
                ITEM_ALREADY_OWNED -> refresh(true)
                USER_CANCELED -> Unit
                else -> notice(R.string.store_error)
            }
        }
    }

    private val client: BillingClient = BillingClient.newBuilder(context.applicationContext)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .setListener(updates).build()

    fun refresh(restore: Boolean = false) {
        if (closed) return
        main.removeCallbacks(reconnect)
        restoring = restoring || restore
        if (!client.isReady) {
            if (!connecting) {
                connecting = true
                client.startConnection(this)
            }
            return
        }
        val current = ++request
        val query = QueryProductDetailsParams.Product.newBuilder()
            .setProductId(AppConfig.PRODUCT).setProductType(BillingClient.ProductType.INAPP).build()
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder()
            .setProductList(listOf(query)).build()) { result, products ->
            onMain {
                if (current != request) return@onMain
                product = if (result.responseCode == OK) products.find { it.productId == AppConfig.PRODUCT } else null
            }
        }
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder()
            .setProductType(BillingClient.ProductType.INAPP).build(), inventoryListener())
    }

    internal fun inventoryListener(): PurchasesResponseListener {
        val current = request
        return PurchasesResponseListener { result, purchases ->
            onMain {
                if (current != request) return@onMain
                if (result.responseCode == OK) process(purchases, true)
                else if (restoring) notice(R.string.store_error)
                restoring = false
            }
        }
    }

    internal fun process(purchases: List<Purchase>, inventory: Boolean) {
        val matches = purchases.filter { AppConfig.PRODUCT in it.products }
        val owned = matches.find { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        if (owned != null || inventory) {
            pro = owned != null
            prefs.edit().putBoolean("pro", pro).apply()
        }
        if (owned != null) {
            if (!owned.isAcknowledged) {
                val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(owned.purchaseToken).build()
                client.acknowledgePurchase(params) { result ->
                    onMain { if (result.responseCode != OK) notice(R.string.store_error) }
                }
            }
            if (restoring || !inventory) notice(R.string.unlocked)
        } else if (matches.any { it.purchaseState == Purchase.PurchaseState.PENDING }) {
            notice(R.string.payment_pending)
        } else if (restoring) notice(R.string.no_purchase)
    }

    // The only caller is the explicit unlock button in PaywallScreen.
    fun unlock(activity: Activity) = startPurchase {
        val details = product
        if (!client.isReady || details == null || price == null) {
            refresh()
            return@startPurchase null
        }
        val item = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(details).build()
        client.launchBillingFlow(activity, BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(listOf(item)).build())
    }

    internal fun startPurchase(launch: () -> BillingResult?) {
        if (closed || purchasing || pro) return
        purchasing = true
        val code = try {
            launch()?.responseCode
        } catch (_: IllegalStateException) {
            null
        }
        if (code == OK) return
        purchasing = false
        if (code == ITEM_ALREADY_OWNED) refresh(true)
        else if (code != USER_CANCELED) notice(R.string.store_error)
    }

    private fun scheduleReconnect() {
        main.removeCallbacks(reconnect)
        main.postDelayed(reconnect, retryDelay)
        retryDelay = minOf(60000L, retryDelay * 2)
    }

    override fun onBillingSetupFinished(result: BillingResult) = onMain {
        connecting = false
        if (result.responseCode == OK) {
            retryDelay = 1000L
            refresh()
        } else {
            if (restoring) {
                restoring = false
                notice(R.string.store_error)
            }
            if (result.responseCode == SERVICE_DISCONNECTED || result.responseCode == SERVICE_UNAVAILABLE) {
                scheduleReconnect()
            }
        }
    }
    override fun onBillingServiceDisconnected() = onMain {
        request++
        connecting = false
        product = null
        scheduleReconnect()
    }
    fun close() {
        closed = true
        main.removeCallbacksAndMessages(null)
        client.endConnection()
    }
}
