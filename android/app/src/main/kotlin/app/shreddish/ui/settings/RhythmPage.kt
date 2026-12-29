package app.shreddish.ui.settings

import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.DaySlot
import app.shreddish.core.DayStructure
import app.shreddish.core.EatingWindow
import app.shreddish.core.MealType
import app.shreddish.data.PreferencesEntity
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.market.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import app.shreddish.ui.week.mealTypeLabel
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

/** Rythme : horloge de la journée, repas par jour, temps de préparation, heures (spec 026), jeûne (spec 015), séance. */
@Composable
fun RhythmPage(preferences: PreferencesEntity, save: (PreferencesEntity) -> Unit, back: () -> Unit) {
    val p = preferences
    // Ordre d'édition : une ligne ne saute pas quand son heure change (structure lue triée ailleurs).
    val slots = p.editedDayStructure?.takeIf { it.isNotEmpty() }
    val window = p.eatingWindow
    // Nombre de repas ou fenêtre de jeûne changés : structure manuelle recalée.
    fun refit(next: PreferencesEntity) = if (p.dayStructure != null) next.withDayStructure(DayStructure.suggested(next.mealsPerDay, next.eatingWindow)) else next
    fun fast(next: EatingWindow?) = save(refit(p.withEatingWindow(next)))
    SubPage(stringResource(R.string.rythme), back, tint = Theme.palette.carbs, spacing = 16.dp) {
        DayClock(slots ?: DayStructure.suggested(p.mealsPerDay, window), window, ::fast)
        RowCard {
            val meals = stringResource(R.string.repas_par_jour_602d)
            ControlRow(meals, detail = stringResource(R.string.collations_incluses)) {
                MarketStepper(meals, "${p.mealsPerDay}", p.mealsPerDay > 2, p.mealsPerDay < 5, Modifier.testTag("mealsPerDay"),
                    decrease = { save(refit(p.copy(mealsPerDay = p.mealsPerDay - 1))) }, increase = { save(refit(p.copy(mealsPerDay = p.mealsPerDay + 1))) })
            }
            val minutes = stringResource(R.string.minutes_par_repas_au_plus)
            ControlRow(minutes) {
                MarketStepper(minutes, "${p.maxPrepMinutes}", p.maxPrepMinutes > 5, p.maxPrepMinutes < 90, Modifier.testTag("maxPrepMinutes"),
                    decrease = { save(p.copy(maxPrepMinutes = (p.maxPrepMinutes - 5).coerceAtLeast(5))) }, increase = { save(p.copy(maxPrepMinutes = (p.maxPrepMinutes + 5).coerceAtMost(90))) })
            }
        }
        MarketCard(Modifier.animateContentSize(), spacing = 12.dp) {
            Text(stringResource(R.string.heures_des_repas), style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
            SegmentBar(listOf(Segment(false, stringResource(R.string.automatiques), "hours-auto"), Segment(true, stringResource(R.string.manuelles), "hours-manual")), slots != null, Modifier.testTag("dayStructureMode")) { manual ->
                save(p.withDayStructure(if (manual) DayStructure.suggested(p.mealsPerDay, window) else null))
            }
            slots?.let {
                Column { it.forEachIndexed { index, slot ->
                    if (index > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(Theme.palette.line))
                    SlotRow(index, slot) { next -> save(p.withDayStructure(it.toMutableList().also { list -> list[index] = next })) }
                } }
            }
            NoteText(if (slots != null) stringResource(R.string.calee_sur_ton_nombre_de_repas_et) else stringResource(R.string.l_ia_choisit_les_repas_et_leurs))
        }
        MarketCard(Modifier.animateContentSize(), padding = 0.dp) {
            Column(Modifier.padding(horizontal = 18.dp, vertical = 8.dp)) {
                SwitchRow(stringResource(R.string.jeune_intermittent), window != null, Modifier.testTag("fastingToggle"), detail = if (window != null)
                    stringResource(R.string.repas_entre_et_de_jeune_s_applique, Format.clock(window.startMinutes), Format.clock(window.endMinutes), Format.duration(window.fastingMinutes))
                else stringResource(R.string.tous_les_repas_dans_une_fenetre_horaire)) { fast(if (it) EatingWindow(12 * 60, 19 * 60 + 30) else null) }
                if (window != null) Row(Modifier.padding(top = 6.dp, bottom = 10.dp), Arrangement.spacedBy(12.dp)) {
                    Bound(stringResource(R.string.premier_repas), window.startMinutes, "fastingStart") { fast(EatingWindow(it, window.endMinutes)) }
                    Bound(stringResource(R.string.dernier_repas), window.endMinutes, "fastingEnd") { fast(EatingWindow(window.startMinutes, it)) }
                }
            }
        }
        MarketCard(Modifier.animateContentSize(), padding = 0.dp) {
            Column(Modifier.padding(horizontal = 18.dp, vertical = 8.dp)) {
                SwitchRow(stringResource(R.string.seance_a_heure_fixe), p.trainingTimeMinutes != null, Modifier.testTag("trainingTimeToggle"), detail = stringResource(R.string.pour_placer_la_collation_proteinee)) {
                    save(p.copy(trainingTimeMinutes = if (it) 18 * 60 else null))
                }
                p.trainingTimeMinutes?.let { minutes ->
                    val label = stringResource(R.string.seance_vers)
                    ControlRow(label) { TimePill(label, minutes) { save(p.copy(trainingTimeMinutes = it)) } }
                }
            }
        }
    }
}

@Composable
private fun SlotRow(index: Int, slot: DaySlot, change: (DaySlot) -> Unit) = Row(
    Modifier.fillMaxWidth().padding(vertical = 6.dp).testTag("daySlot-$index"), Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
) {
    var open by remember { mutableStateOf(false) }
    FoodImage(slot.type.dish, 38.dp)
    Box(Modifier.weight(1f)) {
        Row(Modifier.tap(label = stringResource(R.string.moment_du_repas)) { open = true }.heightIn(min = 44.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            Text(mealTypeLabel(slot.type), Modifier.weight(1f, fill = false), style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
            Ico("down", 15.dp, tint = Theme.palette.ink)
        }
        MarketMenu(open, { open = false }) {
            for (type in MealType.entries) MenuItem(mealTypeLabel(type), selected = type == slot.type) { open = false; change(slot.copy(type = type)) }
        }
    }
    TimePill(stringResource(R.string.heure), slot.minutes) { change(DaySlot(slot.type, it)) }
}

@Composable
private fun RowScope.Bound(title: String, minutes: Int, tag: String, change: (Int) -> Unit) = Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
    NoteText(title)
    TimePill(title, minutes, Modifier.testTag(tag), change)
}

/** Dessin du moment, quand aucun plat n'est connu. */
private val MealType.dish get() = when (this) {
    MealType.BREAKFAST -> "avoine"
    MealType.LUNCH -> "poulet"
    MealType.SNACK -> "pomme"
    MealType.DINNER -> "oeuf"
}

/** Horloge de 24 h : arc du premier au dernier repas, un dessin par repas ; bornes du jeûne à glisser, au quart d'heure. */
@Composable
private fun DayClock(slots: List<DaySlot>, window: EatingWindow?, change: (EatingWindow) -> Unit) {
    val p = Theme.palette
    val view = rememberHapticView()
    val measurer = rememberTextMeasurer()
    val reduce = reduceMotion()
    // Bornes sous le doigt, avant que l'enregistrement ne revienne.
    var held by remember { mutableStateOf<EatingWindow?>(null) }
    val shown = held ?: window
    val latest by rememberUpdatedState(window)
    val act by rememberUpdatedState(change)
    val motion = if (reduce || held != null) snap<Float>() else spring(dampingRatio = 0.72f, stiffness = 200f)
    val start by animateFloatAsState((shown?.startMinutes ?: slots.minOfOrNull { it.minutes } ?: 480).toFloat(), motion, label = "start")
    val end by animateFloatAsState((shown?.endMinutes ?: slots.maxOfOrNull { it.minutes } ?: 1200).toFloat(), motion, label = "end")
    val arc = if (window == null) p.carbs.bar else p.accent
    CapFont(1.15f) {
        val style = Type.note(FontWeight.Bold).copy(color = p.muted)
        Box(Modifier.fillMaxWidth().padding(vertical = 4.dp).clearAndSetSemantics {}, contentAlignment = Alignment.Center) {
            Box(
                Modifier.size(306.dp).cardBackground(153.dp).pointerInput(Unit) {
                    val reach = 34.dp.toPx()
                    val ring = 128.dp.toPx()
                    fun point(minutes: Int) = (minutes / 1440f * 2 * PI.toFloat()).let { Offset(size.width / 2 + ring * sin(it), size.height / 2 - ring * cos(it)) }
                    awaitEachGesture {
                        val down = awaitFirstDown(requireUnconsumed = false)
                        var now = latest ?: return@awaitEachGesture
                        val toStart = (down.position - point(now.startMinutes)).getDistance()
                        val toEnd = (down.position - point(now.endMinutes)).getDistance()
                        if (minOf(toStart, toEnd) > reach) return@awaitEachGesture
                        val moves = toStart <= toEnd
                        down.consume()
                        drag(down.id) { event ->
                            event.consume()
                            var turn = atan2(event.position.x - size.width / 2, size.height / 2 - event.position.y) / (2 * PI.toFloat())
                            if (turn < 0) turn += 1
                            val minutes = ((turn * 96).roundToInt() * 15).coerceAtMost(1425)
                            val next = if (moves) EatingWindow(minutes, now.endMinutes) else EatingWindow(now.startMinutes, minutes)
                            if (next.startMinutes != now.startMinutes || next.endMinutes != now.endMinutes) { now = next; held = next; Haptics.tick(view) }
                        }
                        held?.let { act(it) }
                    }
                },
                contentAlignment = Alignment.Center,
            ) {
                Canvas(Modifier.fillMaxSize()) {
                    val ring = 128.dp.toPx()
                    val stroke = Stroke(22.dp.toPx(), cap = StrokeCap.Round)
                    fun at(minutes: Float, radius: Float) = (minutes / 1440f * 2 * PI.toFloat()).let { Offset(center.x + radius * sin(it), center.y - radius * cos(it)) }
                    drawCircle(p.well, ring, style = stroke)
                    drawArc(arc, start / 4 - 90, (end - start) / 4, false, center - Offset(ring, ring), Size(ring * 2, ring * 2), style = stroke)
                    for (hour in listOf(0, 6, 12, 18)) {
                        val text = measurer.measure("$hour h", style)
                        drawText(text, topLeft = at(hour * 60f, 47.dp.toPx()) - Offset(text.size.width / 2f, text.size.height / 2f))
                    }
                    if (window != null) for (minutes in listOf(start, end)) {
                        drawCircle(p.accent, 17.dp.toPx(), at(minutes, ring))
                        drawCircle(p.card, 12.dp.toPx(), at(minutes, ring))
                    }
                }
                slots.forEachIndexed { index, slot -> key(index) {
                    val minutes by animateFloatAsState(slot.minutes.toFloat(), if (reduce) snap() else spring(dampingRatio = 0.7f, stiffness = 180f), label = "slot")
                    FoodImage(slot.type.dish, 42.dp, Modifier.graphicsLayer {
                        val angle = minutes / 1440f * 2 * PI.toFloat()
                        translationX = 88.dp.toPx() * sin(angle)
                        translationY = -88.dp.toPx() * cos(angle)
                    })
                } }
            }
        }
    }
    LaunchedEffect(window?.startMinutes, window?.endMinutes) { held = null }
}
