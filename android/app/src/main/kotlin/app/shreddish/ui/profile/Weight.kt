package app.shreddish.ui.profile

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.Goal
import app.shreddish.core.WeightPoint
import app.shreddish.core.WeightTrend
import app.shreddish.data.ProfileEntity
import app.shreddish.data.WeightEntryEntity
import app.shreddish.data.dayOf
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.market.*
import app.shreddish.ui.targets.smoothPath
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import kotlin.math.ceil
import kotlin.math.floor

private fun WeightEntryEntity.point() = WeightPoint(dayOf(dayKey), weightKg)

// MARK: Recalcul

/** Pesée (« jour=poids ») dont le recalcul a été remis à plus tard, gardée sur l'appareil : pas reproposée. */
class RecalcDismissal(private val prefs: android.content.SharedPreferences) {
    private var dismissed by mutableStateOf(prefs.getString(KEY, "") ?: "")

    fun has(entry: WeightEntryEntity) = dismissed == key(entry)
    fun dismiss(entry: WeightEntryEntity) {
        dismissed = key(entry)
        prefs.edit().putString(KEY, dismissed).apply()
    }

    private fun key(entry: WeightEntryEntity) = "${entry.dayKey}=${entry.weightKg}"

    private companion object { const val KEY = "weightRecalcDismissed" }
}

@Composable
fun rememberRecalcDismissal(): RecalcDismissal {
    val context = LocalContext.current
    return remember { RecalcDismissal(context.getSharedPreferences("device", android.content.Context.MODE_PRIVATE)) }
}

@Composable
fun recalcMessage(targetKcal: Int?, profileKg: Double) =
    if (targetKcal == null) "" else stringResource(R.string.cible_actuelle_calculee_sur_kg_b54d, Format.kcal(targetKcal.toDouble()), Format.number(profileKg))

/**
 * Dernière pesée différente du poids du profil, notée ailleurs (Health Connect) ou un autre jour : recalcul proposé dans la page, tant
 * qu'il n'est pas refusé (FR-017).
 */
@Composable
fun RecalcProposal(entries: List<WeightEntryEntity>, profile: ProfileEntity, targetKcal: Int?, recalc: (Double) -> Unit) {
    val dismissal = rememberRecalcDismissal()
    val last = entries.lastOrNull() ?: return
    if (kotlin.math.abs(profile.weightKg - last.weightKg) < 0.1 || dismissal.has(last)) return
    val p = Theme.palette
    SoftCard(p.leaf, padding = 16.dp, spacing = 12.dp) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            FoodImage("balance", 48.dp)
            Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) {
                Text(stringResource(R.string.recalculer_avec_kg, Format.number(last.weightKg)), style = Type.display(20, FontWeight.Bold), color = p.ink)
                Text(recalcMessage(targetKcal, profile.weightKg), style = Type.sub(), color = p.leaf.ink)
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            MarketButton(stringResource(R.string.recalculer_mes_cibles), Modifier.weight(1f).testTag("recalcTargetsCard"), kind = ButtonKind.Tinted(p.leaf), small = true) { recalc(last.weightKg) }
            MarketButton(stringResource(R.string.plus_tard), kind = ButtonKind.Card, small = true, hugging = true) { dismissal.dismiss(last) }
        }
    }
}

// MARK: Toutes les pesées

