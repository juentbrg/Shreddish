package app.shreddish.ui.targets

import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import app.shreddish.ui.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.RollingText
import app.shreddish.ui.market.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import kotlin.math.cos
import kotlin.math.sin

/** Milieu et pas du cadran : toutes les pesées du mois tiennent entre les bords. */
class DialAxis(values: List<Double>, current: Double) {
    val center: Double
    val step: Double

    init {
        val low = values.minOrNull() ?: current
        val high = values.maxOrNull() ?: current
        center = Math.rint((low + high) / 2)
        val reach = maxOf(high - center, center - low)
        step = listOf(1.0, 2.0, 5.0, 10.0).firstOrNull { it * 4 >= reach } ?: 20.0
    }
}

/** Dépassement du plateau sous le cadran. */
val DialOverhang = 84.dp

/**
 * Cadran de la balance de marché : graduations par kilo, aiguille qui suit le poids montré, plateau blanc posé sur le bord de la
 * page (spec 035). `value` nul : profil incomplet.
 */
@Composable
fun ScaleDial(center: Double, value: Double?, caption: String, modifier: Modifier = Modifier, step: Double = 1.0) = CapFont(1f) {
    val p = Theme.palette
    val reduce = reduceMotion()
    // 20° par grande graduation, bloquée au bord du cadran ; part de la gauche à l'ouverture.
    var isShown by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { isShown = true }
    val target = if (value == null || !isShown) -80.0 else ((value - center) / step * 20).coerceIn(-82.0, 82.0)
    val angle = animateFloatAsState(target.toFloat(), if (reduce) snap() else spring(dampingRatio = 0.55f, stiffness = 80f), label = "needle")
    val measurer = rememberTextMeasurer()
    val ink = if (value == null) p.muted else p.leaf.ink
    val style = Type.display(14, FontWeight.Bold).copy(color = ink)
    val spoken = if (value == null) stringResource(R.string.poids_inconnu) else "${stringResource(R.string.poids)}, ${Format.number(value)} kg, $caption"
    Box(modifier.widthIn(max = 460.dp).fillMaxWidth().aspectRatio(402f / 196f).clearAndSetSemantics { contentDescription = spoken; this[SemanticsProperties.TestTag] = "scaleDial" }) {
        // Dessin de référence : 402 × 196 points, centre en bas au milieu.
        // Fond dans son calque, retracé seulement s'il change ; l'aiguille tourne dans le sien.
        Canvas(Modifier.fillMaxSize().graphicsLayer { }) {
            val scale = size.width / 402
            val origin = Offset(size.width / 2, size.height)
            fun arc(radius: Float) = Offset(origin.x - radius * scale, origin.y - radius * scale) to Size(2 * radius * scale, 2 * radius * scale)
            arc(192f).let { (at, side) -> drawArc(p.card, 180f, 180f, true, at, side) }
            arc(184f).let { (at, side) -> drawArc(p.line, 180f, 180f, false, at, side, style = Stroke(2.dp.toPx())) }
            for (index in 0..40) {
                val isMajor = index % 5 == 0
                val radians = Math.toRadians(index * 4.0 - 170)
                fun point(radius: Float) = Offset(origin.x + radius * scale * cos(radians).toFloat(), origin.y + radius * scale * sin(radians).toFloat())
                drawLine(ink.copy(alpha = if (isMajor) 1f else 0.45f), point(176f), point(if (isMajor) 156f else 165f), (if (isMajor) 3.5f else 2f) * scale, StrokeCap.Round)
                if (!isMajor) continue
                val label = measurer.measure(Format.number(center + (index / 5 - 4) * step), style)
                val at = point(137f)
                drawText(label, topLeft = Offset(at.x - label.size.width / 2, at.y - label.size.height / 2))
            }
        }
        Canvas(Modifier.fillMaxSize().graphicsLayer { rotationZ = angle.value; transformOrigin = TransformOrigin(0.5f, 1f) }) {
            val scale = size.width / 402
            val origin = Offset(size.width / 2, size.height)
            val needle = Path().apply {
                moveTo(origin.x - 4.5f * scale, origin.y)
                lineTo(origin.x, origin.y - 152 * scale)
                lineTo(origin.x + 4.5f * scale, origin.y)
                close()
            }
            drawPath(needle, p.accent)
        }
        val plate = RoundedCornerShape(topStart = 100.dp, topEnd = 100.dp, bottomEnd = 40.dp, bottomStart = 40.dp)
        Column(
            Modifier.align(Alignment.BottomCenter).offset(y = DialOverhang).size(206.dp, 148.dp).shadow(16.dp, plate, ambientColor = p.shadow, spotColor = p.shadow)
                .background(p.card, plate).padding(horizontal = 22.dp).padding(top = 20.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            if (value != null) {
                FitText(caption, Type.note(FontWeight.SemiBold), color = p.muted)
                RollingText(Format.number(value), Type.display(50).copy(color = p.ink))
                Text("kg", style = Type.note(), color = p.muted)
            } else Text("?", Modifier.padding(top = 14.dp), style = Type.display(54), color = p.muted)
        }
    }
}
