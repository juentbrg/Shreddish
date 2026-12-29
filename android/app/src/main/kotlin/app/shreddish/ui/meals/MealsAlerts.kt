package app.shreddish.ui.meals

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.BudgetStanding
import app.shreddish.data.BudgetNoticeStore
import app.shreddish.data.MealEntity
import app.shreddish.data.PlanWithDays
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.market.*
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import app.shreddish.ui.week.BudgetNoticeText
import app.shreddish.ui.week.DayExtras
import app.shreddish.ui.week.WeekActions

/** Message à regarder dans l'onglet Repas (`MealsAlert` iOS) : dernière action, budget, aliments bannis, cible ajustée. */
sealed interface MealsAlert {
    val text: String

    data class Warning(override val text: String) : MealsAlert
    data class Budget(val standing: BudgetStanding, val planId: String, override val text: String) : MealsAlert
    data class Banned(val meals: List<MealEntity>, override val text: String) : MealsAlert
    data class Calibration(override val text: String) : MealsAlert

    /** Simple information, au ton neutre (2026-12-15) : le tomate est réservé aux alertes. */
    val isInfo get() = this is Calibration || this is Budget && !standing.isAlert
}

/** Alertes d'un planning ; `plan` null : jour sans planning (alertes générales seulement). */
@Composable
fun rememberMealsAlerts(plan: PlanWithDays?, warning: String?, busy: Boolean, actions: WeekActions, extras: DayExtras): List<MealsAlert> {
    val current = plan?.plan?.isCurrent != false
    // Bandeau effacé : recalculé (réglage de l'appareil).
    val revision by BudgetNoticeStore.revision.collectAsState()
    // Budget : d'après les courses du foyer, jamais dans l'avertissement de la dernière action.
    val notice by produceState<Pair<String, BudgetNoticeText>?>(null, plan, busy, revision) { value = plan?.let { p -> actions.budgetNotice(p)?.let { p.plan.id to it } } }
    // Relu à chaque changement des plannings, des aliments bannis ou de fin d'un remplacement.
    val banned by produceState(emptyList<MealEntity>(), plan, busy, extras.excludedFoods) { value = actions.bannedMeals() }
    return buildList {
        if (current && warning != null && (extras.warningPlanId == null || extras.warningPlanId == plan?.plan?.id)) add(MealsAlert.Warning(warning))
        notice?.takeIf { it.first == plan?.plan?.id }?.let { (id, n) -> add(MealsAlert.Budget(n.standing, id, n.text)) }
        if (current && banned.isNotEmpty()) add(MealsAlert.Banned(banned,
            if (banned.size == 1) stringResource(R.string.t_1_repas_a_venir_contient_un_aliment) else pluralStringResource(R.plurals.repas_a_venir_contiennent_un_aliment_banni, banned.size, banned.size)))
        // Ajustement auto des cibles (spec 002, US2) : vu à l'ouverture, pas seulement dans Suivi.
        if (current) extras.calibrationMessage?.let { add(MealsAlert.Calibration(it)) }
    }
}

/** Pastille d'alerte sous les jours : premier message, nombre des autres, « Voir ». */
@Composable
fun AlertPill(alerts: List<MealsAlert>, open: () -> Unit) {
    val first = alerts.firstOrNull() ?: return
    val p = Theme.palette
    val color = if (first.isInfo) p.ink else p.tomatoInk
    Row(
        Modifier.fillMaxWidth().tap(pressed = 0.98f, onClick = open).testTag("openAlerts").background(p.card, RoundedCornerShape(24.dp)).heightIn(min = 48.dp).padding(start = 14.dp, end = 8.dp, top = 7.dp, bottom = 7.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Ico(if (first.isInfo) "info" else "alert", 20.dp, tint = color)
        Text(first.text, Modifier.weight(1f), style = Type.sub(FontWeight.SemiBold), color = color, maxLines = 2, overflow = TextOverflow.Ellipsis)
        Box(Modifier.background(if (first.isInfo) p.well else p.tomatoSoft, CircleShape).heightIn(min = 32.dp).padding(horizontal = 13.dp), contentAlignment = Alignment.Center) {
            Text(if (alerts.size > 1) stringResource(R.string.voir_les, alerts.size) else stringResource(R.string.voir), style = Type.note(FontWeight.Bold), color = color, maxLines = 1)
        }
    }
}

/** Bandeau hors ligne : ce qui reste utilisable. */
@Composable
fun OfflinePill(modifier: Modifier = Modifier) = Row(
    modifier.fillMaxWidth().background(Theme.palette.ink, RoundedCornerShape(24.dp)).heightIn(min = 48.dp).padding(horizontal = 16.dp, vertical = 8.dp).semantics(mergeDescendants = true) {}.testTag("offlineBanner"),
    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
) {
    Ico("wifi", 20.dp, tint = Theme.palette.paper)
    Text(stringResource(R.string.hors_ligne_planning_journal_et_courses_restent), style = Type.note(FontWeight.SemiBold), color = Theme.palette.paper)
}

/** « À regarder » : chaque message, son action, sa croix. */
@Composable
fun AlertsSheet(alerts: List<MealsAlert>, busy: Boolean, actions: WeekActions, extras: DayExtras) {
    val close = LocalSheetClose.current ?: {}
    LaunchedEffect(alerts.isEmpty()) { if (alerts.isEmpty()) close() }
    SheetPage(stringResource(R.string.a_regarder)) {
        alerts.forEach { alert ->
            when (alert) {
                is MealsAlert.Warning -> NoticeCard(alert.text, Modifier.testTag("warningBanner"), icon = "alert", dismiss = extras.dismissWarning)
                is MealsAlert.Budget -> {
                    val hide = { BudgetNoticeStore.notice.dismiss(alert.standing, alert.planId) }
                    if (alert.standing.isAlert) NoticeCard(alert.text, Modifier.testTag("budgetAlert"), art = "ticket", dismiss = hide) {
                        MarketButton(stringResource(R.string.reduire_le_cout), Modifier.testTag("reduceCost"), icon = "swap", enabled = !busy) { close(); actions.reduceCost(alert.planId) }
                    } else NoticeCard(alert.text, Modifier.testTag("budgetInfoBanner"), tint = Theme.palette.fat, art = "ticket", dismiss = hide)
                }
                is MealsAlert.Banned -> NoticeCard(alert.text, tint = Theme.palette.budget, icon = "ban") {
                    MarketButton(
                        if (alert.meals.size == 1) stringResource(R.string.remplacer_ce_repas) else stringResource(R.string.remplacer_les_repas, alert.meals.size), Modifier.testTag("replaceBannedMeals"),
                        kind = ButtonKind.Tinted(Theme.palette.budget), enabled = !busy,
                    ) { close(); actions.replaceAll(alert.meals.map { it.id }) }
                }
                is MealsAlert.Calibration -> NoticeCard(alert.text, Modifier.testTag("weekCalibrationMessage"), tint = Theme.palette.leaf, art = "balance", dismiss = extras.dismissCalibration)
            }
        }
    }
}