/** « Tes pesées » (`WeightView`) : évolution, rythme, courbe, historique (US6, FR-016, FR-017). */
@Composable
fun WeightScreen(profile: ProfileEntity, entries: List<WeightEntryEntity>, weighIn: () -> Unit, recalc: (Double) -> Unit, delete: (Int) -> Unit, back: () -> Unit) {
    val sorted = remember(entries) { entries.sortedBy { it.dayKey } }
    val today = LocalDate.now()
    val subtitle = sorted.firstOrNull()?.let { first ->
        val day = Format.shortDate(dayOf(first.dayKey))
        if (sorted.size == 1) stringResource(R.string.t_1_pesee_le, day) else stringResource(R.string.pesees_depuis_le, sorted.size, day)
    }
    SubPage(stringResource(R.string.tes_pesees), back, subtitle = subtitle, tint = Theme.palette.leaf, art = "balance", spacing = 16.dp, pinned = {
        MarketButton(stringResource(R.string.me_peser), Modifier.testTag("weighInFromHistory"), icon = "plus", onClick = weighIn)
    }) {
        if (sorted.isEmpty()) return@SubPage MarketCard {
            Text(stringResource(R.string.une_pesee_par_jour_le_matin_a_18e0), style = Type.body(), color = Theme.palette.muted)
        }
        WeightFigures(sorted, profile.goal, today)
        RecalcProposal(sorted, profile, profile.targets(today)?.targetKcal, recalc)
        if (sorted.size >= 2) MarketCard(padding = 16.dp, spacing = 12.dp) {
            WeightChart(sorted, Modifier.fillMaxWidth().height(210.dp))
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
                NoteText(Format.shortDate(dayOf(sorted.first().dayKey)))
                NoteText(Format.shortDate(dayOf(sorted.last().dayKey)))
            }
        }
        WeightHistory(sorted, delete)
    }
}

@Composable
private fun WeightFigures(entries: List<WeightEntryEntity>, goal: Goal, today: LocalDate) {
    val points = entries.map { it.point() }
    val month = entries.filter { !dayOf(it.dayKey).isBefore(today.minusDays(28)) }
    val rate = WeightTrend.weeklyLossRate(points)
    if (month.size > 1 || rate != null) EvenRow {
        if (month.size > 1) FigureCard(stringResource(R.string.depuis_4_semaines), "${Format.signed(month.last().weightKg - month.first().weightKg, 1)}\u00A0kg")
        rate?.let { FigureCard(stringResource(R.string.rythme_moyen), "${Format.signed(-it, 1)}\u00A0%", Modifier.testTag("weeklyRate"), note = stringResource(R.string.par_semaine_4e55)) }
    }
    if (WeightTrend.isTooFast(points, goal)) NoticeCard(
        stringResource(R.string.plus_de_1_du_poids_par_semaine), Modifier.semantics(mergeDescendants = true) {}.testTag("tooFast"),
        icon = "alert", title = stringResource(R.string.rythme_rapide),
    )
}

/** Chiffre d'un bilan : titre, valeur en grand, précision. */
@Composable
fun FigureCard(title: String, value: String, modifier: Modifier = Modifier, note: String? = null) =
    MarketCard(modifier.semantics(mergeDescendants = true) {}, padding = 16.dp, spacing = 2.dp) {
        NoteText(title)
        FitText(value, Type.display(27), color = Theme.palette.ink, minScale = 0.6f)
        note?.let { NoteText(it) }
    }

