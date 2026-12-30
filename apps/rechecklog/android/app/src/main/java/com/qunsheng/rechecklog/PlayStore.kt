package com.qunsheng.rechecklog

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.*
import com.android.billingclient.api.*

const val YEARLY = "com.qunsheng.rechecklog.pro_yearly"

data class Access(val products: List<String>, val state: Int, val acknowledged: Boolean) {
    val needsAck get() = YEARLY in products && state == Purchase.PurchaseState.PURCHASED && !acknowledged
    val isPro get() = YEARLY in products && state == Purchase.PurchaseState.PURCHASED && acknowledged
}

// An expired or revoked subscription is absent from the current SUBS result.
fun grantsPro(current: List<Access>) = current.any { it.isPro }

private data class Annual(val details: ProductDetails, val token: String, val price: String)

class PlayStore(context: Context) {
    private val handler = Handler(Looper.getMainLooper())
    private var closed = false
    private var connecting = false
    private var initialized = false
    private var generation = 0
    private var restoring = false
    private val acknowledging = mutableSetOf<String>()
    private var annual by mutableStateOf<Annual?>(null)
    val price get() = annual?.price
    var isPro by mutableStateOf(false)
        private set
    var message by mutableIntStateOf(0)
        private set

    private fun main(action: () -> Unit) {
        handler.post { if (!closed) action() }
    }

    private val client: BillingClient = BillingClient.newBuilder(context)
        .setListener { result, _ ->
            main {
                when (result.responseCode) {
                    BillingClient.BillingResponseCode.OK,
                    BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED -> refreshEntitlements()
                    BillingClient.BillingResponseCode.USER_CANCELED -> message = 0
                    else -> unavailable()
                }
            }
        }
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().enablePrepaidPlans().build())
        .enableAutoServiceReconnection()
        .build()

    private fun unavailable() {
        generation++
        annual = null
        restoring = false
        message = R.string.unavailable
    }

    fun refreshEntitlements(restore: Boolean = false) {
        if (closed) return
        restoring = restoring || restore
        if (connecting) return
        if (initialized || client.isReady) {
            query()
            return
        }
        connecting = true
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) {
                main {
                    connecting = false
                    initialized = result.responseCode == BillingClient.BillingResponseCode.OK
                    if (initialized) query() else unavailable()
                }
            }
            override fun onBillingServiceDisconnected() {
                // The next API call reconnects automatically after successful setup.
                main { connecting = false }
            }
        })
    }

    private fun query() {
        val ticket = ++generation
        message = 0
        val product = QueryProductDetailsParams.Product.newBuilder().setProductId(YEARLY)
            .setProductType(BillingClient.ProductType.SUBS).build()
        val request = QueryProductDetailsParams.newBuilder().setProductList(listOf(product)).build()
        client.queryProductDetailsAsync(request) { result, data ->
            main {
                if (ticket != generation) return@main
                annual = if (result.responseCode != BillingClient.BillingResponseCode.OK) null else {
                    data.productDetailsList.firstOrNull { it.productId == YEARLY }?.let { details ->
                        details.subscriptionOfferDetails.orEmpty().firstNotNullOfOrNull { offer ->
                            // Only a plain auto-renewing annual base plan can be represented by this CTA.
                            val phase = offer.pricingPhases.pricingPhaseList.singleOrNull()
                            if (offer.offerId == null && phase != null && phase.billingPeriod == "P1Y" &&
                                phase.recurrenceMode == ProductDetails.RecurrenceMode.INFINITE_RECURRING &&
                                phase.formattedPrice.isNotBlank()) {
                                Annual(details, offer.offerToken, phase.formattedPrice)
                            } else null
                        }
                    }
                }
            }
        }
        val params = QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.SUBS).build()
        client.queryPurchasesAsync(params) { result, purchases ->
            main {
                if (ticket != generation) return@main
                if (result.responseCode != BillingClient.BillingResponseCode.OK) {
                    unavailable()
                    return@main
                }
                val states = purchases.map { purchase ->
                    val ids = purchase.productsList.map { it.productId }
                    purchase to Access(ids, purchase.purchaseState, purchase.isAcknowledged)
                }
                // Only a successful, current Play query is authoritative, including an empty result.
                isPro = grantsPro(states.map { it.second })
                val pending = states.any { YEARLY in it.second.products && it.second.state == Purchase.PurchaseState.PENDING }
                val unconfirmed = states.filter { it.second.needsAck }
                message = when {
                    restoring && isPro -> R.string.active
                    pending || unconfirmed.isNotEmpty() -> R.string.pending
                    restoring -> R.string.no_purchase
                    else -> 0
                }
                if (unconfirmed.isEmpty()) restoring = false
                unconfirmed.forEach { acknowledge(it.first.purchaseToken) }
            }
        }
    }

    private fun acknowledge(token: String) {
        if (!acknowledging.add(token)) return
        val request = AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build()
        client.acknowledgePurchase(request) { result ->
            main {
                acknowledging.remove(token)
                if (result.responseCode == BillingClient.BillingResponseCode.OK) refreshEntitlements()
                else unavailable()
            }
        }
    }

    fun buy(activity: Activity) {
        val plan = annual ?: return refreshEntitlements()
        val product = BillingFlowParams.ProductDetailsParams.newBuilder()
            .setProductDetails(plan.details).setOfferToken(plan.token).build()
        val params = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(product)).build()
        when (client.launchBillingFlow(activity, params).responseCode) {
            BillingClient.BillingResponseCode.OK -> Unit
            BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED -> refreshEntitlements()
            BillingClient.BillingResponseCode.USER_CANCELED -> message = 0
            else -> unavailable()
        }
    }

    fun close() {
        closed = true
        handler.removeCallbacksAndMessages(null)
        client.endConnection()
    }
}
