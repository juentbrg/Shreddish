package app.shreddish.ui.settings

import android.content.Intent
import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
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
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.shreddish.R
import app.shreddish.billing.Plan
import app.shreddish.billing.SubscriptionStore
import app.shreddish.ui.ActionRow
import app.shreddish.ui.ChevronRow
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.PageHero
import app.shreddish.ui.PillButton
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.findActivity
import app.shreddish.ui.theme.Theme
import kotlinx.coroutines.launch

/**
 * Abonnement (spec 017, FR-1715 ; `PaywallView` iOS) en trois niveaux : formules et bouton d'achat (prix facturé en
 * premier, essai de 7 jours si le compte Google y a encore droit) ; « déjà abonné ou un code » (restauration, code
 * promo Google Play) ; conditions de renouvellement et liens conditions et confidentialité en pied.
 */
@Composable
fun PaywallScreen(store: SubscriptionStore, close: () -> Unit) {
    // Conditions et confidentialité poussées dans la feuille (`NavigationLink` iOS) : le paywall reste ouvert dessous.
    var legal by androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf<Boolean?>(null) }
    val openLegal: (Boolean) -> Unit = { legal = it }
    val context = LocalContext.current
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val haptics = LocalHapticFeedback.current
    val plans by store.plans.collectAsState()
    val active by store.active.collectAsState()
    val error by store.purchaseError.collectAsState()
    val purchasing by store.purchasing.collectAsState()
    var restoreMessage by remember { mutableStateOf<String?>(null) }
    var selected by remember { mutableStateOf(app.shreddish.billing.YEARLY) }
    LaunchedEffect(Unit) { store.load() }
    // Fermé quand un abonnement arrive (achat, restauration) ; ouvert malgré un abonnement en cours (refus du serveur) : reste.
    var wasSubscribed by androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf(active != null) }
    LaunchedEffect(active) { if (active == null) wasSubscribed = false else if (!wasSubscribed) close() }
    val available = plans.orEmpty()
    val trial = store.isEligibleForTrial && available.isNotEmpty()
    val plan = available.firstOrNull { it.id == selected }
    // Texte légal par-dessus : formule choisie gardée au retour.
    legal?.let { privacy ->
        androidx.activity.compose.BackHandler { legal = null }
        androidx.compose.runtime.CompositionLocalProvider(app.shreddish.ui.LocalInSheet provides false, app.shreddish.ui.LocalSheetClose provides null) {
            LegalTextScreen(privacy) { legal = null }
        }
        return
    }
    Column(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f)) {
            PushedScreen("", close) {
                // « Plus tard » en haut à gauche, comme la feuille iOS.
                app.shreddish.ui.ToolbarTextButton(onClick = app.shreddish.ui.LocalSheetClose.current ?: close) { Text(stringResource(R.string.plus_tard), color = Theme.palette.ink) }
                Header(trial)
                Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    Benefit(Icons.Outlined.Restaurant, Theme.palette.proteinSoft, Theme.palette.proteinInk, stringResource(R.string.une_semaine_de_menus_cales_sur_tes))
                    Benefit(Icons.Outlined.ShoppingCart, Theme.palette.successSoft, Theme.palette.success, stringResource(R.string.courses_au_prix_reel_paquets_entiers_sans))
                    Benefit(Icons.Outlined.Groups, Theme.palette.fatSoft, Theme.palette.fatInk, stringResource(R.string.tout_le_foyer_avec_un_seul_abonnement))
                    @Suppress("DEPRECATION") Benefit(Icons.Outlined.TrendingDown, Theme.palette.wheat, Theme.palette.wheatInk, stringResource(R.string.calibration_sur_tes_pesees_suivi_de_tes))
                }
                when {
                    plans == null -> CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally).padding(24.dp), color = Theme.palette.accent)
                    available.isEmpty() -> Text(
                        stringResource(R.string.android_plans_unavailable), color = Theme.palette.muted,
                        modifier = Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(16.dp).testTag("plansUnavailable"),
                    )
                    else -> Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        available.forEach {
                            PlanCard(it, selected == it.id, available) {
                                if (selected != it.id) haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                selected = it.id
                            }
                        }
                    }
                }
                if (trial && plan != null) TrialSteps(plan)
                FormSection(header = stringResource(R.string.deja_abonne_ou_un_code)) {
                    // Retour visible : abonnement retrouvé (écran fermé par `active`), sinon message.
                    ActionRow(stringResource(R.string.restaurer_mes_achats), Icons.Outlined.Refresh, Modifier.testTag("restorePurchases")) {
                        scope.launch { if (!store.restore()) restoreMessage = context.getString(R.string.aucun_abonnement_a_restaurer) else if (wasSubscribed) close() }
                    }
                    restoreMessage?.let { Text(it, Modifier.padding(horizontal = 16.dp, vertical = 10.dp).testTag("restoreMessage"), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted) }
                    RowDivider()
                    // Code promo Google Play, saisi dans le Play Store.
                    ActionRow(stringResource(R.string.code_promo_google_play), Icons.Outlined.ConfirmationNumber, Modifier.testTag("redeemCode")) {
                        context.startActivity(Intent(Intent.ACTION_VIEW, store.redeemUri()))
                    }
                }
                LegalFooter(store.isEligibleForTrial, openLegal)
            }
        }
        // Feuille `dialog()` : `LocalContext` enveloppe l'activité, remontée pour lancer l'achat.
        if (plan != null) PurchaseBar(plan, trial, error, purchasing) { context.findActivity()?.let { store.purchase(it, plan) } }
    }
}

