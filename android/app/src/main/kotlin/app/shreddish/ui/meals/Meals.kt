package app.shreddish.ui.meals

import androidx.compose.ui.platform.LocalDensity
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.NutritionTargets
import app.shreddish.data.DayWithMeals
import app.shreddish.data.FreeExtraEntity
import app.shreddish.data.PlanStore
import app.shreddish.data.PlanWithDays
import app.shreddish.data.key
import app.shreddish.ui.Format
import app.shreddish.ui.LocalBottomInset
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.Text
import app.shreddish.ui.journal.HydrationCard
import app.shreddish.ui.journal.HydrationSheet
import app.shreddish.ui.journal.HydrationUi
import app.shreddish.ui.journal.JournalActions
import app.shreddish.ui.market.*
import app.shreddish.ui.meal.UndoReplacementCard
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberTabScrollState
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import app.shreddish.ui.week.DayExtras
import app.shreddish.ui.week.ReplaceMealSheet
import app.shreddish.ui.week.WeekActions
import java.time.LocalDate

/** Jour choisi dans l'onglet Repas, et avec lui la semaine affichée ; `null` : aujourd'hui. */
class MealsState(dayKey: Int? = null) {
    var dayKey by mutableStateOf(dayKey)

    fun showToday() { dayKey = null }

    /** Semaine : aujourd'hui si elle le contient, sinon son jour le plus proche (dernier si passée, premier si à venir). */
    fun showWeek(plan: PlanWithDays, today: LocalDate) {
        dayKey = when {
            plan.contains(today) -> null
            plan.plan.startDay.isAfter(today) -> plan.plan.startDayKey
            else -> plan.days.maxOfOrNull { it.day.dayKey }
        }
    }

    companion object {
        val Saver = listSaver<MealsState, Any?>(save = { listOf(it.dayKey) }, restore = { MealsState(it[0] as Int?) })
    }
}

/** Nouveau jour : retour à aujourd'hui, choix d'un autre jour ou d'une autre semaine oublié. */
@Composable
fun rememberMealsState(today: LocalDate): MealsState = rememberSaveable(today, saver = MealsState.Saver) { MealsState() }

/** Feuille ouverte de l'onglet : options de la semaine, suppression, alertes, eau, écarts, part mangée. */
private enum class MealsSheet { OPTIONS, DELETE, ALERTS, WATER, EXTRAS, PART }

/**
 * Onglet Repas (2026-12-27, FR-018f ; refonte spec 035 ; `MealsView` iOS) : jours de la semaine, assiette du jour à faire
 * tourner, repas à cocher, eau, écarts, chiffres de la semaine. 7 jours en arrière au plus, aujourd'hui même sans planning
 * (FR-018c, FR-018e), lecture seule avant. `plans` : tous les plannings ; `targets` : cibles d'un jour sans planning.
 */
