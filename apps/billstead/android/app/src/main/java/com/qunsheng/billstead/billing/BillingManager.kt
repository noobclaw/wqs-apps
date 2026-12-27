package com.qunsheng.billstead.billing

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.*
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode.*
import com.qunsheng.billstead.AppConfig
import com.qunsheng.billstead.R

class BillingManager(context: Context, private val notice: (Int) -> Unit) : BillingClientStateListener {
    private val prefs = context.getSharedPreferences("play", Context.MODE_PRIVATE)
    var pro by mutableStateOf(prefs.getBoolean("pro", false))
        private set
    private var product by mutableStateOf<ProductDetails?>(null)
    val price get() = product?.oneTimePurchaseOfferDetails?.formattedPrice
    var loading by mutableStateOf(true)
        private set
    private val main = Handler(Looper.getMainLooper())
    private var closed = false
    private var generation = 0
    private val reconnect = Runnable { if (!closed) refresh() }
    private var connecting = false
    private var restoring = false

    private val client: BillingClient = BillingClient.newBuilder(context.applicationContext)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .setListener(::onPurchasesUpdated).build()

    private fun onMain(action: () -> Unit) {
        main.post { if (!closed) action() }
    }

    internal fun onPurchasesUpdated(result: BillingResult, purchases: List<Purchase>?) = onMain {
        when (result.responseCode) {
            OK -> process(purchases.orEmpty(), false)
            ITEM_ALREADY_OWNED -> refresh(true)
            USER_CANCELED -> Unit
            else -> notice(R.string.store_error)
        }
    }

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
        generation++
        val query = QueryProductDetailsParams.Product.newBuilder()
            .setProductId(AppConfig.PRODUCT).setProductType(BillingClient.ProductType.INAPP).build()
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder()
            .setProductList(listOf(query)).build(), productListener())
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder()
            .setProductType(BillingClient.ProductType.INAPP).build(), inventoryListener(restoring))
    }

    internal fun productListener(): ProductDetailsResponseListener {
        val request = generation
        return ProductDetailsResponseListener { result, products ->
            onMain {
                if (request != generation) return@onMain
                product = if (result.responseCode == OK) products.find { it.productId == AppConfig.PRODUCT } else null
                loading = false
            }
        }
    }

    internal fun inventoryListener(restore: Boolean): PurchasesResponseListener {
        val request = generation
        return PurchasesResponseListener { result, purchases ->
            onMain {
                if (request != generation) return@onMain
                if (result.responseCode == OK) process(purchases, true, restore)
                else if (restore) notice(R.string.store_error)
                restoring = false
            }
        }
    }

    internal fun onAcknowledged(result: BillingResult) = onMain {
        if (result.responseCode != OK) notice(R.string.store_error)
    }

    internal fun process(purchases: List<Purchase>, inventory: Boolean, restore: Boolean = false) {
        val matches = purchases.filter { AppConfig.PRODUCT in it.products }
        val owned = matches.find { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        if (owned != null || inventory) {
            pro = owned != null
            prefs.edit().putBoolean("pro", pro).apply()
        }
        if (owned != null) {
            if (!owned.isAcknowledged) {
                val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(owned.purchaseToken).build()
                client.acknowledgePurchase(params, ::onAcknowledged)
            }
            if (restore) notice(R.string.restored) else if (!inventory) notice(R.string.unlocked)
        } else if (matches.any { it.purchaseState == Purchase.PurchaseState.PENDING }) {
            notice(R.string.payment_pending)
        } else if (restore) notice(R.string.no_purchase)
    }

    // The only caller is the explicit unlock button in PaywallScreen.
    fun unlock(activity: Activity) {
        val details = product
        if (!client.isReady || details == null || price == null) {
            refresh()
            notice(R.string.store_error)
            return
        }
        val item = BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(details).build()
        val result = client.launchBillingFlow(activity, BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(listOf(item)).build())
        if (result.responseCode == ITEM_ALREADY_OWNED) refresh(true)
        else if (result.responseCode != OK) notice(R.string.store_error)
    }

    override fun onBillingSetupFinished(result: BillingResult) = onMain {
        connecting = false
        if (result.responseCode == OK) refresh()
        else {
            product = null
            loading = false
            if (restoring) notice(R.string.store_error)
            restoring = false
        }
    }

    override fun onBillingServiceDisconnected() = onMain {
        generation++
        connecting = false
        product = null
        loading = true
        main.removeCallbacks(reconnect)
        main.postDelayed(reconnect, 1000)
    }

    fun close() {
        closed = true
        main.removeCallbacksAndMessages(null)
        client.endConnection()
    }
}
