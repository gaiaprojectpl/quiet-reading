package app.quietreading.feature.plus

import android.app.Activity
import android.content.Context
import android.content.pm.ApplicationInfo
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import app.quietreading.QuietReadingApplication
import app.quietreading.data.Keys
import app.quietreading.designsystem.ThemeId
import com.android.billingclient.api.AcknowledgePurchaseParams
import com.android.billingclient.api.BillingClient
import com.android.billingclient.api.BillingClientStateListener
import com.android.billingclient.api.BillingFlowParams
import com.android.billingclient.api.BillingResult
import com.android.billingclient.api.PendingPurchasesParams
import com.android.billingclient.api.ProductDetails
import com.android.billingclient.api.Purchase
import com.android.billingclient.api.QueryProductDetailsParams
import com.android.billingclient.api.QueryPurchasesParams
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeoutOrNull
import kotlin.coroutines.resume

/** Flow 5 › Live preview: a Plus theme the reader is trying on across the app. Not saved. */
object PlusPreview {
    var theme by mutableStateOf<ThemeId?>(null)
}

/**
 * Quiet Reading Plus (🎇 Mockups › 5.2, 7 Dec 2026): one price, $9.99 once through Google Play
 * (product "plus", no subscription), and 7 free days first: no card, nothing renews.
 * After the free week the free app keeps working; Plus features pause until bought.
 *
 * [Keys.plusPurchased] = bought or restored. [Keys.plusUnlocked] = Plus is on right now (bought, or
 * inside the free week); widgets, themes, Astrid and Patterns read that one. [sync] keeps it true to the clock.
 * The price always comes from Play.
 */
class PlusAccess private constructor(private val context: Context) {
    /** The free week. One per phone. */
    sealed interface Trial {
        data object NotStarted : Trial
        data class Active(val daysLeft: Int, val endsAt: Long) : Trial
        data object Ended : Trial
    }

    sealed interface StoreState {
        data object Loading : StoreState
        data class Ready(val price: String) : StoreState
        data object Unavailable : StoreState
    }
    enum class PurchaseResult { Unlocked, Cancelled, Pending, Failed }
    enum class RestoreResult { Restored, Nothing, Failed }

    var store by mutableStateOf<StoreState>(StoreState.Loading)
        private set
    var isBusy by mutableStateOf(false)
        private set
    var isPurchased by mutableStateOf(false)
        private set
    var trial by mutableStateOf<Trial>(Trial.NotStarted)
        private set
    /** Plus features are on: bought, or inside the free week. */
    val isUnlocked get() = isPurchased || trial is Trial.Active

    private val prefs = (context.applicationContext as QuietReadingApplication).env.prefs
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var product: ProductDetails? = null
    private var pendingPurchase: CompletableDeferred<PurchaseResult>? = null

    private val client: BillingClient = BillingClient.newBuilder(context.applicationContext)
        .setListener { result, purchases -> onPurchasesUpdated(result, purchases) }
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .enableAutoServiceReconnection()
        .build()

    init { scope.launch { sync() } }

    private suspend fun setUnlocked(on: Boolean) {
        prefs.set(Keys.plusPurchased, on)
        if (on) TrialReminders.cancel(context)
        sync()
    }

    /**
     * Reads the purchase and the free week, and keeps [Keys.plusUnlocked] in step (widgets and themes follow it).
     * Call when the app comes to the front so the free week ends on time.
     */
    suspend fun sync() {
        // Before Plus v2 there was only "plusUnlocked" (= bought). Carry earlier purchases over.
        if (prefs.data.first()[Keys.plusPurchased] == null) {
            val legacy = prefs.get(Keys.plusUnlocked, false) && prefs.get(Keys.plusTrialStart, 0L) == 0L
            prefs.set(Keys.plusPurchased, legacy)
        }
        isPurchased = prefs.get(Keys.plusPurchased, false)
        trial = trialOf(prefs.get(Keys.plusTrialStart, 0L).takeIf { it > 0 }, System.currentTimeMillis())
        if (prefs.get(Keys.plusUnlocked, false) != isUnlocked) prefs.set(Keys.plusUnlocked, isUnlocked)
    }

