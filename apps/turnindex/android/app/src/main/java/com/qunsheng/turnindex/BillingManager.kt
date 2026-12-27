package com.qunsheng.turnindex

import android.app.Activity
import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.*
import com.android.billingclient.api.*
import com.android.billingclient.api.BillingClient.BillingResponseCode.*

const val PRODUCT_ID = "com.qunsheng.turnindex.pro_unlock"

class BillingManager(context:Context,private val notice:(Int)->Unit) : BillingClientStateListener, PurchasesUpdatedListener {
    private val prefs = context.getSharedPreferences("play",Context.MODE_PRIVATE)
    private val main = Handler(Looper.getMainLooper())
    private var closed = false
    private var connecting = false
    private var restoring = false
    private var pendingToken:String?=null
    private var pendingNotice:Int?=null
    private var delayMs = 1000L
    private var generation = 0
    private val reconnect = Runnable { if(!closed) refresh() }
    var pro by mutableStateOf(prefs.getBoolean("pro",false))
        private set
    var loading by mutableStateOf(false)
        private set
    var busy by mutableStateOf(false)
        private set
    private var product by mutableStateOf<ProductDetails?>(null)
    val price get() = product?.oneTimePurchaseOfferDetails?.formattedPrice

    private val client = BillingClient.newBuilder(context.applicationContext)
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .setListener(this).build()

    private fun dispatch(block:()->Unit) {
        main.post { if(!closed) block() }
    }

    override fun onPurchasesUpdated(result:BillingResult,purchases:List<Purchase>?) = dispatch {
        busy=false
        when(result.responseCode) {
            OK -> process(purchases.orEmpty(),false)
            ITEM_ALREADY_OWNED -> refresh(true)
            USER_CANCELED -> Unit
            else -> notice(R.string.error_message)
        }
    }

    fun refresh(restore:Boolean=false) {
        if(closed) return
        if(restore) { restoring=true; busy=true }
        main.removeCallbacks(reconnect)
        loading=true
        if(!client.isReady) {
            if(!connecting) {
                connecting=true
                client.startConnection(this)
            }
            return
        }
        val request=++generation
        val query=QueryProductDetailsParams.Product.newBuilder()
            .setProductId(PRODUCT_ID).setProductType(BillingClient.ProductType.INAPP).build()
        client.queryProductDetailsAsync(QueryProductDetailsParams.newBuilder()
            .setProductList(listOf(query)).build()) { result,products ->
            dispatch {
                if(request!=generation) return@dispatch
                product=if(result.responseCode==OK) products.find { it.productId==PRODUCT_ID } else null
                loading=false
            }
        }
        client.queryPurchasesAsync(QueryPurchasesParams.newBuilder()
            .setProductType(BillingClient.ProductType.INAPP).build()) { result,purchases ->
            dispatch {
                if(request!=generation) return@dispatch
                if(result.responseCode==OK) process(purchases,true)
                else if(restoring) notice(R.string.error_message)
                if(restoring) busy=false
                restoring=false
            }
        }
    }

    private fun updatePro(value:Boolean) {
        pro=value
        prefs.edit().putBoolean("pro",value).apply()
    }

    internal fun process(purchases:List<Purchase>,inventory:Boolean,
                         acknowledge:(AcknowledgePurchaseParams,AcknowledgePurchaseResponseListener)->Unit=client::acknowledgePurchase) {
        val matches=purchases.filter { PRODUCT_ID in it.products }
        val owned=matches.find { it.purchaseState==Purchase.PurchaseState.PURCHASED }
        if(owned==null) {
            if(inventory) {
                pendingToken=null
                pendingNotice=null
                updatePro(false)
            }
            if(matches.any { it.purchaseState==Purchase.PurchaseState.PENDING }) notice(R.string.pending)
            else if(restoring) notice(R.string.nothing_restore)
            return
        }

        // Restore state is reset when the inventory query returns. Keep its
        // notice with the token until Play confirms the acknowledgement.
        val token=owned.purchaseToken
        val inFlight=pendingToken==token
        pendingNotice=when {
            restoring -> R.string.restored
            !inventory -> R.string.saved
            inFlight -> pendingNotice
            else -> null
        }
        if(owned.isAcknowledged) {
            finishPurchase(true)
        } else if(!inFlight) {
            if(pro) updatePro(false)
            pendingToken=token
            val params=AcknowledgePurchaseParams.newBuilder().setPurchaseToken(token).build()
            acknowledge(params,AcknowledgePurchaseResponseListener { result ->
                dispatch {
                    if(pendingToken==token) finishPurchase(result.responseCode==OK)
                }
            })
        }
    }

    private fun finishPurchase(acknowledged:Boolean) {
        pendingToken=null
        val success=pendingNotice
        pendingNotice=null
        if(!acknowledged) {
            notice(R.string.error_message)
            return
        }
        updatePro(true)
        success?.let(notice)
    }

    fun unlock(activity:Activity) {
        if(busy || pro || loading) return
        val details=product
        if(!client.isReady || details==null || price==null) { refresh(); return }
        val item=BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(details).build()
        busy=true
        val result=client.launchBillingFlow(activity,BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(listOf(item)).build())
        if(result.responseCode==ITEM_ALREADY_OWNED) refresh(true)
        else if(result.responseCode!=OK) { busy=false; notice(R.string.error_message) }
    }

    override fun onBillingSetupFinished(result:BillingResult) = dispatch {
        connecting=false
        if(result.responseCode==OK) {
            delayMs=1000L
            refresh()
        } else disconnected()
    }

    override fun onBillingServiceDisconnected() = dispatch { disconnected() }
    private fun disconnected() {
        generation++
        connecting=false
        busy=false
        product=null
        loading=false
        if(restoring) notice(R.string.error_message)
        restoring=false
        main.removeCallbacks(reconnect)
        main.postDelayed(reconnect,delayMs)
        delayMs=minOf(60000L,delayMs*2)
    }
    fun close() {
        closed=true
        main.removeCallbacksAndMessages(null)
        client.endConnection()
    }
}