/** Courbe de toutes les pesées, repères de poids à droite. */
@Composable
private fun WeightChart(entries: List<WeightEntryEntity>, modifier: Modifier) {
    val p = Theme.palette
    val low = entries.minOf { it.weightKg }
    val high = entries.maxOf { it.weightKg }
    // Au plus 6 repères ronds, sous et sur la courbe.
    val step = listOf(0.5, 1.0, 2.0, 5.0, 10.0, 20.0).firstOrNull { ceil(high / it) - floor(low / it) <= 5 } ?: 50.0
    val bottom = floor(low / step) * step
    val top = maxOf(ceil(high / step) * step, bottom + step)
    val measurer = rememberTextMeasurer()
    val style = Type.note(FontWeight.SemiBold).copy(color = p.ink)
    val label = pluralStringResource(R.plurals.courbe_de_poids_pesees, entries.size, entries.size)
    CapFont(1.3f) {
        Canvas(modifier.clearAndSetSemantics { contentDescription = label }) {
            val marks = generateSequence(bottom) { it + step }.takeWhile { it <= top + 1e-6 }.map { it to measurer.measure(Format.number(it), style) }.toList()
            val inset = 8.dp.toPx()
            val right = size.width - marks.maxOf { it.second.size.width } - 10.dp.toPx()
            fun y(kg: Double) = (inset + (size.height - 2 * inset) * ((top - kg) / (top - bottom))).toFloat()
            for ((kg, text) in marks) {
                drawLine(p.line, Offset(0f, y(kg)), Offset(right, y(kg)), 1.5.dp.toPx())
                drawText(text, topLeft = Offset(size.width - text.size.width, y(kg) - text.size.height / 2))
            }
            val first = dayOf(entries.first().dayKey)
            val span = maxOf(ChronoUnit.DAYS.between(first, dayOf(entries.last().dayKey)).toFloat(), 1f)
            val points = entries.map { Offset(inset + (right - 2 * inset) * ChronoUnit.DAYS.between(first, dayOf(it.dayKey)) / span, y(it.weightKg)) }
            drawPath(smoothPath(points), p.leaf.bar, style = Stroke(3.5.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
            if (points.size <= 40) for (at in points) {
                drawCircle(p.card, 5.5.dp.toPx(), at)
                drawCircle(p.leaf.bar, 4.dp.toPx(), at, style = Stroke(3.dp.toPx()))
            }
        }
    }
}

/** Suppression derrière « Modifier » ou l'appui long (QA 2026-12) : pas de bouton rouge permanent collé au poids. */
@Composable
private fun WeightHistory(entries: List<WeightEntryEntity>, delete: (Int) -> Unit) = Column(Modifier.padding(top = 8.dp), Arrangement.spacedBy(8.dp)) {
    var isEditing by rememberSaveable { mutableStateOf(false) }
    // Des années de pesées : lignes posées par paquets, la page s'ouvre tout de suite.
    var limit by remember { mutableIntStateOf(30) }
    LaunchedEffect(entries.size) { while (limit < entries.size) { withFrameNanos {}; limit += 30 } }
    SectionHead(stringResource(R.string.historique)) {
        TextAction(if (isEditing) stringResource(R.string.termine) else stringResource(R.string.modifier), Modifier.testTag("editWeights")) { isEditing = !isEditing }
    }
    RowCard {
        for (index in entries.indices.reversed().take(limit)) key(entries[index].dayKey) {
            WeightRow(entries[index], entries.getOrNull(index - 1), isEditing) { delete(entries[index].dayKey) }
        }
    }
}

@Composable
private fun WeightRow(entry: WeightEntryEntity, previous: WeightEntryEntity?, isEditing: Boolean, delete: () -> Unit) {
    val p = Theme.palette
    val day = dayOf(entry.dayKey)
    var menu by remember { mutableStateOf(false) }
    Box {
        Row(
            Modifier.fillMaxWidth().longPress(stringResource(R.string.supprimer_1acf)) { menu = true }.heightIn(min = 54.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(Format.day(day), Modifier.weight(1f), style = Type.body(), color = p.ink)
            previous?.let {
                val delta = entry.weightKg - it.weightKg
                Text(Format.signed(delta, 1), style = Type.note(FontWeight.SemiBold), color = if (delta <= 0) p.success else p.wheatInk)
            }
            Text("${Format.number(entry.weightKg)}\u00A0kg", style = Type.display(19, FontWeight.Bold), color = p.ink)
            if (isEditing) RoundButton(
                stringResource(R.string.supprimer_la_pesee_du, Format.weekdayLong(day)), "trash", Modifier.offset(x = 12.dp).testTag("deleteWeight"), RoundKind.CLEAR, tint = p.tomatoInk, onClick = delete,
            )
        }
        MarketMenu(menu, { menu = false }) { MenuItem(stringResource(R.string.supprimer_1acf), icon = "trash", danger = true) { menu = false; delete() } }
    }
}
