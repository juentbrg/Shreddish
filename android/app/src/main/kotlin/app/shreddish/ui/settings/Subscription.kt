package app.shreddish.ui.settings

import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.CardGiftcard
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.ConfirmationNumber
import androidx.compose.material.icons.outlined.CreditCard
import androidx.compose.material.icons.outlined.Groups
import androidx.compose.material.icons.outlined.LockOpen
import androidx.compose.material.icons.outlined.RadioButtonUnchecked
import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.Restaurant
import androidx.compose.material.icons.outlined.ShoppingCart
import androidx.compose.material.icons.outlined.TrendingDown
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.shreddish.R
import app.shreddish.billing.ActiveSubscription
import app.shreddish.billing.Plan
import app.shreddish.billing.SubscriptionStore
import app.shreddish.ui.ActionRow
import app.shreddish.ui.ChevronRow
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.PageHero
import app.shreddish.ui.PillButton
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.findActivity
import app.shreddish.ui.market.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import kotlin.math.ceil
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Abonnement (spec 017, FR-1715 ; `PaywallView` iOS) en trois niveaux : formules et bouton d'achat (prix facturé en
 * premier, essai de 7 jours si le compte Google y a encore droit) ; « déjà abonné ou un code » (restauration, code
 * promo Google Play) ; conditions de renouvellement et liens conditions et confidentialité en pied. Formules
 * indisponibles : message, aucune promesse d'essai ni bouton d'achat.
 */
@Composable
fun PaywallScreen(store: SubscriptionStore, close: () -> Unit) {
    // Conditions et confidentialité poussées dans la feuille (`NavigationLink` iOS) : le paywall reste ouvert dessous.
    var legal by rememberSaveable { mutableStateOf<Boolean?>(null) }
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val plans by store.plans.collectAsState()
    val active by store.active.collectAsState()
    val error by store.purchaseError.collectAsState()
    val purchasing by store.purchasing.collectAsState()
    var restoreMessage by remember { mutableStateOf<String?>(null) }
    var selected by rememberSaveable { mutableStateOf(app.shreddish.billing.YEARLY) }
    var reloading by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { store.load() }
    // Fermé quand un abonnement arrive (achat, restauration) ; ouvert malgré un abonnement en cours (refus du serveur) : reste.
    var wasSubscribed by rememberSaveable { mutableStateOf(active != null) }
    LaunchedEffect(active) { if (active == null) wasSubscribed = false else if (!wasSubscribed) close() }
    val available = plans.orEmpty()
    val trial = store.isEligibleForTrial && available.isNotEmpty()
    val plan = available.firstOrNull { it.id == selected }
    // Texte légal par-dessus : formule choisie gardée au retour.
    legal?.let { privacy ->
        BackHandler { legal = null }
        LegalTextScreen(privacy) { legal = null }
        return
    }
    // Feuille `dialog()` : `LocalContext` enveloppe l'activité, remontée pour lancer l'achat.
    val buy = { plan?.let { chosen -> context.findActivity()?.let { store.purchase(it, chosen) } }; Unit }
    SubPage(
        stringResource(R.string.ta_semaine_de_repas_calee_sur_tes), LocalSheetClose.current ?: close, tint = Theme.palette.action, spacing = 18.dp, closeLabel = stringResource(R.string.plus_tard),
        actions = { if (trial) Tag(stringResource(R.string.t_7_jours_gratuits_sans_engagement), Modifier.testTag("trialBadge"), tint = Theme.palette.leaf) },
        pinned = if (plan == null) null else ({
            MarketButton(if (trial) stringResource(R.string.essayer_7_jours_gratuitement) else stringResource(R.string.s_abonner), Modifier.testTag("startTrial"), loading = purchasing, onClick = buy)
            NoteText(billingLine(plan, trial), Modifier.fillMaxWidth(), align = TextAlign.Center)
        }),
    ) {
        Benefits()
        when {
            available.isNotEmpty() -> Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { for (item in available) PlanCard(item, selected == item.id, available) { selected = item.id } }
            plans == null || reloading -> LoadingPlans()
            else -> SoftCard(Theme.palette.neutral, spacing = 12.dp) {
                Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}.testTag("plansUnavailable"), Arrangement.spacedBy(3.dp), Alignment.CenterHorizontally) {
                    Text(stringResource(R.string.formules_indisponibles_pour_le_moment), style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink, textAlign = TextAlign.Center)
                    NoteText(stringResource(R.string.reessaie_un_peu_plus_tard), align = TextAlign.Center)
                }
                MarketButton(stringResource(R.string.reessayer), Modifier.testTag("reloadPlans"), icon = "refresh", kind = ButtonKind.Card) {
                    reloading = true
                    scope.launch { store.load(); reloading = false }
                }
            }
        }
        if (trial && plan != null) TrialSteps(plan)
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            // Retour visible : abonnement retrouvé (écran fermé par `active`), sinon message.
            OtherActions(store, "restorePurchases") { found -> if (!found) restoreMessage = context.getString(R.string.aucun_abonnement_a_restaurer) else if (wasSubscribed) close() }
            restoreMessage?.let { NoticeCard(it, Modifier.testTag("restoreMessage"), Theme.palette.neutral, icon = "info") }
        }
        Column(Modifier.padding(horizontal = 4.dp), Arrangement.spacedBy(4.dp)) {
            NoteText(stringResource(if (store.isEligibleForTrial) R.string.android_paywall_trial_note else R.string.android_paywall_note))
            Wrap(Modifier.testTag("paywallLegal"), 18.dp) {
                TextAction(stringResource(R.string.conditions_d_utilisation)) { legal = false }
                TextAction(stringResource(R.string.politique_de_confidentialite)) { legal = true }
            }
        }
    }
    // Achat refusé : message de Google Play, nouvel essai possible.
    var shownError by rememberSaveable { mutableStateOf<String?>(null) }
    LaunchedEffect(error, purchasing) { if (!purchasing) shownError = error }
    shownError?.let { message ->
        ConfirmSheet(Glyph.Icon("card"), stringResource(R.string.achat_impossible), message, { shownError = null }, confirm = stringResource(R.string.reessayer), cancel = stringResource(R.string.fermer), tag = "retryPurchase") { shownError = null; buy() }
    }
}

