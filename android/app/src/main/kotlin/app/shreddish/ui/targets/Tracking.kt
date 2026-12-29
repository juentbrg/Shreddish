package app.shreddish.ui.targets

import android.graphics.BitmapFactory
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.MealStatus
import app.shreddish.core.MonthlyReport
import app.shreddish.core.NutritionTargets
import app.shreddish.data.PhotoEntity
import app.shreddish.data.PlanWithDays
import app.shreddish.data.ProfileEntity
import app.shreddish.data.WeightEntryEntity
import app.shreddish.data.dayOf
import app.shreddish.data.key
import app.shreddish.ui.rememberTabScrollState
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.Text
import app.shreddish.ui.journal.WeeklySummary
import app.shreddish.ui.market.*
import app.shreddish.ui.profile.RecalcProposal
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import java.io.File
import java.time.LocalDate
import java.time.temporal.ChronoUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Au-delà, le cadran prendrait tout l'écran d'une tablette. */
private val DialWidth = 440.dp

/** Écrans ouverts depuis l'onglet Suivi (FR-018g). */
class TrackingActions(
    val edit: () -> Unit = {}, val progress: () -> Unit = {}, val macros: () -> Unit = {}, val calibration: () -> Unit = {},
    val weighIn: () -> Unit = {}, val weightHistory: () -> Unit = {}, val targetDetail: () -> Unit = {}, val weekReview: (String) -> Unit = {},
    val dismissCalibration: () -> Unit = {}, val recalc: (Double) -> Unit = {},
)

