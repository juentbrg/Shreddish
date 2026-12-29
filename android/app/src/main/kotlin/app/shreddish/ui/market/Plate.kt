package app.shreddish.ui.market

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitHorizontalTouchSlopOrCancellation
import androidx.compose.foundation.gestures.drag
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.shreddish.ui.Feedback
import app.shreddish.ui.Haptics
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin

/** Part de l'assiette : un repas du jour (portage de `Plate.swift`, spec 035). */
@Immutable
data class PlatePart(
    val id: Int,
    /** Poids de la part (kcal). */
    val weight: Double,
    val tint: Tint,
    val arts: List<String>,
    val state: State,
    /** Lu par TalkBack : « Déjeuner : Poulet, riz et brocolis, 425 kcal, mangé ». */
    val label: String,
) {
    sealed interface State {
        data object Planned : State
        /** Part mangée, 0 à 1. */
        data class Eaten(val fraction: Double) : State
        data object Skipped : State
    }
}

/** Angles d'une part, en degrés depuis le haut. */
data class Slice(val start: Double, val end: Double) {
    val middle get() = (start + end) / 2
    val width get() = end - start

    companion object {
        /** Parts proportionnelles aux kcal, jamais sous 34° : une petite collation reste lisible et touchable. */
        fun plate(weights: List<Double>): List<Slice> {
            if (weights.isEmpty()) return emptyList()
            val minimum = minOf(34.0, 360.0 / weights.size)
            val total = maxOf(weights.sum(), 1.0)
            var widths = weights.map { maxOf(it / total * 360, minimum) }
            val excess = widths.sum() - 360
            val spare = widths.sumOf { it - minimum }
            if (excess > 0 && spare > 0) widths = widths.map { it - excess * (it - minimum) / spare }
            var angle = -60.0
            return widths.map { width -> Slice(angle, angle + width).also { angle += width } }
        }
    }
}

/** Écart d'angle ramené entre −180° et 180°. */
private fun wrap(degrees: Double): Double = ((degrees % 360) + 540) % 360 - 180

/**
 * Assiette du jour : une part par repas, qui tourne au doigt pour servir le repas choisi en bas ; part mangée vidée, coche à la
 * place. Animations réduites : changement direct. Un glissement vertical laisse défiler la page.
 */