/** Ticket de caisse : ce que l'abonnement comprend. */
@Composable
private fun Benefits() = Column(Modifier.fillMaxWidth().receiptPaper()) {
    listOf(
        "riz" to stringResource(R.string.une_semaine_de_menus_cales_sur_tes), "ticket" to stringResource(R.string.courses_au_prix_reel_paquets_entiers_sans),
        "panier" to stringResource(R.string.tout_le_foyer_avec_un_seul_abonnement), "balance" to stringResource(R.string.calibration_sur_tes_pesees_suivi_de_tes),
    ).forEachIndexed { index, (art, text) ->
        if (index > 0) DashedLine()
        Row(Modifier.padding(vertical = 10.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
            FoodImage(art, 40.dp)
            Text(text, Modifier.weight(1f), style = Type.body(), color = Theme.palette.ink)
        }
    }
}

@Composable
private fun PlanCard(plan: Plan, selected: Boolean, plans: List<Plan>, select: () -> Unit) {
    val view = rememberHapticView()
    val shape = RoundedCornerShape(26.dp)
    val border by animateDpAsState(if (selected) 3.dp else 0.dp, label = "plan")
    val p = Theme.palette
    val interaction = remember { MutableInteractionSource() }
    Row(
        Modifier.fillMaxWidth().springPress(interaction).selectable(selected, interaction, null, role = Role.RadioButton) { if (!selected) Haptics.tick(view); select() }.testTag("plan-${plan.id}")
            .cardBackground().then(if (border > 0.dp) Modifier.border(border, p.accent, shape) else Modifier).padding(18.dp),
        Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
    ) {
        CheckCircle(selected)
        Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
            Wrap(spacing = 8.dp) {
                Text(if (plan.isYearly) stringResource(R.string.annuel) else stringResource(R.string.mensuel), style = Type.display(21, FontWeight.Bold), color = p.ink)
                if (plan.isYearly) savings(plans)?.let { Tag(Format.percent(-it / 100.0), tint = p.leaf) }
            }
            (if (plan.isYearly) monthlyEquivalent(plan)?.let { stringResource(R.string.soit_par_mois, it) } else stringResource(R.string.sans_engagement))?.let { NoteText(it) }
        }
        Column(horizontalAlignment = Alignment.End) {
            CapFont(1.5f) { Text(plan.price, style = Type.display(23), color = p.ink, maxLines = 1) }
            NoteText(if (plan.isYearly) stringResource(R.string.par_an) else stringResource(R.string.par_mois))
        }
    }
}

