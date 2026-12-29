package app.shreddish.ui.meals

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.MealStatus
import app.shreddish.core.PrepSessionDTO
import app.shreddish.data.DayWithMeals
import app.shreddish.data.PlanHackStore
import app.shreddish.data.PlanWithDays
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.market.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.shopping.BudgetBar
import app.shreddish.ui.shopping.BudgetStatusText
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import app.shreddish.ui.week.WeekActions
import app.shreddish.ui.week.WeekBudget
import java.time.LocalDate
import java.time.temporal.ChronoUnit

/** Statut d'une semaine : « Semaine en cours », « à venir », « passée ». */
@Composable
fun weekStatus(plan: PlanWithDays, today: LocalDate) =
    if (plan.contains(today)) stringResource(R.string.semaine_en_cours) else if (plan.plan.startDay.isAfter(today)) stringResource(R.string.semaine_a_venir) else stringResource(R.string.semaine_passee)

/** Semaine affichée : précédente, dates, suivante ou « + » au bout de la dernière (`planNext`). */
@Composable
fun WeekNavigator(weeks: List<PlanWithDays>, selected: PlanWithDays, today: LocalDate, tint: Tint, planNext: (() -> Unit)?, modifier: Modifier = Modifier, select: (PlanWithDays) -> Unit) {
    val index = weeks.indexOfFirst { it.plan.id == selected.plan.id }.coerceAtLeast(0)
    @Composable fun arrow(icon: String, label: String, tag: String, target: Int) {
        val enabled = target in weeks.indices
        RoundButton(label, icon, Modifier.testTag(tag), RoundKind.CLEAR, tint = if (enabled) Theme.palette.ink else Theme.palette.muted, enabled = enabled) { select(weeks[target]) }
    }
    Row(modifier.fillMaxWidth().heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        arrow("left", stringResource(R.string.semaine_precedente), "previousWeek", index - 1)
        Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(weekStatus(selected, today), Modifier.testTag("weekStatus"), style = Type.sub(FontWeight.Bold), color = Theme.palette.ink, textAlign = TextAlign.Center)
            Text(Format.shortRange(selected.plan.startDay, selected.endDay), style = Type.note(), color = tint.ink, textAlign = TextAlign.Center)
        }
        if (index == weeks.lastIndex && planNext != null) {
            Box(Modifier.size(44.dp).tap(label = stringResource(R.string.planifier_la_semaine_suivante), onClick = planNext).testTag("navPlanNext"), contentAlignment = Alignment.Center) {
                Box(Modifier.size(36.dp).background(tint.ink, CircleShape), contentAlignment = Alignment.Center) { CapFont(1.2f) { Ico("plus", 20.dp, tint = tint.soft) } }
            }
        } else arrow("right", stringResource(R.string.semaine_suivante), "nextWeek", index + 1)
    }
}

/**
 * Jours de la semaine : anneau vert rempli par les repas mangés ; 7 cases visibles, défilement au-delà ; étiquettes relatives à
 * aujourd'hui (`journal-day-0`, `journal-day--1`…).
 */
@Composable
fun JournalDayStrip(days: List<DayWithMeals>, selected: Int?, today: LocalDate, modifier: Modifier = Modifier, select: (Int) -> Unit) = CapFont(1.3f) {
    BoxWithConstraints(modifier.fillMaxWidth()) {
        val spacing = 4.dp
        // Pixels entiers, arrondis vers le bas : sept cases tiennent sans rogner la dernière.
        val width = with(LocalDensity.current) { ((constraints.maxWidth - spacing.roundToPx() * 6) / 7).toDp() }
        val cell: @Composable (DayWithMeals, Modifier) -> Unit = { day, size ->
            val date = day.day.day
            DayCell(date, dayProgress(day), day.day.dayKey == selected, date == today, size.testTag("journal-day-${ChronoUnit.DAYS.between(today, date)}")) { select(day.day.dayKey) }
        }
        if (days.size <= 7) Row(horizontalArrangement = Arrangement.spacedBy(spacing)) { days.forEach { cell(it, Modifier.weight(1f)) } }
        else {
            val state = rememberLazyListState()
            val index = days.indexOfFirst { it.day.dayKey == selected }
            LaunchedEffect(index, days.size) { if (index >= 0) state.animateScrollToItem((index - 3).coerceIn(0, days.size - 7)) }
            LazyRow(state = state, horizontalArrangement = Arrangement.spacedBy(spacing)) { items(days.size, key = { days[it].day.dayKey }) { cell(days[it], Modifier.width(width)) } }
        }
    }
}