@Composable
private fun Header(trial: Boolean) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(
            stringResource(R.string.shreddish_complet).uppercase(), style = MaterialTheme.typography.labelMedium,
            fontWeight = FontWeight.Bold, letterSpacing = 0.8.sp, color = Theme.palette.wheatInk,
        )
        Text(stringResource(R.string.ta_semaine_de_repas_calee_sur_tes), style = MaterialTheme.typography.headlineMedium, color = Theme.palette.ink)
        if (trial) {
            Row(
                Modifier.background(Theme.palette.successSoft, CircleShape).padding(horizontal = 12.dp, vertical = 6.dp).testTag("trialBadge"),
                horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Outlined.CardGiftcard, null, tint = Theme.palette.success, modifier = Modifier.size(18.dp))
                Text(stringResource(R.string.t_7_jours_gratuits_sans_engagement), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.success)
            }
        }
    }
}

@Composable
private fun Benefit(icon: ImageVector, soft: Color, ink: Color, text: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(34.dp).background(soft, RoundedCornerShape(10.dp)), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = ink, modifier = Modifier.size(18.dp))
        }
        Text(text, style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink)
    }
}

@Composable
private fun PlanCard(plan: Plan, selected: Boolean, plans: List<Plan>, select: () -> Unit) {
    val border by animateColorAsState(if (selected) Theme.palette.accent else Theme.palette.line, label = "plan")
    val fill by animateColorAsState(if (selected) Theme.palette.tomatoSoft.copy(alpha = 0.45f) else Theme.palette.card, label = "planFill")
    Row(
        Modifier.fillMaxWidth().background(fill, RoundedCornerShape(20.dp))
            .border(BorderStroke(if (selected) 2.dp else 1.dp, border), RoundedCornerShape(20.dp))
            .clickable(onClick = select).padding(16.dp).testTag("plan-${plan.id}"),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Icon(
            if (selected) Icons.Outlined.CheckCircle else Icons.Outlined.RadioButtonUnchecked, null,
            tint = if (selected) Theme.palette.accent else Theme.palette.muted.copy(alpha = 0.6f), modifier = Modifier.size(24.dp),
        )
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(if (plan.isYearly) R.string.annuel else R.string.mensuel), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
                if (plan.isYearly) savings(plans)?.let {
                    Text(
                        app.shreddish.ui.Format.percent(-it / 100.0), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.onAccent,
                        modifier = Modifier.background(Theme.palette.accent, CircleShape).padding(horizontal = 8.dp, vertical = 3.dp),
                    )
                }
            }
            val detail = if (plan.isYearly) monthlyEquivalent(plan)?.let { stringResource(R.string.soit_par_mois, it) } else stringResource(R.string.sans_engagement)
            detail?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted) }
        }
        Column(horizontalAlignment = Alignment.End) {
            Text(plan.price, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.ExtraBold, color = Theme.palette.ink)
            Text(stringResource(if (plan.isYearly) R.string.par_an else R.string.par_mois), style = MaterialTheme.typography.labelMedium, color = Theme.palette.muted)
        }
    }
}