@Composable
fun PlateView(parts: List<PlatePart>, selection: Int, select: (Int) -> Unit, modifier: Modifier = Modifier, side: Dp = 300.dp, center: @Composable () -> Unit) {
    val reduce = reduceMotion()
    val view = rememberHapticView()
    val scope = rememberCoroutineScope()
    val unit = side / 300
    val slices = remember(parts.map { it.weight }) { Slice.plate(parts.map { it.weight }) }
    val chosen = parts.indexOfFirst { it.id == selection }.coerceAtLeast(0)
    fun target(index: Int) = slices.getOrNull(index)?.let { 180 - it.middle } ?: 0.0
    val turn = remember { Animatable((target(chosen) - if (reduce) 0 else 70).toFloat()) }
    var dragging by remember { mutableStateOf(false) }
    var arrived by remember { mutableStateOf(false) }
    val chosenPart by rememberUpdatedState(selection)
    val choose by rememberUpdatedState(select)
    val current by rememberUpdatedState(slices)
    val ids by rememberUpdatedState(parts.map { it.id })

    fun nearest(rotation: Double): Int? = current.indices.minByOrNull { abs(wrap(current[it].middle + rotation - 180)) }

    // Repas choisi amené en bas, par le plus court chemin ; première apparition : l'assiette arrive d'un quart de tour.
    LaunchedEffect(selection, slices, dragging) {
        if (dragging || slices.isEmpty()) return@LaunchedEffect
        val goal = turn.value + wrap(target(chosen) - turn.value).toFloat()
        when {
            reduce -> turn.snapTo(goal)
            arrived -> turn.animateTo(goal, spring(dampingRatio = 0.72f, stiffness = 110f))
            else -> { arrived = true; turn.animateTo(goal, spring(dampingRatio = 0.78f, stiffness = 62f)) }
        }
    }
    var first by remember { mutableStateOf(true) }
    LaunchedEffect(selection) { if (first) first = false else Haptics.tick(view) }

    val p = Theme.palette
    val shade = p.shadow.copy(alpha = 0.12f)
    Box(
        modifier.size(side).pointerInput(Unit) {
            val middle = Offset(size.width / 2f, size.height / 2f)
            fun angle(at: Offset) = atan2((at.y - middle.y).toDouble(), (at.x - middle.x).toDouble()) * 180 / PI
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                val start = awaitHorizontalTouchSlopOrCancellation(down.id) { change, _ -> change.consume() } ?: return@awaitEachGesture
                dragging = true
                val tracker = VelocityTracker()
                var last = start.position
                var rotation = turn.value.toDouble()
                drag(start.id) { change ->
                    tracker.addPosition(change.uptimeMillis, change.position)
                    rotation += wrap(angle(change.position) - angle(last))
                    last = change.position
                    if (change.positionChange() != Offset.Zero) change.consume()
                    val shown = rotation.toFloat()
                    scope.launch { turn.snapTo(shown) }
                    nearest(rotation)?.let { if (ids[it] != chosenPart) choose(ids[it]) }
                }
                // Élan : quelques dixièmes de seconde du mouvement, dans le sens de la rotation.
                val momentum = (tracker.calculateVelocity().x / density * (if (last.y > middle.y) -1 else 1) * 0.05f).coerceIn(-120f, 120f)
                nearest(rotation + momentum)?.let { choose(ids[it]) }
                dragging = false
            }
        },
        contentAlignment = Alignment.Center,
    ) {
        Canvas(Modifier.fillMaxSize()) {
            val u = size.width / 300
            drawCircle(shade, 146 * u, Offset(this.center.x, this.center.y + 16 * u))
            drawCircle(p.card, size.width / 2)
            drawCircle(p.line, size.width / 2 - 10 * u, style = Stroke(2 * u))
        }
        parts.forEachIndexed { index, part -> key(part.id) { PlateWedge(part, slices[index], index == chosen, reduce) { turn.value } } }
        parts.forEachIndexed { index, part -> key(part.id) { PlateFoods(part, slices[index], index == chosen, unit, reduce) { turn.value } } }
        parts.forEachIndexed { index, part ->
            key(part.id) {
                val slice = slices[index]
                val radius by animateFloatAsState(if (index == chosen) 104f else 98f, label = "badge")
                Box(
                    Modifier.graphicsLayer {
                        val a = (slice.middle + turn.value) * PI / 180
                        translationX = (radius * unit.toPx() * sin(a)).toFloat()
                        translationY = (-radius * unit.toPx() * cos(a)).toFloat()
                    }.size(84 * unit).tap(pressed = 1f) { select(part.id) }.testTag("platePart-${part.id}")
                        .clearAndSetSemantics {
                            contentDescription = part.label
                            role = androidx.compose.ui.semantics.Role.Button
                            selected = index == chosen
                            onClick { select(part.id); true }
                        },
                    contentAlignment = Alignment.Center,
                ) { PlateBadge(part.state, unit, reduce) }
            }
        }
        Box(Modifier.size(116 * unit).background(p.card, CircleShape).border(1.5.dp, p.line, CircleShape).padding(6 * unit), contentAlignment = Alignment.Center) { center() }
    }
}

/** Fond d'une part d'anneau ; servie, elle s'écarte et se cerne d'encre. */
@Composable
private fun PlateWedge(part: PlatePart, slice: Slice, isServed: Boolean, reduce: Boolean, turn: () -> Float) {
    val planned = part.state == PlatePart.State.Planned
    val alpha by animateFloatAsState(if (planned) 1f else 0.3f, if (reduce) tween(0) else tween(400, if (planned) 0 else 250), label = "wedge")
    val out by animateFloatAsState(if (isServed) 1f else 0f, if (reduce) tween(0) else spring(dampingRatio = 0.55f, stiffness = 250f), label = "served")
    Canvas(Modifier.fillMaxSize()) {
        val u = size.width / 300
        val start = (slice.start + 2.4).toFloat()
        val end = (slice.end - 2.4).toFloat()
        val inset = if (end - start > 12) 2.5f else 0f
        val c = center
        val path = Path().apply {
            arcTo(Rect(c, 131 * u), start - 90, end - start, true)
            arcTo(Rect(c, 66 * u), end - 90 - inset, -(end - start - 2 * inset), false)
            close()
        }
        rotate(turn()) {
            val a = slice.middle * PI / 180
            translate((6 * u * out * sin(a)).toFloat(), (-6 * u * out * cos(a)).toFloat()) {
                drawPath(path, part.tint.soft, alpha)
                if (isServed) drawPath(path, part.tint.ink, alpha * out.coerceIn(0f, 1f), Stroke(3 * u, join = StrokeJoin.Round))
            }
        }
    }
}

