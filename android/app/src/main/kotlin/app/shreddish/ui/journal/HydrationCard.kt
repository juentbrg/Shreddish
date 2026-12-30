package app.shreddish.ui.journal

import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import app.shreddish.ui.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.HydrationPlan
import app.shreddish.core.HydrationSettings
import app.shreddish.data.key
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.RollingText
import app.shreddish.ui.market.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import java.time.LocalDate
import java.time.LocalTime
import kotlin.math.PI
import kotlin.math.sin

/** Données et actions de la carte de l'eau bue (spec 034). */
class HydrationUi(
    val settings: HydrationSettings,
    val goalMl: Int,
    /** Bu par jour (AAAAMMJJ → ml) : saisies de l'app et Health Connect. */
    val drunk: Map<Int, Int>,
    val hasEntriesToday: Boolean,
    val add: (Int?) -> Unit,
    val undo: () -> Unit,
)

fun mlText(ml: Int) = "${Format.number(ml.toDouble(), 0)} ml"

/** Eau bue un jour (FR-3403) : verre qui se remplit, un verre de plus, annulation ; détail au toucher. */
@Composable
fun HydrationCard(day: LocalDate, today: LocalDate, ui: HydrationUi, modifier: Modifier = Modifier, open: () -> Unit = {}) {
    val isToday = day == today
    val drunk = ui.drunk[day.key] ?: 0
    val goal = ui.goalMl.coerceAtLeast(1)
    val view = rememberHapticView()
    val tint = Theme.palette.fat
    val spoken = (if (isToday) stringResource(R.string.eau_bue_aujourd_hui) else stringResource(R.string.eau_bue_ce_jour)) + ", ${mlText(drunk)} / ${mlText(goal)}"
    Box(modifier.fillMaxWidth().clip(RoundedCornerShape(26.dp)).background(tint.soft).testTag("hydrationCard")) {
        WaterLevel(drunk.toDouble() / goal, Modifier.matchParentSize())
        Column(Modifier.fillMaxWidth().heightIn(min = 186.dp).padding(16.dp)) {
            Column(Modifier.fillMaxWidth().weight(1f).tap(pressed = 0.98f, onClick = open).semantics(mergeDescendants = false) { contentDescription = spoken }.testTag("hydrationProgress")) {
                Text(stringResource(R.string.eau), Modifier.padding(end = 40.dp).semantics { heading() }, style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink)
                Spacer(Modifier.weight(1f).heightIn(min = 14.dp))
                RollingText(Format.liters(drunk), Type.display(32).copy(color = Theme.palette.ink), Modifier.testTag("hydrationDrunk"))
                Text(
                    if (drunk >= goal) stringResource(R.string.objectif_atteint) else stringResource(R.string.sur_7dbc, Format.liters(goal)), Modifier.padding(bottom = 12.dp),
                    style = Type.note(if (drunk >= goal) FontWeight.Bold else FontWeight.Normal), color = Theme.palette.ink,
                )
            }
            if (isToday) MarketButton(stringResource(R.string.un_verre_c53c), Modifier.testTag("hydrationAddGlass"), icon = "plus", kind = ButtonKind.Tinted(tint), small = true) { Haptics.confirm(view); ui.add(null) }
        }
        if (isToday && ui.hasEntriesToday) RoundButton(
            stringResource(R.string.annuler_la_derniere_saisie_d_eau), "minus", Modifier.align(Alignment.TopEnd).padding(6.dp).testTag("hydrationUndo"), RoundKind.CLEAR, tint = tint.ink, onClick = ui.undo,
        )
    }
}

/**
 * Eau qui monte, surface ondulée ; niveau posé sans mouvement si les animations sont réduites. Vague tracée une fois, puis seulement
 * déplacée à chaque image.
 */
@Composable
fun WaterLevel(level: Double, modifier: Modifier = Modifier) {
    val reduce = reduceMotion()
    val shown = animateFloatAsState(level.coerceIn(0.0, 1.0).toFloat(), if (reduce) snap() else spring(dampingRatio = 0.6f, stiffness = 45f), label = "water")
    val phase = if (reduce || level <= 0 || !LocalPageShown.current) remember { mutableFloatStateOf(0f) }
        else rememberInfiniteTransition(label = "wave").animateFloat(0f, 1f, infiniteRepeatable(tween(5000, easing = LinearEasing)), label = "wave")
    val color = Theme.palette.wave.copy(alpha = 0.55f)
    Box(modifier.clipToBounds()) {
        Spacer(
            Modifier.fillMaxSize().graphicsLayer {
                translationX = -phase.value * 100.dp.toPx()
                translationY = size.height * (1 - minOf(shown.value, 0.96f))
                alpha = if (shown.value <= 0f) 0f else 1f
            }.drawWithCache {
                val period = 100.dp.toPx()
                val step = 4.dp.toPx()
                val path = Path().apply {
                    moveTo(0f, size.height)
                    var x = 0f
                    while (x <= size.width + period + step) { lineTo(x, 5.dp.toPx() * sin(x / period * 2 * PI.toFloat())); x += step }
                    lineTo(x, size.height)
                    close()
                }
                onDrawBehind { drawPath(path, color) }
            },
        )
    }
}

