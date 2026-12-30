package app.shreddish.ui.market

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.exponentialDecay
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitHorizontalTouchSlopOrCancellation
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.TimePickerDefaults
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.Text
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.roundToInt
import kotlinx.coroutines.launch

// MARK: Heure, date

@Composable
private fun ValuePill(text: String, label: String, modifier: Modifier, open: () -> Unit) = Box(
    modifier.background(Theme.palette.well, CircleShape).tap(label = label, onClick = open).semantics { stateDescription = text }
        .heightIn(min = 44.dp).padding(horizontal = 14.dp),
    contentAlignment = Alignment.Center,
) { androidx.compose.material3.Text(text, style = Type.body(FontWeight.Bold), color = Theme.palette.ink, maxLines = 1, softWrap = false) }

/** Heure d'une journée, en minutes depuis minuit : pastille qui ouvre le cadran. */
@Composable
fun TimePill(label: String, minutes: Int, modifier: Modifier = Modifier, onChange: (Int) -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    ValuePill(Format.clock(minutes), label, modifier) { open = true }
    if (open) TimeDialog(label, minutes, { open = false }, onChange)
}

/** Même réglage, tuile libre. */
@Composable
fun TimeTile(label: String, minutes: Int, onChange: (Int) -> Unit, content: @Composable (String) -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    val time = Format.clock(minutes)
    Box(Modifier.tap(label = label, pressed = 0.97f) { open = true }.semantics(mergeDescendants = true) { stateDescription = time }) { content(time) }
    if (open) TimeDialog(label, minutes, { open = false }, onChange)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun TimeDialog(label: String, minutes: Int, close: () -> Unit, onChange: (Int) -> Unit) {
    val p = Theme.palette
    val state = rememberTimePickerState(minutes / 60, minutes % 60, is24Hour = true)
    AlertDialog(
        onDismissRequest = close, containerColor = p.card,
        confirmButton = { TextButton(onClick = { close(); onChange(state.hour * 60 + state.minute) }) { Text(stringResource(R.string.ok), style = Type.body(FontWeight.Bold), color = p.accent) } },
        dismissButton = { TextButton(onClick = close) { Text(stringResource(R.string.annuler), style = Type.body(FontWeight.SemiBold), color = p.ink) } },
        title = { Text(label, style = Type.display(22, FontWeight.Bold), color = p.ink) },
        text = {
            Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()), horizontalAlignment = Alignment.CenterHorizontally) {
                TimePicker(state, colors = TimePickerDefaults.colors(
                    clockDialColor = p.well, clockDialSelectedContentColor = p.onAccent, clockDialUnselectedContentColor = p.ink, selectorColor = p.accent, containerColor = p.card,
                    timeSelectorSelectedContainerColor = p.action.soft, timeSelectorUnselectedContainerColor = p.well, timeSelectorSelectedContentColor = p.action.ink,
                    timeSelectorUnselectedContentColor = p.ink, periodSelectorBorderColor = p.line, periodSelectorSelectedContainerColor = p.action.soft,
                    periodSelectorSelectedContentColor = p.action.ink, periodSelectorUnselectedContentColor = p.ink,
                ))
            }
        },
    )
}

/** Date passée (naissance) : pastille qui ouvre le calendrier. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DatePill(label: String, value: LocalDate, today: LocalDate, modifier: Modifier = Modifier, onChange: (LocalDate) -> Unit) {
    var open by rememberSaveable { mutableStateOf(false) }
    ValuePill(value.format(java.time.format.DateTimeFormatter.ofLocalizedDate(java.time.format.FormatStyle.MEDIUM)), label, modifier) { open = true }
    if (!open) return
    val p = Theme.palette
    val state = rememberDatePickerState(
        initialSelectedDateMillis = value.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli(), yearRange = (today.year - 100)..today.year,
        selectableDates = object : SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis <= today.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli()
        },
    )
    DatePickerDialog(
        onDismissRequest = { open = false },
        confirmButton = {
            TextButton(onClick = {
                state.selectedDateMillis?.let { onChange(Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate()) }
                open = false
            }) { Text(stringResource(R.string.ok), style = Type.body(FontWeight.Bold), color = p.accent) }
        },
        dismissButton = { TextButton(onClick = { open = false }) { Text(stringResource(R.string.annuler), style = Type.body(FontWeight.SemiBold), color = p.ink) } },
    ) { DatePicker(state) }
}

// MARK: Lignes

/** Ligne à choix unique : titre, détail, rond coché. */
@Composable
fun OptionRow(title: String, isOn: Boolean, modifier: Modifier = Modifier, detail: String? = null, leading: (@Composable () -> Unit)? = null, onClick: () -> Unit) {
    val view = rememberHapticView()
    val interaction = remember { MutableInteractionSource() }
    MarketRow(
        title, modifier.springPress(interaction, 0.98f).selectable(isOn, interaction, null, role = Role.RadioButton) { Haptics.tick(view); onClick() },
        detail, leading = leading,
    ) { CheckCircle(isOn) }
}