/** Fiche sans taille, poids ou date de naissance : cadran vide et chemin vers le profil. */
@Composable
fun IncompleteProfileScreen(edit: () -> Unit = {}) = RootPage(Theme.palette.neutral, Modifier.testTag("incompleteProfile"), overhang = true, header = {
    RootTitle(stringResource(R.string.suivi))
    ScaleDial(78.0, null, "", Modifier.align(Alignment.CenterHorizontally).padding(top = 8.dp).widthIn(max = DialWidth).bleed())
}) {
    Column(Modifier.fillMaxWidth().padding(top = DialOverhang - 4.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        Text(stringResource(R.string.profil_incomplet_8a8f), Modifier.semantics { heading() }, style = Type.display(32), color = Theme.palette.ink, textAlign = TextAlign.Center)
        Text(stringResource(R.string.taille_poids_et_date_de_naissance_donnent), Modifier.padding(bottom = 16.dp), style = Type.body(), color = Theme.palette.muted, textAlign = TextAlign.Center)
        MarketButton(stringResource(R.string.completer_mon_profil), Modifier.testTag("completeProfile"), onClick = edit)
    }
}

/**
 * Onglet Suivi (portage de `TrackingView`, 2026-12-27, FR-018g ; spec 035) : cadran de balance relié à la courbe, semaine, cible
 * (son calcul, macros, calibration), corps (30 derniers jours, mensurations, photos). Fiche et réglages : Profil.
 */
@Composable
fun TrackingScreen(
    profile: ProfileEntity, targets: NutritionTargets, weights: List<WeightEntryEntity>, week: PlanWithDays?,
    report: MonthlyReport, today: LocalDate, calibrationMessage: String? = null, actions: TrackingActions = TrackingActions(),
    photos: List<PhotoEntity> = emptyList(), photosDir: File? = null,
) {
    val sorted = remember(weights) { weights.sortedBy { it.dayKey } }
    val recent = remember(sorted, today) { sorted.filter { !dayOf(it.dayKey).isBefore(today.minusDays(30)) } }
    val current = sorted.lastOrNull()?.weightKg ?: profile.weightKg
    // Pesée montrée du doigt sur la courbe.
    var pointed by remember { mutableStateOf<Int?>(null) }
    val shown = recent.firstOrNull { it.dayKey == pointed }
    val axis = remember(recent, current) { DialAxis(recent.map { it.weightKg } + current, current) }
    val caption = when (val day = (shown ?: sorted.lastOrNull())?.dayKey?.let(::dayOf)) {
        null -> stringResource(R.string.ton_profil)
        today -> stringResource(R.string.aujourd_hui_baca)
        today.minusDays(1) -> stringResource(R.string.hier)
        else -> Format.shortDate(day)
    }
    val wide = isWide()
    val scroll = rememberTabScrollState()
    val built by rememberBuilt(scroll, 2)
    var dialHeight by remember { mutableStateOf(0) }
    RootPage(Theme.palette.leaf, width = if (wide) 1080.dp else ReadableWidth, overhang = true, scroll = scroll, header = {
        RootTitle(stringResource(R.string.suivi))
        val dial: @Composable (Modifier) -> Unit = { ScaleDial(axis.center, shown?.weightKg ?: current, caption, it, axis.step) }
        if (wide) Row(Modifier.padding(top = 8.dp), Arrangement.spacedBy(28.dp)) {
            Box(Modifier.weight(1f), contentAlignment = Alignment.TopCenter) { dial(Modifier.widthIn(max = DialWidth).onSizeChanged { dialHeight = it.height }) }
            Spacer(Modifier.weight(1f))
        } else dial(Modifier.align(Alignment.CenterHorizontally).padding(top = 8.dp).widthIn(max = DialWidth).bleed())
    }) {
        val left: @Composable ColumnScope.() -> Unit = {
            WeightBlock(sorted, recent, current, today, profile, targets, actions, pointed) { pointed = it }
            if (built > 0) week?.let { WeekReviewCard(it, today) { actions.weekReview(it.plan.id) } }
        }
        val right: @Composable ColumnScope.() -> Unit = {
            TargetSection(profile, targets, calibrationMessage, actions)
            BodySection(report, photos, photosDir, actions.progress)
        }
        // Grande fenêtre : cadran, poids et bilan à gauche ; cible et corps à droite, dès le haut du cadran.
        if (wide) Row(horizontalArrangement = Arrangement.spacedBy(28.dp)) {
            Column(Modifier.weight(1f).padding(top = DialOverhang - 16.dp), Arrangement.spacedBy(28.dp), content = left)
            Column(Modifier.weight(1f).pulledUp(with(LocalDensity.current) { dialHeight.toDp() }), Arrangement.spacedBy(28.dp), content = right)
        } else Column(Modifier.padding(top = DialOverhang - 16.dp), Arrangement.spacedBy(28.dp)) { left(); if (built > 1) right() }
    }
}

// MARK: Poids

@Composable
private fun WeightBlock(
    entries: List<WeightEntryEntity>, recent: List<WeightEntryEntity>, current: Double, today: LocalDate, profile: ProfileEntity, targets: NutritionTargets,
    actions: TrackingActions, pointed: Int?, point: (Int?) -> Unit,
) = Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
    SpreadRow(center = true) {
        Box { WeightChange(entries, current, today) }
        MarketButton(stringResource(R.string.me_peser), Modifier.testTag("weighIn"), icon = "plus", small = true, hugging = true, onClick = actions.weighIn)
    }
    RecalcProposal(entries, profile, targets.targetKcal, actions.recalc)
    if (recent.size > 1) Column(Modifier.fillMaxWidth().cardBackground().clip(RoundedCornerShape(26.dp)).padding(top = 14.dp)) {
        WeightCurve(recent, pointed, Modifier.fillMaxWidth().height(134.dp), point)
        // Très grande police : lien sous les dates, jamais entre elles.
        val stacked = LocalDensity.current.fontScale >= 1.4f
        Row(Modifier.padding(horizontal = 16.dp).padding(top = if (stacked) 8.dp else 0.dp), verticalAlignment = Alignment.CenterVertically) {
            NoteText(Format.shortDate(dayOf(recent.first().dayKey)))
            Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { if (!stacked) HistoryLink(actions.weightHistory) }
            NoteText(Format.shortDate(dayOf(recent.last().dayKey)))
        }
        if (stacked) Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp), contentAlignment = Alignment.Center) { HistoryLink(actions.weightHistory) }
    } else MarketCard(padding = 16.dp) {
        SpreadRow(center = true) {
            NoteText(stringResource(R.string.deux_pesees_et_ta_courbe_se_dessine))
            HistoryLink(actions.weightHistory)
        }
    }
}

@Composable
private fun HistoryLink(open: () -> Unit) = TextAction(stringResource(R.string.toutes_les_pesees), Modifier.testTag("weightHistory"), icon = "right", style = Type.note(FontWeight.SemiBold), onClick = open)

/** Évolution sur 4 semaines. */
@Composable
private fun WeightChange(entries: List<WeightEntryEntity>, current: Double, today: LocalDate) {
    val month = entries.filter { !dayOf(it.dayKey).isBefore(today.minusDays(28)) }
    val first = month.firstOrNull()
    if (first != null && month.size > 1) {
        val delta = current - first.weightKg
        val days = ChronoUnit.DAYS.between(dayOf(first.dayKey), today).toInt().coerceAtLeast(1)
        val span = if (days >= 7) stringResource(R.string.sem, days / 7) else stringResource(R.string.j, days)
        Tag(stringResource(R.string.kg_en, Format.signed(delta, 1), span), tint = if (delta <= 0) Theme.palette.leaf else Theme.palette.budget)
    } else if (entries.lastOrNull()?.dayKey != today.key) Tag(stringResource(R.string.pas_de_pesee_aujourd_hui), tint = Theme.palette.neutral)
}