/** Formules en cours de chargement : cartes vides qui respirent. */
@Composable
private fun LoadingPlans() {
    val label = stringResource(R.string.chargement_des_formules)
    val alpha = if (reduceMotion()) 1f else rememberInfiniteTransition(label = "plans").animateFloat(1f, 0.45f, infiniteRepeatable(tween(800), RepeatMode.Reverse), label = "plans").value
    Column(Modifier.clearAndSetSemantics { contentDescription = label }, Arrangement.spacedBy(12.dp)) {
        repeat(2) {
            MarketCard {
                Row(Modifier.fillMaxWidth().graphicsLayer { this.alpha = alpha }, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                    val bone = @Composable { width: Int, height: Int -> Box(Modifier.size(width.dp, height.dp).background(Theme.palette.well, CircleShape)) }
                    bone(28, 28)
                    Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp)) { bone(104, 16); bone(156, 12) }
                    bone(70, 24)
                }
            }
        }
    }
}

/** Essai : aujourd'hui, puis 7e jour (premier paiement sauf résiliation). */
@Composable
private fun TrialSteps(plan: Plan) = MarketCard(Modifier.semantics(mergeDescendants = true) {}) {
    val p = Theme.palette
    Row(Modifier.height(IntrinsicSize.Min), Arrangement.spacedBy(16.dp)) {
        Column(Modifier.fillMaxHeight().padding(vertical = 4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.size(16.dp).background(p.leaf.bar, CircleShape))
            Box(Modifier.weight(1f).width(4.dp).background(Brush.verticalGradient(listOf(p.leaf.bar, p.accent))))
            Box(Modifier.size(16.dp).background(p.accent, CircleShape))
        }
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            TrialStep(stringResource(R.string.aujourd_hui_baca), stringResource(R.string.acces_complet_rien_a_payer))
            TrialStep(stringResource(R.string.jour_7), stringResource(if (plan.isYearly) R.string.premier_paiement_de_par_an_sauf_si else R.string.premier_paiement_de_par_mois_sauf_si, plan.price))
        }
    }
}

@Composable
private fun TrialStep(title: String, text: String) = Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
    Text(title, style = Type.body(FontWeight.Bold), color = Theme.palette.ink)
    Text(text, style = Type.sub(), color = Theme.palette.muted)
}

/** « Restaurer mes achats », puis code promo Google Play, saisi dans le Play Store. */
@Composable
private fun OtherActions(store: SubscriptionStore, restoreTag: String, restored: (Boolean) -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    RowCard {
        LinkRow(stringResource(R.string.restaurer_mes_achats), Modifier.testTag(restoreTag), icon = "refresh", tint = Theme.palette.neutral) { scope.launch { restored(store.restore()) } }
        LinkRow(stringResource(R.string.code_promo_google_play), Modifier.testTag("redeemCode"), art = "ticket", tint = Theme.palette.neutral) { context.startActivity(Intent(Intent.ACTION_VIEW, store.redeemUri())) }
    }
}