@Composable
fun MealsScreen(
    plans: List<PlanWithDays>, freeExtras: List<FreeExtraEntity>, today: LocalDate, targets: NutritionTargets?, hydration: HydrationUi?,
    hasKey: Boolean, busy: Boolean, warning: String?, actions: WeekActions, journal: JournalActions, state: MealsState = rememberMealsState(today),
    extras: DayExtras = DayExtras(), offline: Boolean = false,
    /** Astuce d'économie du jour (spec 027, FR-2716). */
    tip: @Composable () -> Unit = {},
) {
    val active = plans.filter { it.plan.isCurrent }.sortedBy { it.plan.startDayKey }
    val weeks = remember(plans) { PlanStore.browsableWeeks(active, plans.filter { !it.plan.isCurrent }) }
    val days = remember(plans, freeExtras, today) { PlanStore.journalDays(plans, freeExtras, today) }
    // Jour par défaut : aujourd'hui, sinon le premier jour à venir (spec 006), sinon le dernier jour passé.
    val selected: Pair<DayWithMeals, PlanWithDays?>? = days.firstOrNull { it.first.day.dayKey == state.dayKey }
        // Jour d'une semaine plus ancienne : lecture seule.
        ?: weeks.firstNotNullOfOrNull { week -> week.days.firstOrNull { it.day.dayKey == state.dayKey }?.let { it to week } }
        ?: days.firstOrNull { !it.first.day.day.isBefore(today) } ?: days.lastOrNull()
    val shown = selected?.let { PlanStore.weekOf(it.first.day.day, weeks) }
    val strip = shown?.let { PlanStore.stripDays(it, weeks, days) } ?: days

    // Semaine choisie : aujourd'hui si elle le montre (jour libre après la dernière semaine compris).
    fun select(plan: PlanWithDays) {
        if (PlanStore.stripDays(plan, weeks, days).any { it.first.day.day == today }) state.dayKey = null else state.showWeek(plan, today)
    }
    // Planning à montrer, sauf si le jour choisi en fait déjà partie.
    fun show(plan: PlanWithDays) {
        if (plan.days.none { it.day.dayKey == (state.dayKey ?: today.key) }) state.showWeek(plan, today)
    }
    // Planning visé par une alerte (budget, allergène, jour hors cible) : affiché avec son avertissement, dès qu'il est lu.
    val warned = extras.alertPlanId?.takeIf { id -> active.any { it.plan.id == id } }
    LaunchedEffect(warned) { active.firstOrNull { it.plan.id == warned }?.let(::show) }
    // Rien de prévu aujourd'hui : la semaine créée est montrée, plutôt qu'un jour vide.
    val activeIds = active.map { it.plan.id }
    var knownIds by rememberSaveable { mutableStateOf(ArrayList(activeIds)) }
    LaunchedEffect(activeIds) {
        val created = active.firstOrNull { it.plan.id !in knownIds }
        if (created != null && state.dayKey == null && active.none { it.contains(today) }) show(created)
        knownIds = ArrayList(activeIds)
    }

    val logger = rememberDayLogger(journal)
    val alerts = rememberMealsAlerts(selected?.second, warning, busy, actions, extras)
    // Feuille et repas visés gardés à la rotation. Suite d'une feuille : lancée une fois refermée, une seule à la fois.
    var sheet by rememberSaveable { mutableStateOf<MealsSheet?>(null) }
    var partId by rememberSaveable { mutableStateOf<Long?>(null) }
    var toReplaceId by rememberSaveable { mutableStateOf<Long?>(null) }
    var after by remember { mutableStateOf<(() -> Unit)?>(null) }

    // « Planifier la suite » : seulement sous le dernier planning actif, s'il n'est pas terminé.
    val planNext: (() -> Unit)? = shown?.takeIf { hasKey && !busy && it.plan.id == active.lastOrNull()?.plan?.id && !it.endDay.isBefore(today) }
        ?.let { plan -> { actions.plan(plan.endDay.plusDays(1)) } }
    val served = selected?.first?.let { logger.see(it); logger.servedMeal(it, today) }
    val tint = served?.let { Theme.palette.of(it.type) } ?: Theme.palette.budget

    val title: @Composable (LocalDate) -> Unit = { day ->
        RootTitle(Format.capitalizedFirst(Format.weekdayLong(day)), size = 27) {
            RoundButton(stringResource(R.string.options), "dots", Modifier.testTag("weekMenu"), RoundKind.CLEAR) { sheet = MealsSheet.OPTIONS }
        }
    }
    if (selected == null) EmptyMeals(title, today, active.isEmpty(), hasKey, busy, offline, alerts, hydration, { sheet = MealsSheet.ALERTS }, { sheet = MealsSheet.WATER }) { actions.plan(today) }
    else {
        val (day, plan) = selected
        val access = DayAccess(logs = days.any { it.first.day.dayKey == day.day.dayKey }, isEditable = plan?.plan?.isCurrent == true && !day.day.day.isBefore(today))
        val dayTargets = if (plan != null) plan.plan.targets else targets
        // Balayage horizontal sous le titre : semaine précédente (vers la droite) ou suivante (vers la gauche).
        val index = weeks.indexOfFirst { it.plan.id == shown?.plan?.id }
        val swipe = Modifier.pointerInput(shown?.plan?.id, weeks.size) {
            var dx = 0f
            detectHorizontalDragGestures(onDragStart = { dx = 0f }, onDragEnd = {
                val target = if (dx < 0) index + 1 else index - 1
                if (kotlin.math.abs(dx) > 80 * density && index >= 0 && target in weeks.indices) select(weeks[target])
            }) { _, amount -> dx += amount }
        }
        val header: @Composable ColumnScope.() -> Unit = {
            Column(Modifier.fillMaxWidth().then(swipe).padding(bottom = 12.dp), Arrangement.spacedBy(6.dp)) {
                title(day.day.day)
                if (shown != null) WeekNavigator(weeks, shown, today, tint, planNext, select = ::select)
                JournalDayStrip(strip.map { it.first }, day.day.dayKey, today) { state.dayKey = it }
                if (offline) OfflinePill(Modifier.padding(top = 2.dp))
                AlertPill(alerts) { sheet = MealsSheet.ALERTS }
            }
        }
        val plate: @Composable (Dp) -> Unit = { side ->
            Box(Modifier.fillMaxWidth().padding(bottom = 12.dp), contentAlignment = Alignment.Center) { key(day.day.dayKey) { DayPlate(day, logger, today, dayTargets, side = side) } }
        }
        val card: @Composable (Boolean) -> Unit = { points ->
            served?.let { meal ->
                ServedMealCard(day, meal, logger, access, extras.allergies, isNext = day.day.day == today && meal.status == app.shreddish.core.MealStatus.PLANNED, points = points,
                    open = actions.openMeal, replace = { toReplaceId = meal.id }) { partId = meal.id; sheet = MealsSheet.PART }
            }
            extras.undoable?.takeIf { u -> u.dayId == day.day.id && day.meals.any { it.id == u.replacementId } }?.let { UndoReplacementCard(it.previous.name, actions.undo, actions.dismissUndo) }
        }
        val details: @Composable ColumnScope.() -> Unit = {
            if (active.none { !it.endDay.isBefore(today) }) PlanPrompt(hasKey, busy) { actions.plan(today) }
            plan?.plan?.prepSessions?.filter { it.dayOffset == day.day.offset }?.forEach { session ->
                PrepRow(plan, session, day.day.day == today) { actions.openPrep(plan.plan.id, session.index) }
            }
            if (day.meals.isNotEmpty()) DayMenu(
                day, logger, today, access, extras.allergies, Format.cost(day.plannedCostEur * extras.portions), busy, served?.id, actions.openMeal, { toReplaceId = it },
            ) { actions.regenerateDay(day.day.id) }
            if (access.logs) {
                val add = { journal.addExtra(day.day.id) }
                val open = { sheet = MealsSheet.EXTRAS }
                // Eau et écarts côte à côte jusqu'à aujourd'hui ; un jour à venir, l'écart prévu seul.
                if (hydration == null || day.day.day.isAfter(today)) ExtrasCard(day, today, false, add, open)
                else EvenRow {
                    HydrationCard(day.day.day, today, hydration) { sheet = MealsSheet.WATER }
                    ExtrasCard(day, today, true, add, open)
                }
            }
            // Sous le jour : chiffres de la semaine, « Planifier la suite », astuce d'économie.
            if (shown != null) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    WeekCard(shown, actions)
                    planNext?.let {
                        MarketButton(stringResource(R.string.planifier_la_suite), Modifier.testTag("planNextWeek"), icon = "cal", detail = stringResource(R.string.des_le, Format.weekdayLong(shown.endDay.plusDays(1))), onClick = it)
                    }
                }
                if (shown.plan.isCurrent) tip()
            }
        }
        val scroll = rememberTabScrollState()
        val built by rememberBuilt(scroll)
        if (isWide()) SplitMeals(tint.soft, header = { header(); plate(360.dp); DayMacros(day, dayTargets, today, Modifier.padding(top = 14.dp)) }) { card(false); details() }
        else RootPage(tint, overlap = 178.dp, scroll = scroll, header = header) {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                plate(300.dp)
                card(true)
                DayMacros(day, dayTargets, today, Modifier.padding(top = 2.dp))
            }
            if (built > 0) details()
        }
    }

    ReplaceMealSheet(toReplaceId?.let { id -> active.flatMap { it.days }.flatMap { it.meals }.firstOrNull { it.id == id } }, actions) { toReplaceId = null }
    sheet?.let { open ->
        val dismiss = { sheet = null; after?.let { next -> after = null; next() }; Unit }
        if (open == MealsSheet.DELETE) ConfirmSheet(
            Glyph.Food("panier"), stringResource(R.string.supprimer_ce_planning_dcc8), stringResource(R.string.repas_courses_et_journal_de_ces_jours), dismiss,
            confirm = stringResource(R.string.supprimer_le_planning), kind = ButtonKind.Danger, tag = "confirmDeletePlan",
        ) { shown?.let { week -> after = { state.showToday(); actions.delete(week.plan.id) } } }
        else MarketSheet(dismiss) {
            val close = LocalSheetClose.current ?: dismiss
            val then: (() -> Unit) -> Unit = { next -> after = next; close() }
            val day = selected?.first
            when (open) {
                MealsSheet.OPTIONS -> {
                    // Bilan de la semaine du jour affiché, finie comprise.
                    val summary = selected?.second ?: shown
                    WeekOptionsSheet(shown, summary, active.isNotEmpty(), hasKey && !busy, plans.size) { option ->
                        then {
                            when (option) {
                                WeekOption.SUMMARY -> summary?.let { journal.summary(it.plan.id) }
                                WeekOption.PLAN -> actions.plan(today)
                                WeekOption.SHARE -> shown?.let(actions.share)
                                WeekOption.HISTORY -> actions.history()
                                WeekOption.DELETE -> sheet = MealsSheet.DELETE
                            }
                        }
                    }
                }
                MealsSheet.ALERTS -> AlertsSheet(alerts, busy, actions, extras)
                MealsSheet.WATER -> hydration?.let { HydrationSheet(day?.day?.day ?: today, today, it) }
                MealsSheet.EXTRAS -> day?.let { ExtrasSheet(it, { extra -> journal.deleteExtra(extra.id) }) { then { journal.addExtra(it.day.id) } } }
                MealsSheet.PART -> day?.meals?.firstOrNull { it.id == partId }?.let { meal ->
                    val editable = selected.second?.plan?.isCurrent == true && !day.day.day.isBefore(today)
                    PartSheet(meal, { status, fraction -> logger.set(day, meal, status, fraction) }, if (editable) ({ then { toReplaceId = meal.id } }) else null)
                }
                MealsSheet.DELETE -> Unit
            }
        }
    }
}