/** Essai : aujourd'hui, puis 7e jour (premier paiement sauf résiliation). */
@Composable
private fun TrialSteps(plan: Plan) {
    Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp)).padding(16.dp)) {
        TrialStep(Icons.Outlined.LockOpen, Theme.palette.success, stringResource(R.string.aujourd_hui_baca), stringResource(R.string.acces_complet_rien_a_payer), last = false)
        TrialStep(
            Icons.Outlined.CreditCard, Theme.palette.accent, stringResource(R.string.jour_7),
            stringResource(if (plan.isYearly) R.string.premier_paiement_de_par_an_sauf_si else R.string.premier_paiement_de_par_mois_sauf_si, plan.price), last = true,
        )
    }
}

@Composable
private fun TrialStep(icon: ImageVector, tint: Color, title: String, text: String, last: Boolean) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.size(26.dp).background(tint, CircleShape), contentAlignment = Alignment.Center) {
                Icon(icon, null, tint = Theme.palette.card, modifier = Modifier.size(14.dp))
            }
            if (!last) Box(Modifier.width(2.dp).height(22.dp).background(Theme.palette.line))
        }
        Column(Modifier.padding(top = 3.dp)) {
            Text(title, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
            Text(text, style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        }
    }
}

@Composable
private fun ColumnScope.LegalFooter(trial: Boolean, openLegal: (Boolean) -> Unit) {
    Column(Modifier.fillMaxWidth().padding(bottom = 8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(
            stringResource(if (trial) R.string.android_paywall_trial_note else R.string.android_paywall_note),
            style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted, textAlign = TextAlign.Center,
        )
        Row(Modifier.testTag("paywallLegal"), verticalAlignment = Alignment.CenterVertically) {
            TextButton(onClick = { openLegal(false) }) { Text(stringResource(R.string.conditions_d_utilisation), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.muted) }
            Text("·", color = Theme.palette.muted)
            TextButton(onClick = { openLegal(true) }) { Text(stringResource(R.string.politique_de_confidentialite), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.muted) }
        }
    }
}

/** Bas fixe : bouton d'achat et prix facturé, sur fond papier. */
@Composable
private fun PurchaseBar(plan: Plan, trial: Boolean, error: String?, purchasing: Boolean, buy: () -> Unit) {
    Column(Modifier.fillMaxWidth().background(Theme.palette.paper)) {
        HorizontalDivider(color = Theme.palette.line)
        Column(Modifier.padding(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 8.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            PillButton(stringResource(if (trial) R.string.essayer_7_jours_gratuitement else R.string.s_abonner), Modifier.testTag("startTrial"), loading = purchasing, onClick = buy)
            val line = when {
                plan.isYearly && trial -> R.string.t_7_jours_gratuits_puis_par_an_resiliable
                trial -> R.string.t_7_jours_gratuits_puis_par_mois_resiliable
                plan.isYearly -> R.string.par_an_resiliable_a_tout_moment
                else -> R.string.par_mois_resiliable_a_tout_moment
            }
            Text(stringResource(line, plan.price), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted, textAlign = TextAlign.Center)
            error?.let { Text(it, color = Theme.palette.tomato, style = MaterialTheme.typography.bodySmall) }
        }
    }
}

/** Annuel : équivalent mensuel (sous le prix facturé, qui reste le plus visible). */
private fun monthlyEquivalent(plan: Plan): String? {
    val phase = plan.details.subscriptionOfferDetails?.firstOrNull { it.offerToken == plan.offerToken }
        ?.pricingPhases?.pricingPhaseList?.lastOrNull() ?: return null
    val format = java.text.NumberFormat.getCurrencyInstance().apply { currency = java.util.Currency.getInstance(phase.priceCurrencyCode) }
    // Arrondi au centime du format (49,99 € / 12 → 4,17 €).
    return app.shreddish.ui.Format.printable(format.format(phase.priceAmountMicros / 12_000_000.0))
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

/** Réglages → Abonnement (`SubscriptionSettingsView`) : formule en cours, gestion Google Play, ou écran d'achat. */
@Composable
fun SubscriptionScreen(store: SubscriptionStore, openPaywall: () -> Unit, back: () -> Unit) {
    val context = LocalContext.current
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val active by store.active.collectAsState()
    var restoreMessage by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { store.load() }
    PushedScreen(stringResource(R.string.abonnement), back) {
        val current = active
        val trial = current?.isTrial() == true
        PageHero(
            Icons.Outlined.AutoAwesome, Theme.palette.wheatInk,
            stringResource(if (trial) R.string.essai_en_cours else if (current != null) R.string.abonnement_actif else R.string.shreddish_complet),
            stringResource(R.string.menus_de_la_semaine_recettes_courses_au),
        )
        if (current != null) {
            // Google Play : date d'achat et renouvellement ; fin d'essai seulement (date de renouvellement inconnue, spec 030).
            val date = java.time.format.DateTimeFormatter.ofLocalizedDate(java.time.format.FormatStyle.LONG)
            fun day(millis: Long) = date.format(java.time.Instant.ofEpochMilli(millis).atZone(java.time.ZoneId.systemDefault()).toLocalDate())
            FormSection(
                stringResource(if (trial) R.string.essai_gratuit_en_cours else R.string.abonnement_actif),
                if (!current.willRenew) stringResource(R.string.resilie_acces_complet_jusqu_a_la_date) else null,
            ) {
                FormRow(stringResource(R.string.formule), Modifier.testTag("activeSubscription")) {
                    Text(stringResource(if (current.isYearly) R.string.annuelle else R.string.mensuelle), color = Theme.palette.muted)
                }
                current.trialEndsAtMillis?.takeIf { trial }?.let { end ->
                    RowDivider()
                    FormRow(stringResource(if (current.willRenew) R.string.premier_paiement else R.string.fin_de_l_acces)) { Text(day(end), color = Theme.palette.muted) }
                }
                current.purchasedAtMillis?.takeIf { !trial }?.let { since ->
                    RowDivider()
                    FormRow(stringResource(R.string.android_subscribed_since)) { Text(day(since), color = Theme.palette.muted) }
                }
                RowDivider()
                FormRow(stringResource(R.string.android_auto_renewal), Modifier.testTag("autoRenewal")) {
                    Text(stringResource(if (current.willRenew) R.string.active else R.string.desactive), color = Theme.palette.muted)
                }
            }
            FormSection {
                ChevronRow(stringResource(R.string.gerer_mon_abonnement), Modifier.testTag("manageSubscription")) {
                    context.startActivity(Intent(Intent.ACTION_VIEW, store.manageUri()))
                }
            }
        } else {
            // Action principale de l'écran : bouton plein, couleur de l'app (pas une ligne de liste), comme iOS.
            Column {
                PillButton(
                    stringResource(if (store.isEligibleForTrial) R.string.essayer_7_jours_gratuitement else R.string.s_abonner), Modifier.testTag("openPaywall"),
                    icon = Icons.Outlined.AutoAwesome, onClick = openPaywall,
                )
                Text(stringResource(R.string.un_abonnement_couvre_tout_le_foyer), Modifier.padding(horizontal = 4.dp, vertical = 6.dp), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
            }
        }
        // Même ordre que l'écran d'achat (paywall) : « Restaurer mes achats », puis « J'ai un code ».
        FormSection {
            app.shreddish.ui.ActionRow(stringResource(R.string.restaurer_mes_achats), Icons.Outlined.Refresh, Modifier.testTag("restoreSubscription")) {
                scope.launch { restoreMessage = if (store.restore()) null else context.getString(R.string.aucun_abonnement_a_restaurer) }
            }
            RowDivider()
            app.shreddish.ui.ActionRow(stringResource(R.string.code_promo_google_play), Icons.Outlined.ConfirmationNumber, Modifier.testTag("redeemCode")) { context.startActivity(Intent(Intent.ACTION_VIEW, store.redeemUri())) }
            restoreMessage?.let { Text(it, Modifier.padding(horizontal = 16.dp, vertical = 10.dp).testTag("restoreMessage"), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted) }
        }
    }
}
