package com.qunsheng.billstead.billing

import android.app.Activity
import android.content.Context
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
    private var connecting = false
    private var restoring = false

    private val client = BillingClient.newBuilder(context.applicationContext)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .setListener { result, purchases ->
            when (result.responseCode) {
                OK -> process(purchases.orEmpty(), false)
                ITEM_ALREADY_OWNED -> refresh(true)
                USER_CANCELED -> Unit
                else -> notice(R.string.store_error)
            }
        }.build()

    fun refresh(restore: Boolean = false) {
        restoring = restoring || restore
        if (!client.isReady) {
            if (!connecting) {
                connecting = true
                client.startConnection(this)
            }
            return
        }
        val query = QueryProductDetailsParams.Product.newBuilder()
            .setProductId(AppConfig.PRODUCT).setProductType(BillingClient.ProductType.INAPP).build()
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder()
            .setProductList(listOf(query)).build()) { result, products ->
            product = if (result.responseCode == OK) products.find { it.productId == AppConfig.PRODUCT } else null
        }
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder()
            .setProductType(BillingClient.ProductType.INAPP).build()) { result, purchases ->
            if (result.responseCode == OK) process(purchases, true)
            else if (restoring) notice(R.string.store_error)
            restoring = false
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
                client.acknowledgePurchase(params) { if (it.responseCode != OK) notice(R.string.store_error) }
            }
            if (restoring || !inventory) notice(R.string.unlocked)
        } else if (matches.any { it.purchaseState == Purchase.PurchaseState.PENDING }) {
            notice(R.string.payment_pending)
        } else if (restoring) notice(R.string.no_purchase)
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

    override fun onBillingSetupFinished(result: BillingResult) {
        connecting = false
        if (result.responseCode == OK) refresh()
        else if (restoring) {
            restoring = false
            notice(R.string.store_error)
        }
    }
    override fun onBillingServiceDisconnected() {
        connecting = false
        product = null
    }
    fun close() = client.endConnection()
}