/** Grande fenêtre : assiette à gauche, repas et suivi à droite (spec 021 FR-2117). */
@Composable
private fun SplitMeals(field: androidx.compose.ui.graphics.Color, header: @Composable ColumnScope.() -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val soft = animateColorAsState(field, tween(if (reduceMotion()) 0 else 500), label = "field")
    val dock = LocalDock.current
    val inset = LocalBottomInset.current
    val density = LocalDensity.current
    val bottom: (Dp) -> PagePadding = { top -> PagePadding(top) { 28.dp + pageInset(dock, inset, density) } }
    Row(Modifier.fillMaxSize().background(Theme.palette.paper)) {
        Column(Modifier.weight(1f).fillMaxHeight().drawBehind { drawRect(soft.value, Offset(-RailWidth.toPx(), 0f), Size(size.width + RailWidth.toPx(), size.height)) }.verticalScroll(rememberTabScrollState()).statusBarsPadding().marketColumn(560.dp).padding(bottom(0.dp)), Arrangement.spacedBy(16.dp), content = header)
        Column(Modifier.weight(1f).fillMaxHeight().verticalScroll(rememberTabScrollState()).statusBarsPadding().marketColumn(560.dp).padding(bottom(24.dp)), Arrangement.spacedBy(28.dp), content = content)
    }
}

