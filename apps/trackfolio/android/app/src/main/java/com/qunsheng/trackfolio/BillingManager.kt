package com.qunsheng.trackfolio

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.*
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode.*

const val PRODUCT_ID = "com.qunsheng.trackfolio.pro_yearly"

// The same Play offer supplies both the recurring price and the checkout token.
internal fun ProductDetails.annualOffer(): ProductDetails.SubscriptionOfferDetails? {
    if (productId != PRODUCT_ID || productType != BillingClient.ProductType.SUBS) return null
    val offer = subscriptionOfferDetails?.firstOrNull() ?: return null
    val phase = offer.pricingPhases.pricingPhaseList.lastOrNull() ?: return null
    return offer.takeIf {
        it.offerToken.isNotBlank() && phase.formattedPrice.isNotBlank() &&
            phase.billingPeriod == "P1Y" && phase.recurrenceMode == ProductDetails.RecurrenceMode.INFINITE_RECURRING
    }
}

class BillingManager(context: Context, private val notice: (Int) -> Unit) :
    BillingClientStateListener, PurchasesUpdatedListener {
    private val main = Handler(Looper.getMainLooper())
    // Only Play inventory or a confirmed purchase can grant access for this session.
    var pro by mutableStateOf(false)
        private set
    private var product by mutableStateOf<ProductDetails?>(null)
    val displayPrice get() = product?.annualOffer()?.pricingPhases?.pricingPhaseList?.lastOrNull()?.formattedPrice
    var loading by mutableStateOf(false)
        private set
    var restoring by mutableStateOf(false)
        private set
    private var connecting = false
    private var closed = false
    private var generation = 0
    private var retryMs = 1000L
    private val retry = Runnable { if (!closed) refresh() }
    private val outstanding = mutableMapOf<String, Int>()
    private var attempt = 0
    private val confirmed = mutableSetOf<String>()
    private var announce = false
    private val client = BillingClient.newBuilder(context.applicationContext)
        // Billing v7 requires this flag even for subscription-only clients.
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .setListener(this).build()

    private fun post(block: () -> Unit) {
        main.post { if (!closed) block() }
    }

    private fun retryLater() {
        main.removeCallbacks(retry)
        main.postDelayed(retry, retryMs)
        retryMs = minOf(60000L, retryMs * 2)
    }

    override fun onPurchasesUpdated(result: BillingResult, purchases: MutableList<Purchase>?) {
        post {
            when (result.responseCode) {
                OK -> {
                    generation++ // Invalidate inventory snapshots taken before this purchase.
                    loading = false
                    process(purchases.orEmpty(), false)
                }
                ITEM_ALREADY_OWNED -> refresh(true)
                USER_CANCELED -> Unit
                else -> notice(R.string.unavailable)
            }
        }
    }

    internal var connect: () -> Unit = { client.startConnection(this) }

    fun refresh(restore: Boolean = false) {
        if (closed) return
        restoring = restoring || restore
        loading = true
        main.removeCallbacks(retry)
        if (!client.isReady) {
            if (!connecting) {
                connecting = true
                connect()
            }
            return
        }
        val request = ++generation
        val query = QueryProductDetailsParams.Product.newBuilder()
            .setProductId(PRODUCT_ID).setProductType(BillingClient.ProductType.SUBS).build()
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder()
            .setProductList(listOf(query)).build()) { result, products ->
            post {
                if (request != generation) return@post
                loading = false
                product = if (result.responseCode == OK) products.find { it.productId == PRODUCT_ID } else null
            }
        }
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder()
            .setProductType(BillingClient.ProductType.SUBS).build()) { result, purchases ->
            post {
                if (request != generation) return@post
                if (result.responseCode == OK) process(purchases, true)
                else {
                    if (restoring) notice(R.string.unavailable)
                    restoring = false
                    retryLater()
                }
            }
        }
    }

    private fun applyProEntitlement(value: Boolean) {
        pro = value
    }

    internal var acknowledge: (String, (Int) -> Unit) -> Unit = { token, done ->
        val params = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build()
        client.acknowledgePurchase(params) { result -> post { done(result.responseCode) } }
    }

    private fun settle() {
        if (confirmed.isNotEmpty()) {
            applyProEntitlement(true)
            if (announce) notice(R.string.owned)
            announce = false
            restoring = false
        } else if (outstanding.isEmpty()) {
            if (announce) notice(R.string.unavailable)
            announce = false
            restoring = false
        }
    }

    internal fun process(purchases: List<Purchase>, inventory: Boolean) {
        val matches = purchases.filter { PRODUCT_ID in it.products }
        val owned = matches.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }
        if (inventory) {
            val tokens = owned.map { it.purchaseToken }.toSet()
            confirmed.retainAll(tokens)
            outstanding.keys.retainAll(tokens)
        }
        if (owned.isEmpty()) {
            if (inventory) applyProEntitlement(false)
            if (matches.any { it.purchaseState == Purchase.PurchaseState.PENDING }) notice(R.string.pending)
            else if (restoring) notice(R.string.none_found)
            restoring = false
            announce = false
            return
        }
        announce = announce || restoring || !inventory
        for (purchase in owned) {
            val token = purchase.purchaseToken
            if (purchase.isAcknowledged) {
                outstanding.remove(token)
                confirmed.add(token)
            } else if (token !in confirmed && token !in outstanding) {
                val id = ++attempt
                outstanding[token] = id
                acknowledge(token) { code ->
                    post {
                        if (outstanding[token] != id) return@post
                        outstanding.remove(token)
                        if (code == OK) confirmed.add(token) else retryLater()
                        settle()
                    }
                }
            }
        }
        if (inventory && confirmed.isEmpty()) applyProEntitlement(false)
        if (outstanding.isEmpty()) retryMs = 1000L
        settle()
    }

    fun unlock(activity: Activity) {
        val item = product
        val offer = item?.annualOffer()
        if (!client.isReady || item == null || offer == null) {
            refresh()
            notice(R.string.unavailable)
            return
        }
        val params = BillingFlowParams.ProductDetailsParams.newBuilder()
            .setProductDetails(item).setOfferToken(offer.offerToken).build()
        val result = client.launchBillingFlow(activity, BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(listOf(params)).build())
        if (result.responseCode == ITEM_ALREADY_OWNED) refresh(true)
        else if (result.responseCode != OK) notice(R.string.unavailable)
    }

    override fun onBillingSetupFinished(result: BillingResult) {
        post {
            connecting = false
            if (result.responseCode == OK) refresh() else {
                unavailable()
                if (result.responseCode in setOf(SERVICE_DISCONNECTED, SERVICE_UNAVAILABLE, NETWORK_ERROR, ERROR)) {
                    retryLater()
                }
            }
        }
    }
    private fun unavailable() {
        generation++
        outstanding.clear()
        product = null
        loading = false
        if (restoring) notice(R.string.unavailable)
        restoring = false
    }
    override fun onBillingServiceDisconnected() {
        post {
            connecting = false
            unavailable()
            retryLater()
        }
    }
    fun close() {
        closed = true
        main.removeCallbacksAndMessages(null)
        client.endConnection()
    }
}