    /** Starts the 7 free days (no store, no card, works offline) and sets the two reminders. */
    suspend fun startTrial() {
        if (prefs.get(Keys.plusTrialStart, 0L) > 0) return
        val now = System.currentTimeMillis()
        prefs.set(Keys.plusTrialStart, now)
        prefs.set(Keys.plusTrialEndedSeen, false)
        sync()
        TrialReminders.schedule(context, now)
    }

    /** Returns true once: the first time the app opens after the free week ended (and Plus wasn't bought). */
    suspend fun checkTrialEnded(): Boolean {
        sync()
        if (isPurchased || trial != Trial.Ended || prefs.get(Keys.plusTrialEndedSeen, false)) return false
        prefs.set(Keys.plusTrialEndedSeen, true)
        return true
    }

    private suspend fun connect(): Boolean {
        if (client.isReady) return true
        return withTimeoutOrNull(8_000) {
            suspendCancellableCoroutine { c ->
                client.startConnection(object : BillingClientStateListener {
                    override fun onBillingSetupFinished(result: BillingResult) {
                        if (c.isActive) c.resume(result.responseCode == BillingClient.BillingResponseCode.OK)
                    }
                    override fun onBillingServiceDisconnected() { if (c.isActive) c.resume(false) }
                })
            }
        } ?: false
    }

    /** Loads the price. Gives Play 8 seconds, then offers a way out ("The store isn’t answering"). */
    suspend fun loadProduct() {
        if (store is StoreState.Ready && (product != null || stub != null)) return
        store = StoreState.Loading
        stub?.let {
            delay(400)
            store = if (it == "none") StoreState.Unavailable else StoreState.Ready("$9.99")
            return
        }
        val details = withTimeoutOrNull(8_000) {
            if (!connect()) return@withTimeoutOrNull null
            val params = QueryProductDetailsParams.newBuilder().setProductList(listOf(
                QueryProductDetailsParams.Product.newBuilder().setProductId(PRODUCT_ID).setProductType(BillingClient.ProductType.INAPP).build(),
            )).build()
            suspendCancellableCoroutine<ProductDetails?> { c ->
                client.queryProductDetailsAsync(params) { _, result -> if (c.isActive) c.resume(result.productDetailsList.firstOrNull()) }
            }
        }
        product = details
        val price = details?.oneTimePurchaseOfferDetails?.formattedPrice
        store = if (price != null) StoreState.Ready(price) else StoreState.Unavailable
    }

    suspend fun purchase(activity: Activity): PurchaseResult {
        isBusy = true
        try {
            stub?.let {
                delay(1_000)
                return when (it) {
                    "fail" -> PurchaseResult.Failed
                    "pending" -> PurchaseResult.Pending
                    else -> { setUnlocked(true); PurchaseResult.Unlocked }
                }
            }
            val details = product ?: return PurchaseResult.Failed
            val offer = details.oneTimePurchaseOfferDetails ?: return PurchaseResult.Failed
            val params = BillingFlowParams.newBuilder().setProductDetailsParamsList(listOf(
                BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(details).apply {
                    offer.offerToken?.let { setOfferToken(it) }
                }.build(),
            )).build()
            val waiting = CompletableDeferred<PurchaseResult>().also { pendingPurchase = it }
            val launch = client.launchBillingFlow(activity, params)
            if (launch.responseCode != BillingClient.BillingResponseCode.OK) {
                pendingPurchase = null
                return if (launch.responseCode == BillingClient.BillingResponseCode.USER_CANCELED) PurchaseResult.Cancelled else PurchaseResult.Failed
            }
            return waiting.await()
        } finally {
            isBusy = false
        }
    }

    suspend fun restore(): RestoreResult {
        isBusy = true
        try {
            stub?.let {
                delay(1_000)
                return if (it == "restore") { setUnlocked(true); RestoreResult.Restored } else RestoreResult.Nothing
            }
            if (!connect()) return RestoreResult.Failed
            val owned = queryOwned() ?: return RestoreResult.Failed
            return if (owned) RestoreResult.Restored else RestoreResult.Nothing
        } finally {
            isBusy = false
        }
    }