/** Invitation à planifier, ou service indisponible. */
@Composable
private fun planMessage(hasKey: Boolean, noPlan: Boolean) = when {
    !hasKey -> stringResource(R.string.service_ia_momentanement_indisponible_reessaie_dans_un)
    noPlan -> stringResource(R.string.t_7_jours_de_repas_simples_cales_sur)
    else -> stringResource(R.string.plus_aucun_repas_prevu_a_partir_d)
}

/** Semaine terminée : planifier la suite, au-dessus du jour libre. */
@Composable
private fun PlanPrompt(hasKey: Boolean, busy: Boolean, plan: () -> Unit) = MarketCard(spacing = 14.dp) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(stringResource(R.string.ta_semaine_est_terminee), Modifier.semantics { heading() }, style = Type.display(22), color = Theme.palette.ink)
        Text(planMessage(hasKey, false), if (hasKey) Modifier else Modifier.testTag("aiUnavailable"), style = Type.sub(), color = Theme.palette.muted)
    }
    if (hasKey) MarketButton(stringResource(R.string.planifier_la_suite), Modifier.testTag("generateWeek"), icon = "cal", enabled = !busy, onClick = plan)
}

/** Jamais de planning : assiette vide, invitation à planifier ; l'eau se suit quand même (spec 034). */
@Composable
private fun EmptyMeals(
    title: @Composable (LocalDate) -> Unit, today: LocalDate, noPlan: Boolean, hasKey: Boolean, busy: Boolean, offline: Boolean, alerts: List<MealsAlert>, hydration: HydrationUi?,
    openAlerts: () -> Unit, openWater: () -> Unit, plan: () -> Unit,
) = RootPage(Theme.palette.budget, spacing = 20.dp, header = {
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
        title(today)
        if (offline) OfflinePill()
        // Action remise à plus tard (hors ligne) : dite aussi sans planning à l'écran.
        AlertPill(alerts, openAlerts)
        StillPlate(emptyList(), 270.dp, Modifier.padding(top = 10.dp, bottom = 34.dp).bob())
    }
}) {
    Column(Modifier.fillMaxWidth().padding(top = 10.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        Text(if (noPlan) stringResource(R.string.pas_de_planning) else stringResource(R.string.ta_semaine_est_terminee), Modifier.semantics { heading() }, style = Type.display(34), color = Theme.palette.ink, textAlign = TextAlign.Center)
        Text(planMessage(hasKey, noPlan), if (hasKey) Modifier else Modifier.testTag("aiUnavailable"), style = Type.body(), color = Theme.palette.muted, textAlign = TextAlign.Center)
    }
    if (hasKey) MarketButton(stringResource(R.string.planifier_une_semaine), Modifier.testTag("generateWeek"), icon = "cal", enabled = !busy, onClick = plan)
    if (hydration != null) HydrationCard(today, today, hydration, open = openWater)
}