@Composable
private fun billingLine(plan: Plan, trial: Boolean) = stringResource(
    when {
        plan.isYearly && trial -> R.string.t_7_jours_gratuits_puis_par_an_resiliable
        trial -> R.string.t_7_jours_gratuits_puis_par_mois_resiliable
        plan.isYearly -> R.string.par_an_resiliable_a_tout_moment
        else -> R.string.par_mois_resiliable_a_tout_moment
    }, plan.price,
)

/** Annuel : équivalent mensuel (sous le prix facturé, qui reste le plus visible). */
private fun monthlyEquivalent(plan: Plan): String? {
    val phase = plan.details.subscriptionOfferDetails?.firstOrNull { it.offerToken == plan.offerToken }
        ?.pricingPhases?.pricingPhaseList?.lastOrNull() ?: return null
    val format = java.text.NumberFormat.getCurrencyInstance().apply { currency = java.util.Currency.getInstance(phase.priceCurrencyCode) }
    // Arrondi au centime du format (49,99 € / 12 → 4,17 €).
    return Format.printable(format.format(phase.priceAmountMicros / 12_000_000.0))
}

/** Réduction de l'annuel face à douze mois du mensuel, en pourcentage entier ; null si non significative. */
private fun savings(plans: List<Plan>): Int? {
    fun micros(plan: Plan?) = plan?.details?.subscriptionOfferDetails?.firstOrNull { it.offerToken == plan.offerToken }
        ?.pricingPhases?.pricingPhaseList?.lastOrNull()?.priceAmountMicros
    val yearly = micros(plans.firstOrNull { it.isYearly }) ?: return null
    val monthly = micros(plans.firstOrNull { !it.isYearly }) ?: return null
    if (monthly <= 0 || yearly <= 0) return null
    // Micros entiers, division entière : arrondi vers le bas, jamais une réduction plus forte que la réelle
    // (49,99 € contre 12 × 7,99 € = 95,88 € : 47,86 % → « −47 % », comme iOS).
    val fullYear = monthly * 12
    val percent = ((fullYear - yearly) * 100 / fullYear).toInt()
    return percent.takeIf { it >= 5 }
}

/** Profil → Abonnement (`SubscriptionSettingsView`) : carte de fidélité de l'essai, formule, gestion Google Play, ou écran d'achat. */
@Composable
fun SubscriptionScreen(store: SubscriptionStore, openPaywall: () -> Unit, back: () -> Unit) {
    val context = LocalContext.current
    val active by store.active.collectAsState()
    var restoreMessage by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { store.load() }
    SubPage(stringResource(R.string.abonnement), back, spacing = 16.dp) {
        val current = active
        LoyaltyCard(current)
        if (current != null) {
            val trial = current.isTrial()
            RowCard {
                InfoRow(stringResource(R.string.formule), if (current.isYearly) stringResource(R.string.annuelle) else stringResource(R.string.mensuelle), "plan")
                // Google Play : date d'achat et renouvellement ; fin d'essai seulement (date de renouvellement inconnue, spec 030).
                current.trialEndsAtMillis?.takeIf { trial }?.let { InfoRow(if (current.willRenew) stringResource(R.string.premier_paiement) else stringResource(R.string.fin_de_l_acces), longDay(it)) }
                current.purchasedAtMillis?.takeIf { !trial }?.let { InfoRow(stringResource(R.string.android_subscribed_since), longDay(it)) }
                InfoRow(stringResource(R.string.android_auto_renewal), stringResource(if (current.willRenew) R.string.active else R.string.desactive), "autoRenewal")
            }
            MarketButton(stringResource(R.string.gerer_mon_abonnement), Modifier.testTag("manageSubscription"), kind = ButtonKind.Calm) { context.startActivity(Intent(Intent.ACTION_VIEW, store.manageUri())) }
        } else MarketButton(if (store.isEligibleForTrial) stringResource(R.string.essayer_7_jours_gratuitement) else stringResource(R.string.s_abonner), Modifier.testTag("openPaywall"), onClick = openPaywall)
        restoreMessage?.let { NoticeCard(it, Modifier.testTag("restoreMessage"), Theme.palette.neutral, icon = "info") }
        // Même ordre que l'écran d'achat (paywall) : « Restaurer mes achats », puis le code promo.
        OtherActions(store, "restoreSubscription") { found -> restoreMessage = if (found) null else context.getString(R.string.aucun_abonnement_a_restaurer) }
        SideNote(stringResource(R.string.un_abonnement_couvre_tout_le_foyer))
    }
}