    /** True/false when Play answered, null when it didn't. Also acknowledges and saves the unlock. */
    private suspend fun queryOwned(): Boolean? {
        val purchases = suspendCancellableCoroutine<List<Purchase>?> { c ->
            client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.INAPP).build()) { result, list ->
                if (c.isActive) c.resume(if (result.responseCode == BillingClient.BillingResponseCode.OK) list else null)
            }
        } ?: return null
        val plus = purchases.filter { PRODUCT_ID in it.products && it.purchaseState == Purchase.PurchaseState.PURCHASED }
        plus.forEach { acknowledge(it) }
        if (plus.isNotEmpty()) setUnlocked(true)
        return plus.isNotEmpty()
    }

    /** At launch: purchases approved later, bought on another device, or refunded. Quiet when Play isn't there. */
    fun refreshEntitlement() {
        if (stub != null) return
        scope.launch { if (connect()) queryOwned() }
    }

    private fun acknowledge(p: Purchase) {
        if (p.isAcknowledged) return
        client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(p.purchaseToken).build()) {}
    }

    private fun onPurchasesUpdated(result: BillingResult, purchases: List<Purchase>?) {
        val waiting = pendingPurchase
        pendingPurchase = null
        val plus = purchases.orEmpty().filter { PRODUCT_ID in it.products }
        val outcome = when {
            result.responseCode == BillingClient.BillingResponseCode.USER_CANCELED -> PurchaseResult.Cancelled
            result.responseCode == BillingClient.BillingResponseCode.ITEM_ALREADY_OWNED -> PurchaseResult.Unlocked
            result.responseCode != BillingClient.BillingResponseCode.OK -> PurchaseResult.Failed
            plus.any { it.purchaseState == Purchase.PurchaseState.PURCHASED } -> PurchaseResult.Unlocked
            plus.any { it.purchaseState == Purchase.PurchaseState.PENDING } -> PurchaseResult.Pending
            else -> PurchaseResult.Failed
        }
        scope.launch {
            plus.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED }.forEach { acknowledge(it) }
            if (outcome == PurchaseResult.Unlocked) setUnlocked(true)
            waiting?.complete(outcome)
        }
    }

    companion object {
        const val PRODUCT_ID = "plus"
        const val TRIAL_DAYS = 7
        private const val DAY_MS = 86_400_000L

        /** The free week at [now]: days left are rounded up, so the last day says "1 day". */
        fun trialOf(start: Long?, now: Long): Trial {
            start ?: return Trial.NotStarted
            val ends = start + TRIAL_DAYS * DAY_MS
            if (now >= ends) return Trial.Ended
            val days = ((ends - now + DAY_MS - 1) / DAY_MS).toInt()
            return Trial.Active(maxOf(1, days), ends)
        }

        @Volatile private var instance: PlusAccess? = null
        fun get(context: Context): PlusAccess = instance ?: synchronized(this) {
            instance ?: PlusAccess(context.applicationContext).also { instance = it }
        }

        /** Test builds only: `--es qsStore ready|none|fail|pending|restore` fakes Google Play. */
        var stub: String? = null
            private set

        /**
         * Test builds only (debuggable): `--ez qsPlus true|false` sets "bought" and keeps it,
         * `--es qsTrial none|new|day6|ended` sets the free week (day6 = 2 days left),
         * `--es qsStore …` fakes the store. Ignored in release builds.
         */
        suspend fun applyDebugExtras(context: Context, extras: android.os.Bundle?) {
            if (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE == 0 || extras == null) return
            val prefs = (context.applicationContext as QuietReadingApplication).env.prefs
            extras.getString("qsStore")?.let { stub = it }
            if (extras.containsKey("qsPlus")) prefs.set(Keys.plusPurchased, extras.getBoolean("qsPlus"))
            val now = System.currentTimeMillis()
            when (extras.getString("qsTrial")) {
                "none" -> prefs.set(Keys.plusTrialStart, null)
                "new" -> prefs.set(Keys.plusTrialStart, now)
                "day6" -> prefs.set(Keys.plusTrialStart, now - (5.2 * DAY_MS).toLong())
                "ended" -> prefs.set(Keys.plusTrialStart, now - 8 * DAY_MS)
                else -> null
            }?.also { prefs.set(Keys.plusTrialEndedSeen, false) }
            get(context).sync()
        }
    }
}
