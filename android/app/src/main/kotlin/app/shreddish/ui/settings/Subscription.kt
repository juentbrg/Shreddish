package app.shreddish.ui.settings

import androidx.compose.material.icons.outlined.Refresh
import androidx.compose.material.icons.outlined.ConfirmationNumber
import android.content.Intent
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.AutoAwesome
import androidx.compose.material.icons.outlined.CheckCircle
import androidx.compose.material.icons.outlined.Groups
import androidx.compose.material.icons.outlined.RadioButtonUnchecked
import androidx.compose.material.icons.outlined.Restaurant
import androidx.compose.material.icons.outlined.ShoppingCart
import androidx.compose.material.icons.outlined.TrendingDown
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.shreddish.R
import kotlinx.coroutines.launch
import app.shreddish.billing.Plan
import app.shreddish.billing.SubscriptionStore
import app.shreddish.ui.ChevronRow
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.PageHero
import app.shreddish.ui.PillButton
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.theme.Theme

/**
 * Abonnement (spec 017, FR-1715 ; `PaywallView` iOS) : avantages, deux formules, essai de 7 jours si le compte Google y a
 * encore droit, restauration, code, liens conditions et confidentialité.
 */
@Composable
fun PaywallScreen(store: SubscriptionStore, openLegal: (Boolean) -> Unit, close: () -> Unit, openInvite: (() -> Unit)? = null) {
    val context = LocalContext.current
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val plans by store.plans.collectAsState()
    val active by store.active.collectAsState()
    val error by store.purchaseError.collectAsState()
    var selected by remember { mutableStateOf(app.shreddish.billing.YEARLY) }
    LaunchedEffect(Unit) { store.load() }
    LaunchedEffect(active) { if (active != null) close() }
    val trial = store.isEligibleForTrial
    PushedScreen("", close) {
        // « Plus tard » en haut à gauche, comme la feuille iOS.
        app.shreddish.ui.ToolbarTextButton(onClick = app.shreddish.ui.LocalSheetClose.current ?: close, modifier = Modifier.padding(top = 0.dp)) { Text(stringResource(R.string.plus_tard), color = Theme.palette.ink) }
        Text(stringResource(R.string.continue_avec_shreddish), style = MaterialTheme.typography.headlineMedium, color = Theme.palette.ink)
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Benefit(Icons.Outlined.Restaurant, stringResource(R.string.une_semaine_de_menus_cales_sur_tes))
            Benefit(Icons.Outlined.ShoppingCart, stringResource(R.string.courses_au_prix_reel_paquets_entiers_sans))
            Benefit(Icons.Outlined.Groups, stringResource(R.string.tout_le_foyer_avec_un_seul_abonnement))
            @Suppress("DEPRECATION") Benefit(Icons.Outlined.TrendingDown, stringResource(R.string.calibration_sur_tes_pesees_suivi_de_tes))
        }
        when {
            plans == null -> CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally), color = Theme.palette.accent)
            plans!!.isEmpty() -> Text(stringResource(R.string.android_plans_unavailable), color = Theme.palette.muted, modifier = Modifier.testTag("plansUnavailable"))
            else -> plans!!.forEach { PlanCard(it, selected == it.id, plans!!) { selected = it.id } }
        }
        PillButton(
            stringResource(if (trial) R.string.essayer_7_jours_gratuitement else R.string.s_abonner), Modifier.testTag("startTrial"),
            enabled = !plans.isNullOrEmpty(),
        ) {
            val plan = plans?.firstOrNull { it.id == selected } ?: return@PillButton
            (context as? android.app.Activity)?.let { store.purchase(it, plan) }
        }
        error?.let { Text(it, color = Theme.palette.tomato, style = MaterialTheme.typography.bodySmall) }
        Text(stringResource(if (trial) R.string.android_paywall_trial_note else R.string.android_paywall_note), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        // Mode serveur (spec 031) : accès offert par un code d'invitation.
        openInvite?.let { open ->
            TextButton(onClick = open, modifier = Modifier.align(Alignment.CenterHorizontally).testTag("openInvite")) {
                Text(stringResource(R.string.j_ai_un_code_d_invitation), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.accent)
            }
        }
        Row {
            TextButton(onClick = { scope.launch { store.refresh() } }) { Text(stringResource(R.string.restaurer_mes_achats), style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink) }
            androidx.compose.foundation.layout.Spacer(Modifier.weight(1f))
            TextButton(onClick = { context.startActivity(Intent(Intent.ACTION_VIEW, store.redeemUri())) }, modifier = Modifier.testTag("redeemCode")) {
                Text(stringResource(R.string.j_ai_un_code), style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
            }
        }
        Row(Modifier.testTag("paywallLegal")) {
            TextButton(onClick = { openLegal(false) }) { Text(stringResource(R.string.conditions_d_utilisation), style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink) }
            androidx.compose.foundation.layout.Spacer(Modifier.weight(1f))
            TextButton(onClick = { openLegal(true) }) { Text(stringResource(R.string.confidentialite), style = MaterialTheme.typography.bodySmall, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink) }
        }
    }
}

