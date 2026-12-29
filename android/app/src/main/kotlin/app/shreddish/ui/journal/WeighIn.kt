package app.shreddish.ui.journal

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.exponentialDecay
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitHorizontalTouchSlopOrCancellation
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.NutritionCalculator
import app.shreddish.data.WeightEntryEntity
import app.shreddish.data.dayOf
import app.shreddish.data.key
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.market.*
import app.shreddish.ui.profile.recalcMessage
import app.shreddish.ui.profile.rememberRecalcDismissal
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import app.shreddish.ui.week.DayPickerDialog
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.LocalDate
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.roundToInt

/** Une pesée se note jusqu'à un an en arrière. */
private const val PAST_DAYS = 365L

private fun tenth(value: Double) = ((value.coerceIn(NutritionCalculator.WEIGHT)) * 10).roundToInt() / 10.0

/**
 * Pesée (spec 035) : règle à glisser ou poids tapé, plateau de la balance qui penche, un jour passé possible (FR-016b). `recalc` :
 * recalcul des cibles proposé si le poids a changé (FR-017), `targetKcal` : cible d'aujourd'hui.
 */
@Composable
fun WeighInSheet(
    entries: List<WeightEntryEntity>, profileKg: Double, today: LocalDate, targetKcal: Int? = null, recalc: ((Double) -> Unit)? = null, save: (Double, LocalDate) -> Unit,
) {
    // Pesée enregistrée qui change le poids du profil : cibles à recalculer.
    var changed by rememberSaveable { mutableStateOf<Double?>(null) }
    val profileWas = rememberSaveable { profileKg }
    changed?.let { weight ->
        val dismissal = rememberRecalcDismissal()
        return ConfirmPage(
            Glyph.Food("balance"), stringResource(R.string.recalculer_avec_kg, Format.number(weight)), recalcMessage(targetKcal, profileWas), {},
            confirm = stringResource(R.string.recalculer_mes_cibles), cancel = stringResource(R.string.plus_tard), tint = Theme.palette.leaf, tag = "recalcTargets",
            onCancel = { entries.maxByOrNull { it.dayKey }?.let(dismissal::dismiss) },
        ) { recalc?.invoke(weight) }
    }
    val close = LocalSheetClose.current ?: {}
    val scope = rememberCoroutineScope()
    val view = rememberHapticView()
    val focus = LocalFocusManager.current
    // Jour passé choisi (AAAAMMJJ) ; null : aujourd'hui.
    var pastKey by rememberSaveable { mutableStateOf<Int?>(null) }
    var picking by rememberSaveable { mutableStateOf(false) }
    val sorted = remember(entries) { entries.sortedBy { it.dayKey } }
    var weight by rememberSaveable { mutableDoubleStateOf(tenth(sorted.lastOrNull()?.weightKg ?: profileKg)) }
    var input by rememberSaveable { mutableStateOf(Format.input(weight)) }
    var saved by rememberSaveable { mutableStateOf(false) }
    val day = pastKey?.let(::dayOf) ?: today
    val parsed = Format.parse(input)?.takeIf { it in NutritionCalculator.WEIGHT }
    val previous = sorted.lastOrNull { it.dayKey < day.key }
    val known = sorted.firstOrNull { it.dayKey == day.key }
    fun set(value: Double) {
        focus.clearFocus()
        weight = tenth(value)
        input = Format.input(weight)
    }
    if (picking) DayPickerDialog(day, today.minusDays(PAST_DAYS), today, close = { picking = false }) { picked ->
        pastKey = picked.key.takeIf { it < today.key }
        sorted.firstOrNull { it.dayKey == picked.key }?.let { set(it.weightKg) }
    }
    SheetPage(stringResource(R.string.pesee), closeLabel = stringResource(R.string.annuler), spacing = 14.dp, footer = {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            WeightStep("minus", stringResource(R.string.retirer_100_g)) { set((parsed ?: weight) - 0.1) }
            MarketButton(
                if (saved) stringResource(R.string.pesee_notee) else stringResource(R.string.enregistrer), Modifier.weight(1f).testTag("saveWeight"), icon = if (saved) "check" else null,
                kind = if (saved) ButtonKind.Tinted(Theme.palette.leaf) else ButtonKind.Primary, enabled = parsed != null,
            ) {
                if (parsed == null || saved) return@MarketButton
                focus.clearFocus()
                Haptics.confirm(view)
                save(parsed, day)
                saved = true
                // Pesée antérieure à la dernière : poids actuel inchangé, pas de recalcul.
                val changes = recalc != null && sorted.none { it.dayKey > day.key } && abs(profileKg - parsed) >= 0.1
                scope.launch { delay(900); if (changes) changed = parsed else close() }
            }
            WeightStep("plus", stringResource(R.string.ajouter_100_g)) { set((parsed ?: weight) + 0.1) }
        }
    }) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            val hint = stringResource(R.string.choisir_le_jour_de_la_pesee)
            Chip(
                if (pastKey == null) stringResource(R.string.aujourd_hui_baca) else Format.capitalizedFirst(Format.weekdayLong(day)), modifier = Modifier.semantics { stateDescription = hint }.testTag("weightDate"), icon = "cal", inset = true,
            ) { picking = true }
            if (pastKey == null) NoteText(stringResource(R.string.le_matin_a_jeun), Modifier.weight(1f), align = TextAlign.End)
        }
        MarketScale(input, { text -> input = text; Format.parse(text)?.takeIf { it in NutritionCalculator.WEIGHT }?.let { weight = it } }, previous?.let { weight - it.weightKg } ?: 0.0, Modifier.align(Alignment.CenterHorizontally))
        val delta = previous?.let { weight - it.weightKg }
        NoteText(
            when {
                pastKey != null && known != null -> stringResource(R.string.deja_kg_ce_jour_la_remplace_a, Format.number(known.weightKg))
                previous != null && delta != null -> dayOf(previous.dayKey).let { from ->
                    // Jour de la semaine dans les 7 jours, sinon la date.
                    if (from.plusDays(7).isAfter(day)) stringResource(R.string.kg_depuis, Format.signed(delta, 1), Format.weekdayName(from)) else stringResource(R.string.kg_depuis_le_239c, Format.signed(delta, 1), Format.shortDate(from))
                }
                else -> stringResource(R.string.une_pesee_par_jour_le_matin_a_00da)
            },
            Modifier.fillMaxWidth().testTag("weightNote"), align = TextAlign.Center,
        )
        WeightRuler(weight, Modifier.bleed()) { set(it) }
    }
}

