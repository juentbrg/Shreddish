package app.shreddish.ui.journal

import androidx.compose.material.icons.outlined.BarChart

import app.shreddish.ui.cascadeIn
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
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.MacroTotals
import app.shreddish.core.MealStatus
import app.shreddish.data.DayWithMeals
import app.shreddish.data.PlanWithDays
import app.shreddish.ui.Format
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.week.SectionTitle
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
    PushedScreen(stringResource(R.string.bilan_de_la_semaine), back, inline = true) {
        // Aucun jour terminé : état vide lisible plutôt qu'un anneau « – » (`WeeklySummaryView` iOS, QA 2026-12-14).
        if (summary.adherenceRate == null) Column(
            Modifier.cascadeIn(0).fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(24.dp)).padding(18.dp).testTag("weeklySummaryEmpty"),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            androidx.compose.material3.Icon(androidx.compose.material.icons.Icons.Outlined.BarChart, null, Modifier.size(44.dp), tint = Theme.palette.accent)
            Text(stringResource(R.string.bilan_a_venir), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
            Text(stringResource(R.string.aucun_jour_termine_le_jour_compte_a), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        } else Row(Modifier.cascadeIn(0).fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(24.dp)).padding(18.dp), horizontalArrangement = Arrangement.spacedBy(18.dp), verticalAlignment = Alignment.CenterVertically) {
            val success = Theme.palette.success
            val line = Theme.palette.line
            Box(Modifier.size(104.dp).testTag("adherence"), contentAlignment = Alignment.Center) {
                Canvas(Modifier.size(104.dp)) {
                    val stroke = Stroke(12.dp.toPx(), cap = StrokeCap.Round)
                    drawArc(line, 0f, 360f, false, style = Stroke(12.dp.toPx()))
                    drawArc(success, -90f, 360f * (summary.adherenceRate ?: 0.0).toFloat(), false, style = stroke)
                }
                Text(summary.adherenceRate?.let { Format.percent(it) } ?: "–", style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink)
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(stringResource(R.string.adherence), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                if (summary.adherenceRate != null) {
                    Text(androidx.compose.ui.res.pluralStringResource(R.plurals.repas_manges_sur, summary.eatenCount, summary.eatenCount, summary.plannedCount), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
                    Text(
                        if (summary.elapsedDays > 1) stringResource(R.string.jours_comptes, summary.elapsedDays) else stringResource(R.string.jour_compte, summary.elapsedDays),
                        style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted,
                    )
                } else Text(stringResource(R.string.aucun_jour_termine_le_jour_compte_a), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.ink)
            }
        }
        if (summary.elapsedDays > 0 && targets != null) {
            val average = summary.averageActual
            Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(24.dp)).padding(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                SectionTitle(stringResource(R.string.moyenne_par_jour_12d7))
                Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(Format.number(average.kcal, 0), style = MaterialTheme.typography.displaySmall, color = Theme.palette.ink)
                    Text(stringResource(R.string.texte_012a, Format.kcal(targets.targetKcal.toDouble())), style = MaterialTheme.typography.bodyLarge, color = Theme.palette.muted)
                }
                Bar(average.kcal / maxOf(targets.targetKcal, 1), if (average.kcal > targets.targetKcal * 1.1) Theme.palette.tomato else Theme.palette.ink, Theme.palette.line, 8)
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Tile(stringResource(R.string.proteines_3171), average.proteinG, targets.proteinG, Theme.palette.proteinSoft, Theme.palette.proteinInk, Theme.palette.proteinBar)
                    Tile(stringResource(R.string.glucides_5e60), average.carbsG, targets.carbsG, Theme.palette.carbsSoft, Theme.palette.carbsInk, Theme.palette.carbsBar)
                    Tile(stringResource(R.string.lipides_ad09), average.fatG, targets.fatG, Theme.palette.fatSoft, Theme.palette.fatInk, Theme.palette.fatBar)
                }
            }
        }
        DailyChart(plan.days, (targets?.targetKcal ?: 0).toDouble(), today)
    }
}

/** Réel (plein) face au prévu (contour) chaque jour, ligne de la cible. */
@Composable
private fun DailyChart(days: List<DayWithMeals>, targetKcal: Double, today: LocalDate) {
    val top = maxOf((days.map { maxOf(it.plannedTotals.kcal, it.actualTotals.kcal) } + targetKcal).maxOrNull() ?: 1.0, 1.0) * 1.1
    val barHeight = 140
    Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(24.dp)).padding(18.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionTitle(stringResource(R.string.par_jour_ea5a))
        Box {
            Row(Modifier.fillMaxWidth().height((barHeight + 22).dp), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.Bottom) {
                for (day in days) {
                    val actual = day.actualTotals.kcal
                    val planned = day.plannedTotals.kcal
                    val isToday = day.day.day == today
                    Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Box(contentAlignment = Alignment.BottomCenter) {
                            Box(Modifier.fillMaxWidth().height(maxOf(8.0, barHeight * planned / top).dp).border(2.dp, plannedStroke(), RoundedCornerShape(7.dp)))
                            if (actual > 0) Box(Modifier.fillMaxWidth().height(maxOf(8.0, barHeight * actual / top).dp).background(Theme.palette.success, RoundedCornerShape(7.dp)))
                        }
                        Text(Format.weekdayShort(day.day.day), maxLines = 1, softWrap = false, style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold, color = if (isToday) Theme.palette.accent else Theme.palette.muted)
                    }
                }
            }
            if (targetKcal > 0) {
                Box(Modifier.fillMaxWidth().padding(bottom = (22 + barHeight * targetKcal / top).dp).height(1.dp).background(Theme.palette.ink.copy(alpha = 0.35f)).align(Alignment.BottomCenter))
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
            Legend(Theme.palette.success, true, stringResource(R.string.mange_8e1d))
            Legend(plannedStroke(), false, stringResource(R.string.prevu_8a15))
            if (targetKcal > 0) Text(stringResource(R.string.cible_ff10, Format.kcal(targetKcal)), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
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
        Text(title, style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
    }
}