/** Ligne « libellé, contrôle » d'une carte ; contrôle dessous en très grande police. */
@Composable
fun ControlRow(title: String, modifier: Modifier = Modifier, detail: String? = null, control: @Composable () -> Unit) {
    val text = @Composable { size: Modifier ->
        Column(size, Arrangement.spacedBy(1.dp)) {
            Text(title, style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
            detail?.let { NoteText(it) }
        }
    }
    val base = modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 8.dp)
    if (LocalDensity.current.fontScale >= 1.6f) Column(base, Arrangement.spacedBy(8.dp)) { text(Modifier.fillMaxWidth()); control() }
    else Row(base, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { text(Modifier.weight(1f)); control() }
}

// MARK: Tuiles

/** Grande tuile colorée d'un thème, dessins en bas à droite ; `inset` : largeur laissée au dessin à droite du texte. */
@Composable
fun ThemeTile(
    title: String, detail: String, tint: Tint, modifier: Modifier = Modifier, minHeight: Dp = 148.dp, inset: Dp = 0.dp, onClick: () -> Unit,
    drawing: @Composable BoxScope.() -> Unit,
) = Box(
    modifier.tap(pressed = 0.97f, onClick = onClick).semantics(mergeDescendants = true) {}.fillMaxWidth().heightIn(min = minHeight)
        .clip(RoundedCornerShape(28.dp)).background(tint.soft),
) {
    Box(Modifier.align(Alignment.BottomEnd).clearAndSetSemantics {}, content = drawing)
    Column(Modifier.fillMaxWidth().padding(18.dp), Arrangement.spacedBy(3.dp)) {
        // Mot long (« Erinnerungen ») : police réduite plutôt qu'un mot coupé.
        FitText(title, Type.display(22, FontWeight.Bold), color = Theme.palette.ink, minScale = 0.6f)
        if (detail.isNotEmpty()) Text(detail, Modifier.padding(end = inset), style = Type.sub(), color = tint.ink)
    }
}

/** Tuile à activer : dessin éventuel, nom, cadre quand elle est choisie. */
@Composable
fun ChoiceTile(title: String, isOn: Boolean, tint: Tint, modifier: Modifier = Modifier, art: String? = null) {
    val p = Theme.palette
    Column(
        modifier.fillMaxWidth().heightIn(min = if (art == null) 72.dp else 108.dp)
            .then(if (isOn) Modifier.background(tint.soft, RoundedCornerShape(24.dp)).border(2.5.dp, tint.ink, RoundedCornerShape(24.dp)) else Modifier.cardBackground(24.dp))
            .padding(horizontal = 6.dp, vertical = 10.dp),
        Arrangement.spacedBy(6.dp, Alignment.CenterVertically), Alignment.CenterHorizontally,
    ) {
        art?.let { FoodImage(it, 46.dp) }
        Text(title, style = Type.sub(FontWeight.SemiBold), color = p.ink, textAlign = TextAlign.Center)
    }
}

/** Initiale d'une personne du foyer dans un rond de couleur ; `index` : rang, 0 pour l'utilisateur. */
@Composable
fun PersonBadge(name: String, index: Int, modifier: Modifier = Modifier, side: Dp = 42.dp) = Box(
    modifier.size(side).background(personColor(index), CircleShape).clearAndSetSemantics {}, contentAlignment = Alignment.Center,
) {
    CapFont(1f) { Text(name.trim().take(1).uppercase().ifEmpty { "?" }, style = Type.display((side.value * 0.42f).roundToInt()), color = Color.White) }
}

fun personColor(index: Int) = Color(listOf(0xFFB9471F, 0xFF2E7A46, 0xFFB57A10, 0xFF2F66AE, 0xFF6B4AA8, 0xFF9A3214).let { it[index % it.size] })

// MARK: Règle

/**
 * Règle graduée à glisser : 9 dp par graduation, aiguille au centre, un cran sous le doigt à chaque graduation ; repère chiffré toutes les
 * dix. `tick` : valeur d'une graduation (0,1 kg, 1 cm).
 */
@Composable
fun MarketRuler(
    value: Double, range: ClosedFloatingPointRange<Double>, tick: Double, label: String, spoken: String, modifier: Modifier = Modifier,
    tint: Tint = Theme.palette.leaf, height: Dp = 110.dp, onDrag: () -> Unit = {}, onChange: (Double) -> Unit,
) {
    val p = Theme.palette
    val view = rememberHapticView()
    val scope = rememberCoroutineScope()
    val measurer = rememberTextMeasurer()
    val style = Type.display(if (height < 90.dp) 15 else 16, FontWeight.Bold).copy(color = tint.ink)
    val now by rememberUpdatedState(value)
    val change by rememberUpdatedState(onChange)
    val grabbed by rememberUpdatedState(onDrag)
    val shown = remember { Animatable(value.toFloat()) }
    val reduce = reduceMotion()
    var dragging by remember { mutableStateOf(false) }
    LaunchedEffect(value, dragging) { if (!dragging) { if (reduce) shown.snapTo(value.toFloat()) else shown.animateTo(value.toFloat(), spring(dampingRatio = 0.8f, stiffness = 500f)) } }
    // 78,30000000000001 : arrondi au millième.
    fun snapped(step: Int) = Math.rint(step * tick * 1000) / 1000
    Canvas(
        modifier.fillMaxWidth().height(height).clipToBounds().background(tint.soft)
            .semantics {
                contentDescription = label
                stateDescription = spoken
                progressBarRangeInfo = ProgressBarRangeInfo(value.toFloat(), range.start.toFloat()..range.endInclusive.toFloat())
                setProgress { change(snapped((it.toDouble().coerceIn(range) / tick).roundToInt())); true }
            }
            .pointerInput(tick, range) {
                val pitch = 9.dp.toPx()
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false)
                    val start = awaitHorizontalTouchSlopOrCancellation(down.id) { event, _ -> event.consume() } ?: return@awaitEachGesture
                    dragging = true
                    grabbed()
                    val tracker = VelocityTracker()
                    var at = now
                    var last = (at / tick).roundToInt()
                    fun move(to: Double) {
                        at = to.coerceIn(range.start, range.endInclusive)
                        val step = (at / tick).roundToInt()
                        if (step != last) { last = step; Haptics.tick(view); change(snapped(step)) }
                    }
                    horizontalDrag(start.id) { event ->
                        tracker.addPosition(event.uptimeMillis, event.position)
                        move(at - event.positionChange().x / pitch * tick)
                        event.consume()
                        val position = at.toFloat()
                        scope.launch { shown.snapTo(position) }
                    }
                    // Élan : la règle continue un peu, freinée.
                    val velocity = (-tracker.calculateVelocity().x / pitch * tick).toFloat()
                    if (reduce || abs(velocity) < 4 * tick) dragging = false
                    else scope.launch {
                        shown.animateDecay(velocity, exponentialDecay(frictionMultiplier = 2.4f)) { move(this.value.toDouble()) }
                        dragging = false
                    }
                }
            },
    ) {
        val pitch = 9.dp.toPx()
        val center = size.width / 2
        val position = shown.value / tick
        val middle = floor(position).toInt()
        val span = (center / pitch).toInt() + 2
        for (index in middle - span..middle + span) {
            if (snapped(index) !in range) continue
            val x = center + ((index - position) * pitch).toFloat()
            val major = index % 10 == 0
            val length = size.height * (if (major) 0.41f else if (index % 5 == 0) 0.28f else 0.17f)
            drawRoundRect(tint.ink.copy(alpha = if (major) 1f else 0.45f), Offset(x - 1.25.dp.toPx(), size.height * 0.127f), Size(2.5.dp.toPx(), length), CornerRadius(1.25.dp.toPx()))
            if (major) {
                val text = measurer.measure("${snapped(index).roundToInt()}", style)
                drawText(text, topLeft = Offset(x - text.size.width / 2, size.height * 0.6f))
            }
        }
        drawRoundRect(p.accent, Offset(center - 2.dp.toPx(), 0f), Size(4.dp.toPx(), size.height * 0.59f), CornerRadius(2.dp.toPx()))
    }
}
