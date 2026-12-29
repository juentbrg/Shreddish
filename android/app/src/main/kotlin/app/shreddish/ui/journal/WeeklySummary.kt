package app.shreddish.ui.journal

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.MacroTotals
import app.shreddish.core.MealStatus
import app.shreddish.core.NutritionTargets
import app.shreddish.data.DayWithMeals
import app.shreddish.data.PlanWithDays
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.RollingText
import app.shreddish.ui.cascadeIn
import app.shreddish.ui.market.*
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import java.time.LocalDate
import java.time.LocalTime

/** Bilan d'une semaine (`Totals.weeklySummary`) : jours écoulés (aujourd'hui après 21 h), moyenne, adhérence. */
data class WeeklySummary(val elapsedDays: Int, val averageActual: MacroTotals, val eatenCount: Int, val plannedCount: Int) {
    val adherenceRate: Double? get() = if (plannedCount > 0) eatenCount.toDouble() / plannedCount else null

    companion object {
        const val DAY_CLOSING_MINUTE = 21 * 60

        fun of(days: List<DayWithMeals>, today: LocalDate, now: LocalTime = LocalTime.now()): WeeklySummary {
            val closed = now.hour * 60 + now.minute >= DAY_CLOSING_MINUTE
            val elapsed = days.filter { it.day.day.isBefore(today) || (it.day.day == today && closed) }
            val total = elapsed.fold(MacroTotals(0.0, 0.0, 0.0, 0.0)) { acc, d -> acc + d.actualTotals }
            val count = elapsed.size.toDouble()
            return WeeklySummary(
                elapsed.size, if (elapsed.isEmpty()) MacroTotals(0.0, 0.0, 0.0, 0.0) else total * (1 / count),
                elapsed.sumOf { d -> d.meals.count { it.status == MealStatus.EATEN } }, elapsed.sumOf { it.meals.size },
            )
        }
    }
}

/** Bilan hebdomadaire (portage de `WeeklySummaryView`, FR-018b). */
@Composable
fun WeeklySummaryScreen(plan: PlanWithDays, today: LocalDate, back: () -> Unit) {
    val summary = WeeklySummary.of(plan.days, today)
    val targets = plan.plan.targets
    SubPage(stringResource(R.string.bilan), back, subtitle = Format.shortRange(plan.plan.startDay, plan.endDay), tint = Theme.palette.leaf, art = "pomme") {
        // Aucun jour terminé : état vide lisible plutôt qu'un anneau « – » (QA 2026-12-14).
        if (summary.adherenceRate == null) EmptyPlate(
            stringResource(R.string.bilan_a_venir), stringResource(R.string.aucun_jour_termine_le_jour_compte_a), Modifier.padding(top = 20.dp).semantics(mergeDescendants = true) {}.testTag("weeklySummaryEmpty"), arts = listOf("banane"),
        ) else Adherence(summary)
        if (summary.elapsedDays > 0 && targets != null) Averages(summary.averageActual, targets)
        DailyChart(plan.days, (targets?.targetKcal ?: 0).toDouble(), today)
    }
}

/** Adhérence : anneau des repas mangés, jours comptés. */
@Composable
private fun Adherence(summary: WeeklySummary) {
    val title = stringResource(R.string.adherence)
    val rate = Format.percent(summary.adherenceRate ?: 0.0)
    Row(Modifier.cascadeIn(0).fillMaxWidth().padding(vertical = 6.dp), Arrangement.spacedBy(20.dp), Alignment.CenterVertically) {
        MarketRing(summary.adherenceRate ?: 0.0, Modifier.clearAndSetSemantics { contentDescription = title; stateDescription = rate }.testTag("adherence")) {
            CapFont(1.2f) { Text(rate, style = Type.display(34), color = Theme.palette.ink, maxLines = 1) }
        }
        Column(Modifier.weight(1f), Arrangement.spacedBy(5.dp)) {
            Text(title, style = Type.display(22), color = Theme.palette.ink)
            Text(pluralStringResource(R.plurals.repas_manges_sur, summary.eatenCount, summary.eatenCount, summary.plannedCount), style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
            NoteText(if (summary.elapsedDays > 1) stringResource(R.string.jours_comptes, summary.elapsedDays) else stringResource(R.string.jour_compte, summary.elapsedDays))
        }
    }
}

@Composable
private fun Averages(average: MacroTotals, targets: NutritionTargets) = MarketCard(spacing = 14.dp) {
    SectionHead(stringResource(R.string.moyenne_par_jour_12d7), size = 20, note = stringResource(R.string.cible_89ab, targets.targetKcal))
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        RollingText(Format.number(average.kcal, 0), Type.display(46).copy(color = Theme.palette.ink), Modifier.alignByBaseline())
        Text("kcal", Modifier.alignByBaseline(), style = Type.sub(), color = Theme.palette.muted)
    }
    MarketBar(average.kcal / maxOf(targets.targetKcal, 1), fill = if (average.kcal > targets.targetKcal * 1.1) Theme.palette.accent else Theme.palette.leafBar)
    EvenRow(spacing = 8.dp, stackFrom = 1.3f) {
        MacroTile(stringResource(R.string.proteines_3171), average.proteinG, targets.proteinG.toDouble(), Theme.palette.protein)
        MacroTile(stringResource(R.string.glucides_5e60), average.carbsG, targets.carbsG.toDouble(), Theme.palette.carbs)
        MacroTile(stringResource(R.string.lipides_ad09), average.fatG, targets.fatG.toDouble(), Theme.palette.fat)
    }
}