/** Part des repas du jour mangés, 0 à 1. */
fun dayProgress(day: DayWithMeals): Double =
    if (day.meals.isEmpty()) 0.0 else day.meals.sumOf { if (it.status == MealStatus.EATEN) it.eatenFraction ?: 1.0 else 0.0 } / day.meals.size

/** Case d'un jour : jour court, numéro dans son anneau ; encre foncée une fois choisie. */
@Composable
fun DayCell(day: LocalDate, progress: Double, isSelected: Boolean, isToday: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val p = Theme.palette
    val view = rememberHapticView()
    val color = if (isSelected) p.paper else p.ink
    val interaction = remember { MutableInteractionSource() }
    val label = Format.weekdayLong(day) + if (isToday) stringResource(R.string.aujourd_hui_f2c4) else ""
    val shown by animateFloatAsState(progress.toFloat(), if (reduceMotion()) androidx.compose.animation.core.snap() else spring(dampingRatio = 0.8f, stiffness = 120f), label = "day")
    Box(
        modifier.springPress(interaction).selectable(isSelected, interaction, null) { Haptics.tick(view); onClick() }.semantics { contentDescription = label }
            .background(if (isSelected) p.ink else Color.Transparent, RoundedCornerShape(22.dp)).heightIn(min = 66.dp).padding(vertical = 5.dp),
        contentAlignment = Alignment.Center,
    ) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            FitText(Format.weekdayShort(day), Type.note(if (isToday || isSelected) FontWeight.Bold else FontWeight.Medium), Modifier.padding(horizontal = 1.dp), color = color, minScale = 0.4f)
            Box(Modifier.size(34.dp), contentAlignment = Alignment.Center) {
                val track = if (isSelected) p.paper.copy(alpha = 0.22f) else p.ink.copy(alpha = 0.16f)
                val fill = p.leafBar
                Canvas(Modifier.size(34.dp)) {
                    val r = size.width / 2 - 3.dp.toPx()
                    drawCircle(track, r, style = Stroke(2.5.dp.toPx()))
                    if (shown > 0.005f) drawArc(fill, -90f, 360 * shown.coerceAtMost(1f), false, Offset(center.x - r, center.y - r), Size(2 * r, 2 * r), style = Stroke(3.5.dp.toPx(), cap = StrokeCap.Round))
                }
                CapFont(1.1f) { FitText("${day.dayOfMonth}", Type.display(16, FontWeight.Bold), color = color, minScale = 0.4f) }
            }
        }
        if (isToday && !isSelected) Box(Modifier.align(Alignment.BottomCenter).offset(y = 6.dp).size(5.dp).background(p.accent, CircleShape))
    }
}

/** « La semaine » : cible par jour, courses estimées, sessions de batch cooking. */
@Composable
fun WeekCard(plan: PlanWithDays, actions: WeekActions, opensShopping: Boolean = true) {
    val targets = plan.plan.targets
    // Réponse à une astuce dans les courses (FR-2718) : ticket recalculé.
    val revision by PlanHackStore.revision.collectAsState()
    val budget by produceState<WeekBudget?>(null, plan, revision) { value = actions.budget(plan) }
    val count = plan.days.sumOf { it.meals.size }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        SectionHead(stringResource(R.string.la_semaine), note = pluralStringResource(R.plurals.repas_f580, count, count))
        EvenRow {
            targets?.let {
                Stat(stringResource(R.string.cible_par_jour_5e06), Format.number(it.targetKcal.toDouble(), 0)) {
                    Text(stringResource(R.string.p_g_l_2d0c, it.proteinG, it.carbsG, it.fatG), style = Type.note(), color = Theme.palette.muted)
                }
            }
            budget?.let { b ->
                // Même ticket que l'onglet Courses : tous les repas, mangés compris (spec 019, FR-1904).
                Stat(stringResource(R.string.courses_estimees), Format.cost(b.summary.checkoutEur), if (opensShopping && plan.plan.isCurrent) Modifier.tap(pressed = 0.97f, onClick = actions.openShopping).testTag("openShopping") else Modifier) {
                    BudgetBar(b.summary, b.preferences, plan.days.size, b.portions)
                    BudgetStatusText(b.summary.checkoutEur, b.preferences, plan.days.size, b.portions, b.summary.keptEur)
                }
            }
        }
        if (plan.plan.prepSessions.isNotEmpty()) PrepRow(plan, null, false) { actions.openPrep(plan.plan.id, null) }
    }
}

@Composable
private fun Stat(title: String, value: String, modifier: Modifier = Modifier, detail: @Composable ColumnScope.() -> Unit) =
    MarketCard(modifier.semantics(mergeDescendants = true) {}, padding = 16.dp, spacing = 3.dp) {
        Text(title, style = Type.note(), color = Theme.palette.muted)
        FitText(value, Type.display(28), color = Theme.palette.ink, minScale = 0.6f)
        detail()
    }