@Composable
private fun InfoRow(title: String, value: String, tag: String = title) = MarketRow(title, Modifier.semantics(mergeDescendants = true) {}.testTag(tag)) {
    Text(value, style = Type.sub(FontWeight.Bold), color = Theme.palette.ink, textAlign = TextAlign.End)
}

/** Sept pastilles : une par jour d'essai, toutes pleines une fois abonné. */
@Composable
private fun LoyaltyCard(active: ActiveSubscription?) {
    val p = Theme.palette
    val trial = active?.isTrial() == true
    val day = active?.trialEndsAtMillis?.let { (8 - ceil((it - System.currentTimeMillis()) / 86_400_000.0).toInt()).coerceIn(1, 7) } ?: 1
    val filled = if (active == null) 0 else if (trial) day else 7
    Column(
        Modifier.fillMaxWidth().floatingBackground(30.dp, p.accent).padding(20.dp).semantics(mergeDescendants = true) {}.testTag(if (active == null) "noSubscription" else "activeSubscription"),
        Arrangement.spacedBy(18.dp),
    ) {
        CapFont(1.6f) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(R.string.shreddish_complet), Modifier.weight(1f), style = Type.display(23), color = p.onAccent)
                FoodImage("balance", 50.dp, Modifier.bob(3.dp))
            }
        }
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
            for (index in 1..7) Box(
                Modifier.size(38.dp).then(if (index <= filled) Modifier.background(p.onAccent, CircleShape) else Modifier.drawBehind {
                    drawCircle(p.onAccent.copy(alpha = 0.75f), size.minDimension / 2 - 1.dp.toPx(), style = Stroke(2.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(4.dp.toPx(), 4.dp.toPx()))))
                }),
                contentAlignment = Alignment.Center,
            ) { if (index <= filled) Ico("check", 19.dp, tint = p.accent) }
        }
        Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(
                when {
                    active == null -> stringResource(R.string.pas_encore_abonne)
                    !active.willRenew -> stringResource(R.string.resilie)
                    trial -> stringResource(R.string.essai_jour_sur_7, day)
                    else -> stringResource(R.string.abonnement_actif)
                }, style = Type.display(20, FontWeight.Bold), color = p.onAccent,
            )
            val end = active?.trialEndsAtMillis?.takeIf { trial }?.let(::longDay)
            Text(
                when {
                    active == null -> stringResource(R.string.menus_de_la_semaine_recettes_courses_au)
                    !active.willRenew -> if (end != null) stringResource(R.string.acces_complet_jusqu_au, end) else stringResource(R.string.resilie_acces_complet_jusqu_a_la_date)
                    end != null -> stringResource(R.string.premier_paiement_le, end)
                    else -> stringResource(R.string.un_abonnement_couvre_tout_le_foyer)
                }, style = Type.sub(), color = p.onAccent,
            )
        }
    }
}

private fun longDay(millis: Long): String =
    java.time.format.DateTimeFormatter.ofLocalizedDate(java.time.format.FormatStyle.LONG).format(java.time.Instant.ofEpochMilli(millis).atZone(java.time.ZoneId.systemDefault()).toLocalDate())