@Composable
private fun Benefit(icon: androidx.compose.ui.graphics.vector.ImageVector, text: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, null, tint = Theme.palette.ink)
        Text(text, style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink)
    }
}

@Composable
private fun PlanCard(plan: Plan, selected: Boolean, plans: List<Plan>, select: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp))
            .border(BorderStroke(2.dp, if (selected) Theme.palette.accent else androidx.compose.ui.graphics.Color.Transparent), RoundedCornerShape(20.dp))
            .clickable(onClick = select).padding(16.dp).testTag("plan-${plan.id}"),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Column(Modifier.weight(1f)) {
            Text(plan.name, style = MaterialTheme.typography.titleMedium, color = Theme.palette.ink)
            Text(
                stringResource(
                    when {
                        plan.isYearly && plan.hasTrial -> R.string.par_an_7_jours_offerts
                        plan.hasTrial -> R.string.par_mois_7_jours_offerts
                        plan.isYearly -> R.string.par_an
                        else -> R.string.par_mois
                    },
                    plan.price,
                ),
                style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted,
            )
        }
        if (plan.isYearly) savings(plans)?.let {
            Text("−$it %", style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink,
                modifier = Modifier.background(Theme.palette.wheat, RoundedCornerShape(50)).padding(6.dp))
        }
        Icon(if (selected) Icons.Outlined.CheckCircle else Icons.Outlined.RadioButtonUnchecked, null, tint = if (selected) Theme.palette.accent else Theme.palette.muted)
    }
}

/** Réduction de l'annuel face à douze mois du mensuel, en pourcentage entier ; null si non significative. */
private fun savings(plans: List<Plan>): Int? {
    fun micros(plan: Plan?) = plan?.details?.subscriptionOfferDetails?.firstOrNull { it.offerToken == plan.offerToken }
        ?.pricingPhases?.pricingPhaseList?.lastOrNull()?.priceAmountMicros
    val yearly = micros(plans.firstOrNull { it.isYearly }) ?: return null
    val monthly = micros(plans.firstOrNull { !it.isYearly }) ?: return null
    if (monthly <= 0) return null
    val percent = ((1 - yearly.toDouble() / (monthly * 12.0)) * 100).toInt()
    return percent.takeIf { it >= 5 }
}

/** Réglages → Abonnement (`SubscriptionSettingsView`) : formule en cours, gestion Google Play, ou écran d'achat. */
@Composable
fun SubscriptionScreen(store: SubscriptionStore, openPaywall: () -> Unit, back: () -> Unit) {
    val context = LocalContext.current
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    val active by store.active.collectAsState()
    LaunchedEffect(Unit) { store.load() }
    PushedScreen(stringResource(R.string.abonnement), back) {
        PageHero(
            Icons.Outlined.AutoAwesome, Theme.palette.wheatInk,
            stringResource(if (active != null) R.string.abonnement_actif else R.string.shreddish_complet),
            stringResource(R.string.menus_de_la_semaine_recettes_courses_au),
        )
        val current = active
        if (current != null) {
            FormSection(stringResource(R.string.abonnement_actif), if (!current.willRenew) stringResource(R.string.resilie_acces_complet_jusqu_a_la_date) else null) {
                FormRow(stringResource(R.string.formule), Modifier.testTag("activeSubscription")) {
                    Text(stringResource(if (current.isYearly) R.string.annuelle else R.string.mensuelle), color = Theme.palette.muted)
                }
            }
            FormSection {
                ChevronRow(stringResource(R.string.gerer_mon_abonnement), Modifier.testTag("manageSubscription")) {
                    context.startActivity(Intent(Intent.ACTION_VIEW, store.manageUri()))
                }
            }
        } else {
            FormSection(footer = stringResource(R.string.un_abonnement_couvre_tout_le_foyer)) {
                app.shreddish.ui.ActionRow(stringResource(if (store.isEligibleForTrial) R.string.essayer_7_jours_gratuitement else R.string.s_abonner), Icons.Outlined.AutoAwesome, Modifier.testTag("openPaywall"), onClick = openPaywall)
            }
        }
        FormSection {
            app.shreddish.ui.ActionRow(stringResource(R.string.j_ai_un_code), Icons.Outlined.ConfirmationNumber, Modifier.testTag("redeemCode")) { context.startActivity(Intent(Intent.ACTION_VIEW, store.redeemUri())) }
            RowDivider()
            app.shreddish.ui.ActionRow(stringResource(R.string.restaurer_mes_achats), Icons.Outlined.Refresh) { scope.launch { store.refresh() } }
        }
    }
}