/** Batch cooking de la semaine, ou du jour (spec 025) : ouvre la session. `session` null : toutes. */
@Composable
fun PrepRow(plan: PlanWithDays, session: PrepSessionDTO?, isToday: Boolean, modifier: Modifier = Modifier, open: () -> Unit) {
    val sessions = session?.let { listOf(it) } ?: plan.plan.prepSessions
    val single = sessions.singleOrNull()
    val title = when {
        session != null -> if (isToday) stringResource(R.string.batch_cooking_aujourd_hui) else stringResource(R.string.batch_cooking_ce_jour)
        single != null -> stringResource(R.string.batch_cooking_e832, Format.weekdayName(plan.plan.startDay.plusDays(single.dayOffset.toLong())))
        else -> stringResource(R.string.batch_cooking_31e9)
    }
    val detail = sessions.map { s ->
        val count = plan.days.flatMap { it.meals }.count { it.prepSessionRef == s.index }
        if (single != null) pluralStringResource(R.plurals.repas_prepares_7af4, count, count, Format.shortDuration(s.displayDuration))
        else pluralStringResource(R.plurals.repas_3e8b, count, Format.weekdayShort(plan.plan.startDay.plusDays(s.dayOffset.toLong())), count)
    }.joinToString(" · ")
    Row(
        modifier.fillMaxWidth().tap(pressed = 0.98f, onClick = open).testTag(if (session == null) "weekPrep" else "prepSessionBanner")
            .background(Theme.palette.leaf.soft, RoundedCornerShape(22.dp)).padding(14.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(13.dp),
    ) {
        FoodImage("casserole", 42.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(1.dp)) {
            Text(title, style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
            Text(detail, style = Type.note(), color = Theme.palette.leaf.ink)
        }
        Ico("right", 18.dp, tint = Theme.palette.ink)
    }
}

/** « Ta semaine » : bilan, planifier, partager, historique, supprimer. */
enum class WeekOption { SUMMARY, PLAN, SHARE, HISTORY, DELETE }

@Composable
fun WeekOptionsSheet(plan: PlanWithDays?, summaryPlan: PlanWithDays?, hasPlans: Boolean, canPlan: Boolean, historyCount: Int, choose: (WeekOption) -> Unit) {
    val p = Theme.palette
    val shown = plan.takeIf { hasPlans }
    val tiles = buildList<@Composable () -> Unit> {
        summaryPlan?.let { week ->
            val meals = week.days.flatMap { it.meals }
            add { OptionTile(stringResource(R.string.bilan), stringResource(R.string.repas_sur, meals.count { it.status == MealStatus.EATEN }, meals.size), "oeuf", p.leaf, "weeklySummary") { choose(WeekOption.SUMMARY) } }
        }
        if (hasPlans) add { OptionTile(stringResource(R.string.planifier), stringResource(R.string.une_nouvelle_semaine), "panier", p.budget, "newWeek", canPlan) { choose(WeekOption.PLAN) } }
        if (shown != null) add { OptionTile(stringResource(R.string.partager), stringResource(R.string.menu_macros_budget), "ticket", p.action, "shareWeek") { choose(WeekOption.SHARE) } }
        add { OptionTile(stringResource(R.string.historique), pluralStringResource(R.plurals.semaines, historyCount, historyCount), "bocal", p.plum, "history") { choose(WeekOption.HISTORY) } }
    }
    SheetPage(stringResource(R.string.ta_semaine), subtitle = plan?.let { Format.shortRange(it.plan.startDay, it.endDay) }) {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            tiles.chunked(2).forEach { row -> EvenRow(spacing = 10.dp) { row.forEach { it() } } }
        }
        // Action destructive toujours en dernier.
        if (shown != null) MarketButton(stringResource(R.string.supprimer_ce_planning_3f7c), Modifier.testTag("deletePlan"), icon = "trash", kind = ButtonKind.Calm, ink = p.tomatoInk) { choose(WeekOption.DELETE) }
    }
}

@Composable
private fun OptionTile(title: String, detail: String, art: String, tint: Tint, tag: String, enabled: Boolean = true, onClick: () -> Unit) = Column(
    Modifier.graphicsLayer { alpha = if (enabled) 1f else 0.5f }.tap(enabled, onClick = onClick).testTag(tag).background(tint.soft, RoundedCornerShape(26.dp)).heightIn(min = 148.dp).padding(16.dp),
    Arrangement.spacedBy(2.dp),
) {
    Text(title, style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink)
    Text(detail, style = Type.note(), color = tint.ink)
    Spacer(Modifier.weight(1f).heightIn(min = 6.dp))
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.CenterEnd) { FoodImage(art, 52.dp) }
}