/** « Eau » : grand verre, objectif, prévu à cette heure, autre quantité, 7 derniers jours. */
@Composable
fun HydrationSheet(day: LocalDate, today: LocalDate, ui: HydrationUi) {
    val isToday = day == today
    val drunk = ui.drunk[day.key] ?: 0
    val goal = ui.goalMl.coerceAtLeast(1)
    val view = rememberHapticView()
    val tint = Theme.palette.fat
    var other by rememberSaveable { mutableStateOf(false) }
    SheetPage(stringResource(R.string.eau)) {
        Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(32.dp)).background(tint.soft)) {
            WaterLevel(drunk.toDouble() / goal, Modifier.matchParentSize())
            Column(Modifier.fillMaxWidth().heightIn(min = 230.dp).padding(18.dp), Arrangement.spacedBy(6.dp)) {
                Wrap {
                    Text(if (isToday) stringResource(R.string.eau_bue_aujourd_hui) else stringResource(R.string.eau_bue_ce_jour), Modifier.padding(vertical = 3.dp), style = Type.body(FontWeight.Medium), color = tint.ink)
                    Box(Modifier.background(Theme.palette.card, CircleShape).heightIn(min = 28.dp).padding(horizontal = 11.dp), contentAlignment = Alignment.Center) {
                        Text(if (drunk >= goal) stringResource(R.string.objectif_atteint) else stringResource(R.string.objectif_5540, Format.liters(goal)), style = Type.note(FontWeight.Bold), color = tint.ink)
                    }
                }
                RollingText(Format.liters(drunk), Type.display(64).copy(color = Theme.palette.ink), Modifier.padding(top = 14.dp))
                if (isToday && drunk < goal) {
                    val now = LocalTime.now()
                    val expected = HydrationPlan.expectedMl(now.hour * 60 + now.minute, goal, ui.settings.window)
                    Text(stringResource(R.string.prevu_a_cette_heure, Format.liters(expected)), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.ink)
                }
            }
        }
        if (isToday) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                MarketButton(stringResource(R.string.un_verre_b850, mlText(ui.settings.glassMl)), Modifier.weight(1f).testTag("hydrationSheetAdd"), icon = "plus") { Haptics.confirm(view); ui.add(null) }
                if (ui.hasEntriesToday) RoundButton(stringResource(R.string.annuler_la_derniere_saisie_d_eau), "hist", kind = RoundKind.WELL, side = 56.dp, onClick = ui.undo)
            }
            MarketButton(stringResource(R.string.autre_quantite), Modifier.testTag("hydrationOther"), kind = ButtonKind.Card) { other = true }
        }
        WaterHistory(today, day, ui.drunk, goal)
    }
    if (other) MarketSheet({ other = false }) { WaterAmountSheet { Haptics.confirm(view); ui.add(it) } }
}

/** Eau bue des 7 derniers jours (FR-3403). */
@Composable
private fun WaterHistory(today: LocalDate, selected: LocalDate, drunk: Map<Int, Int>, goal: Int) {
    val days = (-6L..0L).map { today.plusDays(it) }
    val reached = days.count { (drunk[it.key] ?: 0) >= goal }
    val p = Theme.palette
    SoftCard(p.fat, spacing = 12.dp) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(stringResource(R.string.t_7_derniers_jours), Modifier.weight(1f), style = Type.body(FontWeight.Bold), color = p.ink)
            Text(pluralStringResource(R.plurals.objectifs_atteints, reached, reached), style = Type.note(), color = p.fat.ink)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            days.forEach { day ->
                val ml = drunk[day.key] ?: 0
                val spoken = "${Format.weekdayLong(day)} : ${mlText(ml)}"
                Column(Modifier.weight(1f).clearAndSetSemantics { contentDescription = spoken }, Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
                    Box(
                        Modifier.widthIn(max = 38.dp).fillMaxWidth().height(70.dp).clip(RoundedCornerShape(10.dp)).background(p.card)
                            .then(if (day == selected) Modifier.border(2.dp, p.ink, RoundedCornerShape(10.dp)) else Modifier),
                        contentAlignment = Alignment.BottomCenter,
                    ) { Box(Modifier.fillMaxWidth().fillMaxHeight((ml.toFloat() / goal).coerceIn(0f, 1f)).background(if (ml >= goal) p.leafBar else p.wave)) }
                    FitText(Format.weekdayShort(day), Type.caption(if (day == selected) FontWeight.Bold else FontWeight.Normal), color = if (day == selected) p.ink else p.fat.ink, minScale = 0.5f)
                }
            }
        }
    }
}

/** Autre quantité d'eau, en ml : raccourcis ou saisie. */
@Composable
private fun WaterAmountSheet(add: (Int) -> Unit) {
    val close = LocalSheetClose.current ?: {}
    var text by rememberSaveable { mutableStateOf("330") }
    val amount = text.toIntOrNull()?.takeIf { it in 1..3000 }
    val focus = remember { FocusRequester() }
    val label = stringResource(R.string.quantite_bue_en_ml)
    SheetPage(stringResource(R.string.autre_quantite), closeLabel = stringResource(R.string.annuler), footer = {
        MarketButton(stringResource(R.string.ajouter_87c5), Modifier.testTag("saveWater"), enabled = amount != null) { amount?.let(add); close() }
    }) {
        Row(Modifier.fillMaxWidth().tap(pressed = 1f) { focus.requestFocus() }, Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally)) {
            BasicTextField(
                text, { text = it.filter(Char::isDigit).take(4) }, Modifier.alignByBaseline().width(numberWidth(text.ifEmpty { "0" }, Type.display(68))).focusRequester(focus).semantics { contentDescription = label }.testTag("hydrationOtherAmount"),
                textStyle = Type.display(68).copy(color = Theme.palette.ink, textAlign = TextAlign.End), singleLine = true, cursorBrush = SolidColor(Theme.palette.accent),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
            )
            Text(stringResource(R.string.ml), Modifier.alignByBaseline(), style = Type.display(24), color = Theme.palette.muted)
        }
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            Wrap { listOf(150, 330, 500, 750).forEach { ml -> Chip(mlText(ml), amount == ml) { text = "$ml" } } }
        }
    }
}