private val biteEasing = CubicBezierEasing(0.5f, -0.75f, 0.75f, 0.4f)

/** Aliments d'une part, toujours droits ; mangés, ils gonflent puis disparaissent en tournant, l'un après l'autre. */
@Composable
private fun PlateFoods(part: PlatePart, slice: Slice, isServed: Boolean, unit: Dp, reduce: Boolean, turn: () -> Float) {
    val shown = part.arts.take(if (slice.width >= 72) 3 else if (slice.width >= 46) 2 else 1)
    val eaten = part.state is PlatePart.State.Eaten
    val radius by animateFloatAsState(if (isServed) 105f else 99f, if (reduce) tween(0) else spring(dampingRatio = 0.55f, stiffness = 250f), label = "radius")
    shown.forEachIndexed { index, art ->
        val spread = when (shown.size) { 3 -> listOf(-28.0, 0.0, 28.0)[index]; 2 -> listOf(-16.0, 16.0)[index]; else -> 0.0 }
        val scale = minOf(1.0, slice.width / if (shown.size == 3) 84 else 58)
        val angle = slice.middle + spread * scale
        val bite by animateFloatAsState(
            if (eaten) 0f else 1f,
            if (reduce) tween(0) else if (eaten) tween(460, index * 70, biteEasing) else spring(dampingRatio = 0.6f, stiffness = 220f), label = "bite",
        )
        FoodImage(
            art, 48 * unit * (0.4 + scale * 0.6).coerceIn(0.72, 1.0).toFloat(),
            Modifier.graphicsLayer {
                val a = (angle + turn()) * PI / 180
                val r = (radius - if (spread == 0.0) 2 else 0) * unit.toPx()
                translationX = (r * sin(a)).toFloat()
                translationY = (-r * cos(a)).toFloat()
                scaleX = bite.coerceAtLeast(0f)
                scaleY = bite.coerceAtLeast(0f)
                rotationZ = (1 - bite.coerceIn(0f, 1f)) * 30
                alpha = if (part.state == PlatePart.State.Skipped) 0.3f else 1f
            },
        )
    }
}

private operator fun Int.times(dp: Dp): Dp = dp * this

/** « ½ » dans la coche d'une part entamée. */
fun shortFraction(value: Double) = when (value) { 0.75 -> "¾"; 0.5 -> "½"; 0.25 -> "¼"; else -> "1" }

/** Coche verte (repas mangé, part indiquée) ou croix grise (sauté), posée une fois la part vidée. */
@Composable
private fun PlateBadge(state: PlatePart.State, unit: Dp, reduce: Boolean) {
    val shown = remember { Animatable(if (state == PlatePart.State.Planned) 0f else 1f) }
    var last by remember { mutableStateOf(state) }
    var burst by remember { mutableIntStateOf(0) }
    LaunchedEffect(state) {
        if (state == last) return@LaunchedEffect
        val from = last
        last = state
        if (state == PlatePart.State.Planned) { if (reduce) shown.snapTo(0f) else shown.animateTo(0f, tween(150)); return@LaunchedEffect }
        if (reduce) { shown.snapTo(1f); return@LaunchedEffect }
        if (from == PlatePart.State.Planned) {
            shown.snapTo(0f)
            if (state is PlatePart.State.Eaten) { delay(400); burst += 1 }
        }
        shown.animateTo(1f, spring(dampingRatio = 0.4f, stiffness = 260f))
    }
    val p = Theme.palette
    Box(Modifier.feedbackOn(burst, p.check) { Feedback.BURST }.graphicsLayer { val s = 0.3f + 0.7f * shown.value; scaleX = s; scaleY = s; alpha = shown.value.coerceIn(0f, 1f) }) {
        CapFont(1f) {
            when (state) {
                is PlatePart.State.Eaten -> Box(Modifier.size(40 * unit).background(p.check, CircleShape), contentAlignment = Alignment.Center) {
                    if (state.fraction < 0.99) Text(shortFraction(state.fraction), style = Type.display(19, FontWeight.Bold), color = Color.White) else Ico("check", 24 * unit, tint = Color.White)
                }
                PlatePart.State.Skipped -> Box(Modifier.size(36 * unit).background(p.muted, CircleShape), contentAlignment = Alignment.Center) { Ico("x", 20 * unit, tint = p.card) }
                PlatePart.State.Planned -> Box(Modifier.size(40 * unit))
            }
        }
    }
}