@Composable
private fun WeightStep(icon: String, label: String, onClick: () -> Unit) {
    val view = rememberHapticView()
    Box(
        Modifier.size(56.dp).repeatingTap(label) { Haptics.tick(view); onClick() }.background(Theme.palette.well, CircleShape),
        contentAlignment = Alignment.Center,
    ) { CapFont(1.2f) { Ico(icon, 22.dp, tint = Theme.palette.ink) } }
}

/** Balance du marché : plateau qui penche selon l'écart, cadran blanc, poids tapable. */
@Composable
private fun MarketScale(text: String, onText: (String) -> Unit, delta: Double, modifier: Modifier) {
    val p = Theme.palette
    val tilt by animateFloatAsState((delta * 3).coerceIn(-6.0, 6.0).toFloat(), if (reduceMotion()) snap() else spring(dampingRatio = 0.35f, stiffness = 90f), label = "tilt")
    val label = stringResource(R.string.poids_kg)
    Box(modifier.size(286.dp, 240.dp), contentAlignment = Alignment.TopCenter) {
        Canvas(Modifier.size(286.dp, 40.dp).graphicsLayer { rotationZ = tilt }) {
            // Plateau : bord clair, creux plus foncé dessous.
            val bowl = Path().apply {
                moveTo(6.dp.toPx(), 9.dp.toPx())
                cubicTo(24.dp.toPx(), 48.dp.toPx(), size.width - 24.dp.toPx(), 48.dp.toPx(), size.width - 6.dp.toPx(), 9.dp.toPx())
                close()
            }
            drawPath(bowl, p.wave.copy(alpha = 0.55f))
            drawRoundRect(p.fat.soft, size = Size(size.width, 10.dp.toPx()), cornerRadius = CornerRadius(3.dp.toPx()))
        }
        Canvas(Modifier.offset(y = 43.dp).size(274.dp, 197.dp)) {
            drawPath(dome(Rect(Offset.Zero, size), 132.dp.toPx(), 34.dp.toPx()), p.accent)
            val inset = 25.dp.toPx()
            drawPath(dome(Rect(inset, 35.dp.toPx(), size.width - inset, 173.dp.toPx()), 104.dp.toPx(), 24.dp.toPx()), p.card)
        }
        CapFont(1.15f) {
            Column(Modifier.offset(y = 106.dp).width(214.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                BasicTextField(
                    text, { new -> onText(new.filter { it.isDigit() || it == ',' || it == '.' }.take(5)) },
                    Modifier.fillMaxWidth().semantics { contentDescription = label }.testTag("weightInput"),
                    textStyle = Type.display(60).copy(color = p.ink, textAlign = TextAlign.Center), singleLine = true, cursorBrush = SolidColor(p.accent),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                )
                Text("kg", style = Type.body(FontWeight.SemiBold), color = p.muted)
            }
        }
    }
}

/** Dôme : haut très arrondi, bas à petits coins. */
private fun DrawScope.dome(rect: Rect, top: Float, bottom: Float) = Path().apply {
    val high = minOf(top, rect.width / 2, rect.height - bottom)
    addRoundRect(androidx.compose.ui.geometry.RoundRect(
        rect, CornerRadius(minOf(top, rect.width / 2), high), CornerRadius(minOf(top, rect.width / 2), high), CornerRadius(bottom), CornerRadius(bottom),
    ))
}

/** Règle graduée à glisser : 9 dp par 100 g, aiguille au centre, un cran sous le doigt à chaque graduation. */
@Composable
fun WeightRuler(value: Double, modifier: Modifier = Modifier, onChange: (Double) -> Unit) {
    val p = Theme.palette
    val view = rememberHapticView()
    val scope = rememberCoroutineScope()
    val measurer = rememberTextMeasurer()
    val style = Type.display(16, FontWeight.Bold).copy(color = p.leaf.ink)
    val now by rememberUpdatedState(value)
    val change by rememberUpdatedState(onChange)
    val shown = remember { Animatable(value.toFloat()) }
    val reduce = reduceMotion()
    var dragging by remember { mutableStateOf(false) }
    LaunchedEffect(value, dragging) { if (!dragging) { if (reduce) shown.snapTo(value.toFloat()) else shown.animateTo(value.toFloat(), spring(dampingRatio = 0.8f, stiffness = 500f)) } }
    val range = NutritionCalculator.WEIGHT
    val label = stringResource(R.string.poids)
    val spoken = "${Format.number(value)} kg"
    Canvas(
        modifier.fillMaxWidth().height(110.dp).background(p.leaf.soft)
            .semantics {
                contentDescription = label
                stateDescription = spoken
                progressBarRangeInfo = ProgressBarRangeInfo(value.toFloat(), range.start.toFloat()..range.endInclusive.toFloat())
                setProgress { change(it.toDouble()); true }
            }
            .pointerInput(Unit) {
                val pitch = 9.dp.toPx()
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    val start = awaitHorizontalTouchSlopOrCancellation(down.id) { event, _ -> event.consume() } ?: return@awaitEachGesture
                    dragging = true
                    val tracker = VelocityTracker()
                    var at = now
                    var last = (at * 10).roundToInt()
                    fun move(to: Double) {
                        at = to.coerceIn(range.start, range.endInclusive)
                        val step = (at * 10).roundToInt()
                        if (step != last) { last = step; Haptics.tick(view); change(step / 10.0) }
                    }
                    horizontalDrag(start.id) { event ->
                        tracker.addPosition(event.uptimeMillis, event.position)
                        move(at - event.positionChange().x / pitch / 10)
                        event.consume()
                        val position = at.toFloat()
                        scope.launch { shown.snapTo(position) }
                    }
                    // Élan : la règle continue un peu, freinée.
                    val velocity = -tracker.calculateVelocity().x / pitch / 10
                    if (reduce || abs(velocity) < 0.4f) dragging = false
                    else scope.launch {
                        shown.animateDecay(velocity, exponentialDecay(frictionMultiplier = 2.4f)) { move(this.value.toDouble()) }
                        dragging = false
                    }
                }
            },
    ) {
        val pitch = 9.dp.toPx()
        val center = size.width / 2
        val position = shown.value * 10
        val middle = floor(position).toInt()
        val span = (center / pitch).toInt() + 2
        for (tenth in middle - span..middle + span) {
            if (tenth / 10.0 !in range) continue
            val x = center + (tenth - position) * pitch
            val kilo = tenth % 10 == 0
            val height = (if (kilo) 45 else if (tenth % 5 == 0) 31 else 19).dp.toPx()
            drawRoundRect(p.leaf.ink.copy(alpha = if (kilo) 1f else 0.45f), Offset(x - 1.25.dp.toPx(), 14.dp.toPx()), Size(2.5.dp.toPx(), height), CornerRadius(1.25.dp.toPx()))
            if (kilo) {
                val text = measurer.measure("${tenth / 10}", style)
                drawText(text, topLeft = Offset(x - text.size.width / 2, 66.dp.toPx()))
            }
        }
        drawRoundRect(p.accent, Offset(center - 2.dp.toPx(), 0f), Size(4.dp.toPx(), 65.dp.toPx()), CornerRadius(2.dp.toPx()))
    }
}
