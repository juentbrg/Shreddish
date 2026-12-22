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

/**
 * Abonnement en cours (réglages → Abonnement). Google Play donne à l'app la date d'achat et le renouvellement
 * automatique, ni la date de fin ni la phase d'essai : essai déduit de l'offre d'essai lancée depuis cet appareil,
 * durée lue dans l'offre (`trialEndsAtMillis`, null sinon) ; aucune date de renouvellement calculée (spec 030).
 */
data class ActiveSubscription(
    val productId: String, val willRenew: Boolean, val purchasedAtMillis: Long? = null, val trialEndsAtMillis: Long? = null,
) {
    val isYearly get() = productId == YEARLY
    /** Pendant l'essai gratuit (achat de l'offre d'essai depuis cet appareil). */
    fun isTrial(nowMillis: Long = System.currentTimeMillis()) = trialEndsAtMillis?.let { nowMillis < it } ?: false

    companion object {
        /**
         * Fin de l'essai : achat trouvé dans l'heure qui suit le lancement de l'offre d'essai sur cet appareil
         * (`trialLaunchedAt`), durée de la phase gratuite de l'offre (`trialDays`) ; null sinon.
         */
        fun trialEnd(purchasedAtMillis: Long, trialLaunchedAtMillis: Long?, trialDays: Int?): Long? {
            val launched = trialLaunchedAtMillis ?: return null
            val days = trialDays?.takeIf { it > 0 } ?: return null
            if (purchasedAtMillis < launched - 60_000 || purchasedAtMillis > launched + 3_600_000) return null
            return purchasedAtMillis + days * 86_400_000L
        }

        /** Jours de la phase gratuite (« P7D », « P1W ») ; null si elle se compte en mois ou années. */
        fun trialDays(billingPeriod: String?): Int? = billingPeriod?.let { runCatching { java.time.Period.parse(it) }.getOrNull() }
            ?.takeIf { it.months == 0 && it.years == 0 }?.days?.takeIf { it > 0 }

        /**
         * Abonnement après une relecture des achats : celui trouvé (null : aucun) si Google Play a répondu, sinon l'état
         * précédent ; une erreur de Google Play n'est pas une résiliation.
         */
        fun afterQuery(responseCode: Int, previous: ActiveSubscription?, found: () -> ActiveSubscription?) =
            if (responseCode == BillingClient.BillingResponseCode.OK) found() else previous
    }
}

const val YEARLY = "app.shreddish.yearly"
const val MONTHLY = "app.shreddish.monthly"

/**
 * Abonnement (spec 017, FR-1715 ; portage de `SubscriptionStore` iOS sur Google Play Billing) : mensuel, annuel, essai
 * de 7 jours offert par Google une fois par compte. `enforced` faux (debug) : accès complet sans abonnement. `sync` :
 * achat en cours envoyé au serveur à chaque relecture (spec 030, une fois par couple installation / achat) ; null sans
 * serveur. `resend` : preuve oubliée et renvoyée, après un accès refusé par le serveur ; vrai si l'accès est rendu.
 */