/** Courbe du mois : glisser le doigt déplace l'aiguille du cadran. */
@Composable
private fun WeightCurve(entries: List<WeightEntryEntity>, pointed: Int?, modifier: Modifier, point: (Int?) -> Unit) {
    val p = Theme.palette
    val view = rememberHapticView()
    val days = remember(entries) { entries.map { ChronoUnit.DAYS.between(dayOf(entries.first().dayKey), dayOf(it.dayKey)).toFloat() } }
    val low = entries.minOf { it.weightKg }
    val high = entries.maxOf { it.weightKg }
    val pad = maxOf((high - low) * 0.18, 0.3)
    val marked = entries.indexOfFirst { it.dayKey == pointed }.takeIf { it >= 0 } ?: entries.lastIndex
    val selected by rememberUpdatedState(pointed)
    val change by rememberUpdatedState(point)
    val label = pluralStringResource(R.plurals.courbe_de_poids_pesees, entries.size, entries.size)
    Canvas(
        modifier.clearAndSetSemantics {
            contentDescription = label
            stateDescription = "${Format.number(entries.first().weightKg)} → ${Format.number(entries.last().weightKg)} kg"
        }.pointerInput(entries) {
            val inset = 14.dp.toPx()
            fun pick(x: Float) {
                val day = (x - inset) / (size.width - 2 * inset) * days.last()
                val key = entries[days.indices.minBy { kotlin.math.abs(days[it] - day) }].dayKey
                if (key != selected) { Haptics.tick(view); change(key) }
            }
            detectHorizontalDragGestures(onDragStart = { pick(it.x) }, onDragEnd = { change(null) }, onDragCancel = { change(null) }) { event, _ -> event.consume(); pick(event.position.x) }
        },
    ) {
        val inset = 14.dp.toPx()
        val points = entries.mapIndexed { index, entry ->
            Offset(inset + (size.width - 2 * inset) * days[index] / maxOf(days.last(), 1f), (size.height * ((high + pad - entry.weightKg) / (high - low + 2 * pad))).toFloat())
        }
        val line = smoothPath(points)
        val area = Path().apply { addPath(line); lineTo(points.last().x, size.height); lineTo(points.first().x, size.height); close() }
        drawPath(area, p.leaf.bar.copy(alpha = 0.13f))
        drawPath(line, p.leaf.bar, style = Stroke(4.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round))
        val at = points[marked]
        drawLine(p.line, Offset(at.x, 0f), Offset(at.x, size.height), 2.dp.toPx())
        drawCircle(p.card, 11.dp.toPx(), at)
        drawCircle(p.accent, 8.5.dp.toPx(), at, style = Stroke(5.dp.toPx()))
    }
}

/** Courbe lissée sans dépasser les points (interpolation monotone de Fritsch et Carlson). */
fun smoothPath(points: List<Offset>): Path = Path().apply {
    if (points.isEmpty()) return@apply
    moveTo(points[0].x, points[0].y)
    if (points.size < 3) { points.drop(1).forEach { lineTo(it.x, it.y) }; return@apply }
    val slopes = points.zipWithNext { a, b -> if (b.x == a.x) 0f else (b.y - a.y) / (b.x - a.x) }
    val tangents = List(points.size) { i ->
        when (i) {
            0 -> slopes.first()
            points.lastIndex -> slopes.last()
            else -> if (slopes[i - 1] * slopes[i] <= 0) 0f else 2 * slopes[i - 1] * slopes[i] / (slopes[i - 1] + slopes[i])
        }
    }
    for (i in 1 until points.size) {
        val a = points[i - 1]
        val b = points[i]
        val third = (b.x - a.x) / 3
        cubicTo(a.x + third, a.y + tangents[i - 1] * third, b.x - third, b.y - tangents[i] * third, b.x, b.y)
    }
}

// MARK: Semaine