/** Aliment posé dans une assiette immobile : centre et taille en part du côté. */
@Immutable
data class PlateItem(val art: String, val x: Float, val y: Float, val size: Float, val opacity: Float = 1f)

private val spots = listOf(
    listOf(Triple(0.5f, 0.5f, 0.44f)),
    listOf(Triple(0.36f, 0.44f, 0.38f), Triple(0.63f, 0.56f, 0.38f)),
    listOf(Triple(0.33f, 0.56f, 0.36f), Triple(0.55f, 0.32f, 0.34f), Triple(0.66f, 0.6f, 0.34f)),
    listOf(Triple(0.31f, 0.55f, 0.36f), Triple(0.5f, 0.3f, 0.33f), Triple(0.64f, 0.62f, 0.3f), Triple(0.74f, 0.35f, 0.22f)),
    listOf(Triple(0.3f, 0.52f, 0.33f), Triple(0.47f, 0.29f, 0.3f), Triple(0.5f, 0.68f, 0.28f), Triple(0.71f, 0.35f, 0.24f), Triple(0.71f, 0.6f, 0.24f)),
)

/** Aliments répartis dans le creux de l'assiette, le premier devant ; `dimmed` : déjà sortis, estompés. */
fun arrange(arts: List<String>, dimmed: Set<String> = emptySet()): List<PlateItem> {
    val shown = arts.take(5)
    if (shown.isEmpty()) return emptyList()
    return shown.zip(spots[shown.size - 1]) { art, (x, y, size) -> PlateItem(art, x, y, size, if (art in dimmed) 0.25f else 1f) }
}

/** Assiette posée sans interaction : état vide, titre de fiche, attente. `turn` : degrés tournés, l'ombre reste en bas. */
@Composable
fun StillPlate(items: List<PlateItem>, side: Dp = 240.dp, modifier: Modifier = Modifier, turn: () -> Float = { 0f }) {
    val p = Theme.palette
    Box(modifier.size(side).clearAndSetSemantics { }) {
        Canvas(Modifier.fillMaxSize()) {
            drawCircle(p.shadow.copy(alpha = 0.12f), size.width * 0.488f, Offset(center.x, center.y + size.width * 0.046f))
            drawCircle(p.card, size.width / 2)
            drawCircle(p.line, size.width * 0.392f - 1.25.dp.toPx(), style = Stroke(2.5.dp.toPx()))
        }
        Box(Modifier.fillMaxSize().graphicsLayer { rotationZ = turn() }) {
            items.forEach { item ->
                key(item.art) {
                    val reduce = reduceMotion()
                    val shown = remember { Animatable(if (reduce) 1f else 0.4f) }
                    LaunchedEffect(Unit) { shown.animateTo(1f, spring(dampingRatio = 0.6f, stiffness = 300f)) }
                    val opacity by animateFloatAsState(item.opacity, label = "dim")
                    val food = side * item.size
                    FoodImage(item.art, food, Modifier.offset(side * item.x - food / 2, side * item.y - food / 2)
                        .graphicsLayer { scaleX = shown.value; scaleY = shown.value; alpha = opacity * ((shown.value - 0.4f) / 0.6f).coerceIn(0f, 1f) })
                }
            }
        }
    }
}

/** Garde le secteur d'une assiette entamée, depuis le haut (« ¾ »). */
fun Modifier.partOf(fraction: Float): Modifier = if (fraction >= 0.999f) this else drawWithContent {
    val path = Path().apply {
        moveTo(center.x, center.y)
        arcTo(Rect(center, size.width), -90 - 360 * fraction, 360 * fraction, false)
        close()
    }
    drawContext.canvas.save()
    drawContext.canvas.clipPath(path)
    drawContent()
    drawContext.canvas.restore()
}