class SubscriptionStore(
    private val context: Context,
    private val scope: CoroutineScope,
    val enforced: Boolean,
    private val sync: (suspend (purchaseToken: String) -> Boolean)? = null,
    private val resend: (suspend (purchaseToken: String) -> Boolean)? = null,
) {
    private val _plans = MutableStateFlow<List<Plan>?>(null)
    /** null : pas encore chargées ; vide : Google Play indisponible ou produits absents. */
    val plans: StateFlow<List<Plan>?> = _plans
    private val _active = MutableStateFlow<ActiveSubscription?>(null)
    val active: StateFlow<ActiveSubscription?> = _active
    private val _error = MutableStateFlow<String?>(null)
    val purchaseError: StateFlow<String?> = _error
    /** Achat lancé, en attente de Google Play : bouton d'achat « en cours ». */
    private val _purchasing = MutableStateFlow(false)
    val purchasing: StateFlow<Boolean> = _purchasing

    private val client = BillingClient.newBuilder(context)
        .setListener { result, purchases -> scope.launch { onPurchases(result, purchases) } }
        .enablePendingPurchases(PendingPurchasesParams.newBuilder().enableOneTimeProducts().build())
        // Service Google Play perdu en cours de route : reconnecté par la bibliothèque au prochain appel (PBL 8).
        .enableAutoServiceReconnection()
        .build()

    /** Génération autorisée : abonné (essai compris) ou paiement non exigé. */
    val hasAccess get() = !enforced || _active.value != null

    /** Essai encore possible : Google ne renvoie l'offre d'essai qu'aux comptes qui y ont droit. */
    val isEligibleForTrial get() = _plans.value?.takeIf { it.isNotEmpty() }?.any { it.hasTrial } ?: true

    private val prefs get() = context.getSharedPreferences("subscription", Context.MODE_PRIVATE)

    /** Identifiant pseudonyme de l'installation joint aux achats : relie l'achat à l'installation côté serveur. */
    private val accountToken: String
        get() = prefs.getString("accountToken", null) ?: UUID.randomUUID().toString().also { prefs.edit().putString("accountToken", it).apply() }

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
            // Extension ktx (PBL 8) : produits trouvés seulement ; un produit absent ou sans offre n'est pas proposé.
            val details = client.queryProductDetails(params).productDetailsList.orEmpty()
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
        // Serveur prévenu de l'achat (sinon 402 et écran d'abonnement en boucle) ; attendu : après un achat, l'action
        // suivante trouve l'installation déjà abonnée.
        currentPurchase()?.let { sync?.invoke(it.purchaseToken) }
    }

    /**
     * Accès refusé par le serveur alors que l'abonnement court peut-être (renouvellement pas encore vu par lui) : achats
     * relus, preuve renvoyée. Vrai si le serveur rend l'accès ; faux sans abonnement en cours.
     */
    suspend fun recoverAccess(): Boolean = currentPurchase()?.let { resend?.invoke(it.purchaseToken) } ?: false

    /** Achats relus auprès de Google Play, état mis à jour ; abonnement en cours, null sans abonnement ou sans réponse. */
    private suspend fun currentPurchase(): Purchase? {
        if (!connected()) return null
        val result = client.queryPurchasesAsync(QueryPurchasesParams.newBuilder().setProductType(BillingClient.ProductType.SUBS).build())
        val purchases = result.purchasesList
        acknowledge(purchases)
        val current = purchases.firstOrNull { it.purchaseState == Purchase.PurchaseState.PURCHASED && it.products.any { p -> p == YEARLY || p == MONTHLY } }
        _active.value = ActiveSubscription.afterQuery(result.billingResult.responseCode, _active.value) {
            current?.let {
                val product = it.products.first()
                val launched = prefs.getLong("trialLaunched-$product", 0L).takeIf { at -> at > 0 }
                val days = prefs.getInt("trialDays-$product", 0).takeIf { d -> d > 0 }
                ActiveSubscription(product, it.isAutoRenewing, it.purchaseTime, ActiveSubscription.trialEnd(it.purchaseTime, launched, days))
            }
        }
        return current
    }

    private suspend fun acknowledge(purchases: List<Purchase>) {
        for (purchase in purchases.filter { it.purchaseState == Purchase.PurchaseState.PURCHASED && !it.isAcknowledged }) {
            client.acknowledgePurchase(AcknowledgePurchaseParams.newBuilder().setPurchaseToken(purchase.purchaseToken).build())
        }
    }

    fun purchase(activity: Activity, plan: Plan) {
        _error.value = null
        _purchasing.value = true
        // Offre d'essai lancée : l'achat qui suit est un essai (Google ne le dit pas à l'app), durée lue dans l'offre.
        if (plan.hasTrial) {
            val free = plan.details.subscriptionOfferDetails?.firstOrNull { it.offerToken == plan.offerToken }?.pricingPhases?.pricingPhaseList?.firstOrNull()
            prefs.edit().putLong("trialLaunched-${plan.id}", System.currentTimeMillis())
                .putInt("trialDays-${plan.id}", ActiveSubscription.trialDays(free?.billingPeriod) ?: 0).apply()
        }
        val params = BillingFlowParams.newBuilder()
            .setProductDetailsParamsList(listOf(BillingFlowParams.ProductDetailsParams.newBuilder().setProductDetails(plan.details).setOfferToken(plan.offerToken).build()))
            .setObfuscatedAccountId(accountToken)
            .build()
        val result = client.launchBillingFlow(activity, params)
        if (result.responseCode != BillingClient.BillingResponseCode.OK) {
            _purchasing.value = false
            _error.value = context.getString(app.shreddish.R.string.achat_impossible_reessaie_plus_tard)
        }
    }

    /** « Restaurer mes achats » : droits relus ; vrai si un abonnement est actif. */
    suspend fun restore(): Boolean {
        refresh()
        return _active.value != null
    }

    private suspend fun onPurchases(result: BillingResult, purchases: List<Purchase>?) {
        // Réponse de Google Play (achat, annulation, erreur) : bouton d'achat rendu.
        _purchasing.value = false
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