/** Repas mangés jour par jour et moyenne face à la cible, vers le bilan complet (`WeekReview` iOS, FR-018b). */
@Composable
private fun WeekReviewCard(week: PlanWithDays, today: LocalDate, open: () -> Unit) {
    val summary = WeeklySummary.of(week.days, today)
    val days = week.days.sortedBy { it.day.dayKey }.takeLast(7)
    val isCurrent = !today.isBefore(week.plan.startDay) && !today.isAfter(week.endDay)
    Column(Modifier.tap(pressed = 0.98f, onClick = open).testTag("weekReview"), Arrangement.spacedBy(8.dp)) {
        SectionHead(if (isCurrent) stringResource(R.string.cette_semaine) else stringResource(R.string.semaine_derniere)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(stringResource(R.string.bilan), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.accent)
                Ico("right", 16.dp, tint = Theme.palette.accent)
            }
        }
        MarketCard(spacing = 14.dp) {
            Row(Modifier.fillMaxWidth()) {
                for (day in days) {
                    val eaten = day.meals.count { it.status == MealStatus.EATEN }
                    val spoken = stringResource(R.string.sur_repas, Format.weekdayLong(day.day.day), eaten, day.meals.size)
                    Column(Modifier.weight(1f).clearAndSetSemantics { contentDescription = spoken }, Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
                        DayTally(eaten, day.meals.size, isPast = !day.day.day.isAfter(today))
                        CapFont(1.3f) { FitText(Format.weekdayShort(day.day.day), Type.note(), color = Theme.palette.muted, minScale = 0.6f) }
                    }
                }
            }
            Box(Modifier.fillMaxWidth().height(1.dp).background(Theme.palette.line))
            if (summary.adherenceRate != null) EvenRow(spacing = 16.dp) {
                Figure(stringResource(R.string.repas_suivis), "${summary.eatenCount}", "/ ${summary.plannedCount}")
                Figure(stringResource(R.string.moyenne_par_jour_12d7), Format.number(summary.averageActual.kcal, 0), "kcal")
            } else NoteText(stringResource(R.string.aucun_jour_termine_le_jour_compte_a))
        }
    }
}

@Composable
private fun Figure(title: String, value: String, unit: String) = Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(1.dp)) {
    NoteText(title)
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(value, Modifier.alignByBaseline(), style = Type.display(26), color = Theme.palette.ink)
        Text(unit, Modifier.alignByBaseline(), style = Type.sub(), color = Theme.palette.ink)
    }
}

/** Jour en rond : plein et coché si tout est mangé, fraction sinon. */
@Composable
fun DayTally(eaten: Int, planned: Int, isPast: Boolean = true) {
    val share = if (planned == 0) 0.0 else eaten.toDouble() / planned
    Box(contentAlignment = Alignment.Center) {
        MarketRing(share, side = 37.dp, line = 5.dp)
        CapFont(1f) {
            if (share >= 1) Ico("check", 18.dp, tint = Theme.palette.leaf.bar)
            else if (isPast && planned > 0) Text("$eaten/$planned", style = Type.caption(FontWeight.Bold), color = Theme.palette.ink)
        }
    }
}

// MARK: Corps

/** Tour de taille sur 30 jours, puis mensurations, photos et partage (`BodySection` iOS, FR-1708). Repas suivis : à la semaine seulement (FR-018g). */
@Composable
private fun BodySection(report: MonthlyReport, photos: List<PhotoEntity>, photosDir: File?, open: () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    val p = Theme.palette
    SectionHead(stringResource(R.string.ton_corps), note = stringResource(R.string.t_30_derniers_jours))
    EvenRow {
        SoftCard(p.budget, Modifier.tap(onClick = open).testTag("waistChange"), padding = 16.dp, spacing = 2.dp) {
            Text(stringResource(R.string.tour_de_taille), style = Type.note(FontWeight.SemiBold), color = p.budget.ink)
            FitText(report.waistChange?.let { "${Format.signed(it, 1)}\u00A0cm" } ?: stringResource(R.string.a_mesurer), Type.display(if (report.waistChange == null) 21 else 28), color = p.ink, minScale = 0.5f)
            FoodImage("metre", 66.dp, Modifier.align(Alignment.End).offset(x = 4.dp, y = 6.dp))
        }
        MarketCard(Modifier.tap(onClick = open).testTag("bodyProgress"), padding = 16.dp, spacing = 2.dp) {
            Text(stringResource(R.string.mes_progres), style = Type.body(FontWeight.Bold), color = p.ink)
            NoteText(stringResource(R.string.pesees_photos_mesures))
            val sorted = photos.sortedBy { it.dayKey }
            Row(Modifier.padding(top = 10.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Thumb(sorted.firstOrNull(), photosDir, p.well, Modifier.weight(1f))
                Ico("right", 16.dp, tint = p.muted)
                Thumb(sorted.lastOrNull().takeIf { sorted.size > 1 }, photosDir, p.leaf.soft, Modifier.weight(1f))
            }
        }
    }
}

@Composable
private fun Thumb(photo: PhotoEntity?, dir: File?, fill: Color, modifier: Modifier) = Box(modifier.height(58.dp).clip(RoundedCornerShape(14.dp)).background(fill)) {
    if (photo != null && dir != null) rememberPhoto(File(dir, photo.fileName), 240)?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }
}

/** Photo lue hors du fil principal, réduite à la taille utile. */
@Composable
fun rememberPhoto(file: File, side: Int): ImageBitmap? = produceState<ImageBitmap?>(null, file.path) {
    value = withContext(Dispatchers.IO) {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, bounds)
        var sample = 1
        while (minOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= side) sample *= 2
        BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })?.asImageBitmap()
    }
}.value