/** Réel (plein) face au prévu (contour) chaque jour, ligne de la cible. */
@Composable
private fun DailyChart(days: List<DayWithMeals>, targetKcal: Double, today: LocalDate) {
    val top = maxOf((days.map { maxOf(it.plannedTotals.kcal, it.actualTotals.kcal) } + targetKcal).maxOrNull() ?: 1.0, 1.0) * 1.1
    val barHeight = 140
    val shape = RoundedCornerShape(12.dp)
    MarketCard(spacing = 12.dp) {
        SectionHead(stringResource(R.string.par_jour_ea5a), size = 20)
        CapFont(1.3f) {
            Box {
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.Bottom) {
                    for (day in days) {
                        val actual = day.actualTotals.kcal
                        val planned = day.plannedTotals.kcal
                        val spoken = Format.weekdayLong(day.day.day)
                        val state = stringResource(R.string.prevu_7b92, Format.kcal(actual), Format.kcal(planned))
                        Column(Modifier.weight(1f).clearAndSetSemantics { contentDescription = spoken; stateDescription = state }, Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
                            Box(Modifier.height(barHeight.dp), contentAlignment = Alignment.BottomCenter) {
                                Box(Modifier.fillMaxWidth().height(maxOf(8.0, barHeight * planned / top).dp).border(2.dp, plannedStroke(), shape))
                                // Même vert que la légende « Mangé » ; aujourd'hui se repère à son libellé.
                                if (actual > 0) Box(Modifier.fillMaxWidth().height(maxOf(8.0, barHeight * actual / top).dp).background(Theme.palette.leafBar, shape))
                            }
                            FitText(Format.weekdayShort(day.day.day), Type.caption(FontWeight.Bold), color = if (day.day.day == today) Theme.palette.accent else Theme.palette.muted)
                        }
                    }
                }
                if (targetKcal > 0) {
                    val ink = Theme.palette.ink.copy(alpha = 0.5f)
                    Canvas(Modifier.fillMaxWidth().height(barHeight.dp)) {
                        val y = size.height * (1 - targetKcal / top).toFloat()
                        drawLine(ink, Offset(0f, y), Offset(size.width, y), 2.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 5.dp.toPx())))
                    }
                }
            }
        }
        Wrap(spacing = 12.dp) {
            Legend(Theme.palette.leafBar, true, stringResource(R.string.mange_8e1d))
            Legend(plannedStroke(), false, stringResource(R.string.prevu_8a15))
            if (targetKcal > 0) Text(stringResource(R.string.cible_ff10, Format.kcal(targetKcal)), style = Type.caption(), color = Theme.palette.muted)
        }
    }
}

/** Contour « Prévu » : au moins 3:1 sur la carte, en clair comme en sombre (texte secondaire à 70 %, comme iOS). */
@Composable
private fun plannedStroke() = Theme.palette.muted.copy(alpha = 0.7f)

@Composable
private fun Legend(color: Color, filled: Boolean, title: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(12.dp).then(if (filled) Modifier.background(color, RoundedCornerShape(3.dp)) else Modifier.border(2.dp, color, RoundedCornerShape(3.dp))))
        Text(title, style = Type.caption(), color = Theme.palette.muted)
    }
}
