package app.shreddish.billing

import android.app.Activity
import android.content.Context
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
import com.android.billingclient.api.acknowledgePurchase
import com.android.billingclient.api.queryProductDetails
import com.android.billingclient.api.queryPurchasesAsync
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import java.util.UUID

/** Formule proposée : produit Google Play, offre choisie (essai gratuit si le compte y a droit). */
data class Plan(val id: String, val name: String, val price: String, val isYearly: Boolean, val hasTrial: Boolean, val details: ProductDetails, val offerToken: String)

/** Abonnement en cours (réglages → Abonnement). Google ne donne pas la date de fin à l'app sans serveur. */
data class ActiveSubscription(val productId: String, val willRenew: Boolean) {
    val isYearly get() = productId == YEARLY
}

const val YEARLY = "app.shreddish.yearly"
const val MONTHLY = "app.shreddish.monthly"

/**
 * Abonnement (spec 017, FR-1715 ; portage de `SubscriptionStore` iOS sur Google Play Billing) : mensuel, annuel, essai
 * de 7 jours offert par Google une fois par compte. `enforced` faux (debug) : accès complet sans abonnement. Vérification
 * serveur des achats : plus tard, avec le backend (pas branché avant la mise en production).
 */
class SubscriptionStore(private val context: Context, private val scope: CoroutineScope, val enforced: Boolean) {
    private val _plans = MutableStateFlow<List<Plan>?>(null)
    /** null : pas encore chargées ; vide : Google Play indisponible ou produits absents. */
    val plans: StateFlow<List<Plan>?> = _plans
    private val _active = MutableStateFlow<ActiveSubscription?>(null)
    val active: StateFlow<ActiveSubscription?> = _active
    private val _error = MutableStateFlow<String?>(null)
    val purchaseError: StateFlow<String?> = _error

    private val client = BillingClient.newBuilder(context)
        .setListener { result, purchases -> scope.launch { onPurchases(result, purchases) } }
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        .build()

    /** Génération autorisée : abonné (essai compris) ou paiement non exigé. */
    val hasAccess get() = !enforced || _active.value != null

    /** Essai encore possible : Google ne renvoie l'offre d'essai qu'aux comptes qui y ont droit. */
    val isEligibleForTrial get() = _plans.value?.takeIf { it.isNotEmpty() }?.any { it.hasTrial } ?: true

    /** Identifiant pseudonyme de l'installation joint aux achats : relie l'achat à l'installation côté serveur. */
    private val accountToken: String
        get() {
            val prefs = context.getSharedPreferences("subscription", Context.MODE_PRIVATE)
            return prefs.getString("accountToken", null) ?: UUID.randomUUID().toString().also { prefs.edit().putString("accountToken", it).apply() }
        }

    private suspend fun connected(): Boolean {
        if (client.isReady) return true
        val done = CompletableDeferred<Boolean>()
        client.startConnection(object : BillingClientStateListener {
            override fun onBillingSetupFinished(result: BillingResult) { done.complete(result.responseCode == BillingClient.BillingResponseCode.OK) }
            override fun onBillingServiceDisconnected() { done.complete(false) }
        })
        return withTimeoutOrNull(10_000) { done.await() } ?: false
    }

    suspend fun load() {
        if (!connected()) { _plans.value = emptyList(); return }
        if (_plans.value.isNullOrEmpty()) {
            val params = QueryProductDetailsParams.newBuilder().setProductList(listOf(YEARLY, MONTHLY).map {
                QueryProductDetailsParams.Product.newBuilder().setProductId(it).setProductType(BillingClient.ProductType.SUBS).build()
            }).build()
            val details = client.queryProductDetails(params).productDetailsList ?: emptyList()
            _plans.value = listOf(YEARLY, MONTHLY).mapNotNull { id -> details.firstOrNull { it.productId == id }?.let(::plan) }
        }
        refresh()
    }

    private fun plan(details: ProductDetails): Plan? {
        val offers = details.subscriptionOfferDetails ?: return null
        // Offre d'essai (première phase gratuite) si proposée, sinon l'offre de base.
        val trial = offers.firstOrNull { offer -> offer.pricingPhases.pricingPhaseList.firstOrNull()?.priceAmountMicros == 0L }
        val offer = trial ?: offers.firstOrNull() ?: return null
        val paid = offer.pricingPhases.pricingPhaseList.lastOrNull() ?: return null
        return Plan(details.productId, details.name, paid.formattedPrice, details.productId == YEARLY, trial != null, details, offer.offerToken)
    }

    /** Droits relus auprès de Google Play ; achats non encore confirmés acquittés (sinon remboursés au bout de 3 jours). */
    suspend fun refresh() {
        if (!connected()) return
        val purchases = client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.SUBS).build()).purchasesList
        acknowledge(purchases)
        val current = purchases.firstOrNull { it.purchaseState == Purchase.PurchaseState.PURCHASED && it.products.any { p -> p == YEARLY || p == MONTHLY } }
        _active.value = current?.let { ActiveSubscription(it.products.first(), it.isAutoRenewing) }
    }

    private suspend fun acknowledge(purchases: List<Purchase>) {
        for (purchase in purchases.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED && !it.isAcknowledged }) {
            client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(purchase.purchaseToken).build())
        }
    }

    fun purchase(activity: Activity, plan: Plan) {
        _error.value = null
        val params = BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(listOf(BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(plan.details).setOfferToken(plan.offerToken).build()))
            .setObfuscatedAccountId(accountToken)
            .build()
        val result = client.launchBillingFlow(activity, params)
        if (result.responseCode != BillingClient.BillingResponseCode.OK) _error.value = context.getString(app.shreddish.R.string.achat_impossible_reessaie_plus_tard)
    }

    private suspend fun onPurchases(result: BillingResult, purchases: List<Purchase>?) {
        when (result.responseCode) {
            BillingClient.BillingResponseCode.OK -> { acknowledge(purchases ?: emptyList()); refresh() }
            BillingClient.BillingResponseCode.USER_CANCELED -> Unit
            else -> _error.value = context.getString(app.shreddish.R.string.achat_impossible_reessaie_plus_tard)
        }
    }

    /** Page Google Play de gestion de l'abonnement. */
    fun manageUri(): android.net.Uri = android.net.Uri.parse(
        "https://play.google.com/store/account/subscriptions" + (_active.value?.let { "?sku=${it.productId}&package=${context.packageName}" } ?: ""),
    )

    /** Saisie d'un code promotionnel dans Google Play (partenaires, promotions : spec 028). */
    fun redeemUri(): android.net.Uri = android.net.Uri.parse("https://play.google.com/redeem")
}
