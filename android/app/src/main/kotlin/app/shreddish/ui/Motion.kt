package app.shreddish.ui

import android.os.Build
import android.provider.Settings
import android.view.HapticFeedbackConstants
import android.view.View
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.keyframes
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Mouvement de l'app (portage de `MotionKit.swift` et `ActionFeedback.swift`) : retours d'action, cartes en cascade,
 * jauges qui se remplissent dans un cadre déjà posé, chiffres qui roulent. Rien si les animations sont coupées dans
 * les réglages du système (équivalent de « Réduire les animations »).
 */
@Composable
fun reduceMotion(): Boolean {
    val context = LocalContext.current
    return remember { Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
}

/** Retours haptiques (`sensoryFeedback` iOS). */
object Haptics {
    /** Action réussie : repas mangé, article coché, recette enregistrée, pesée. */
    fun confirm(view: View) {
        view.performHapticFeedback(if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.KEYBOARD_TAP)
    }

    /** Sélection : onglet, plat qui arrive. */
    fun tick(view: View) {
        view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
    }

    /** Refus doux : repas sauté. */
    fun reject(view: View) {
        view.performHapticFeedback(if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.REJECT else HapticFeedbackConstants.LONG_PRESS)
    }
}

/** Accès au `View` pour l'haptique dans un composable. */
@Composable
fun rememberHapticView(): View = LocalView.current

enum class Feedback { BURST, SHAKE }

/**
 * Retour visuel quand `value` change (jamais à la première composition) : `BURST` (symbole qui saute, anneau et
 * éclats autour) ou `SHAKE` (symbole qui secoue la tête). `effect` choisit l'effet selon la nouvelle valeur.
 * `playOnStart` : rejoué dès l'apparition (repas coché depuis la carte du prochain repas, qui devient une ligne).
 */
fun Modifier.feedbackOn(value: Any?, color: Color, playOnStart: Boolean = false, effect: (Any?) -> Feedback?): Modifier = composed {
    val reduce = reduceMotion()
    val scale = remember { Animatable(1f) }
    val angle = remember { Animatable(0f) }
    val burst = remember { Animatable(1f) }
    var first by remember { mutableStateOf(true) }
    LaunchedEffect(value) {
        if (first) { first = false; if (!playOnStart) return@LaunchedEffect }
        if (reduce) return@LaunchedEffect
        when (effect(value)) {
            Feedback.BURST -> {
                launch {
                    scale.animateTo(0.7f, tween(100))
                    scale.animateTo(1.25f, spring(stiffness = Spring.StiffnessMediumLow))
                    scale.animateTo(1f, spring(dampingRatio = 0.45f, stiffness = Spring.StiffnessLow))
                }
                burst.snapTo(0f)
                burst.animateTo(1f, tween(650))
            }
            Feedback.SHAKE -> angle.animateTo(0f, keyframes {
                durationMillis = 380
                -14f at 60; 12f at 140; -8f at 220; 4f at 300
            })
            null -> Unit
        }
    }
    this
        .drawWithContent {
            drawContent()
            val t = burst.value
            if (t < 1f) {
                val radius = size.minDimension / 2
                val center = Offset(size.width / 2, size.height / 2)
                // Anneau qui s'ouvre et s'efface.
                drawCircle(color.copy(alpha = 0.9f * (1 - t)), radius * (0.6f + t), center, style = Stroke(2.5.dp.toPx() * (1 - t / 2)))
                // Huit éclats qui partent puis disparaissent.
                val spread = radius * 0.9f * FastOutSlowInEasing.transform(minOf(t * 1.6f, 1f))
                val alpha = if (t < 0.45f) 1f else (1 - (t - 0.45f) / 0.55f)
                for (i in 0 until 8) {
                    rotate(i * 45f + 22.5f, center) {
                        drawLine(color.copy(alpha = alpha), Offset(center.x, center.y - radius - spread), Offset(center.x, center.y - radius - spread - 7.dp.toPx()), 3.dp.toPx(), StrokeCap.Round)
                    }
                }
            }
        }
        .graphicsLayer { scaleX = scale.value; scaleY = scale.value; rotationZ = angle.value }
}

/** Arrivée en fondu léger, décalée selon le rang (sans mise à l'échelle). */
fun Modifier.cascadeIn(index: Int): Modifier = composed {
    val reduce = reduceMotion()
    val progress = remember { Animatable(if (reduce) 1f else 0f) }
    LaunchedEffect(Unit) {
        if (reduce) return@LaunchedEffect
        delay(index.coerceIn(0, 6) * 45L)
        progress.animateTo(1f, tween(320, easing = FastOutSlowInEasing))
    }
    graphicsLayer { alpha = progress.value; translationY = (1 - progress.value) * 8.dp.toPx() }
}

/** Carte qui s'enfonce légèrement sous le doigt ; `interaction` à passer au `clickable` de la carte. */
fun Modifier.pressScale(interaction: MutableInteractionSource): Modifier = composed {
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(if (pressed && !reduceMotion()) 0.97f else 1f, spring(stiffness = Spring.StiffnessMedium), label = "press")
    graphicsLayer { scaleX = scale; scaleY = scale }
}

/** Jauge posée dès l'affichage, qui se remplit sur place depuis zéro, puis suit la valeur. */
@Composable
fun FillingBar(value: Double, fill: Color, track: Color, height: Int, modifier: Modifier = Modifier) {
    val reduce = reduceMotion()
    var shown by remember { mutableStateOf(reduce) }
    LaunchedEffect(Unit) { shown = true }
    val progress by animateFloatAsState(
        if (shown) value.coerceIn(0.0, 1.0).toFloat() else 0f,
        tween(if (reduce) 0 else 700, easing = FastOutSlowInEasing), label = "fill",
    )
    Canvas(modifier.fillMaxWidth().height(height.dp)) {
        val r = CornerRadius(size.height / 2)
        drawRoundRect(track, cornerRadius = r)
        if (progress > 0f) drawRoundRect(fill, size = Size(maxOf(size.width * progress, size.height), size.height), cornerRadius = r)
    }
}

/** Chiffre qui roule quand il change (`contentTransition(.numericText())`). */
@Composable
fun RollingText(text: String, style: TextStyle, modifier: Modifier = Modifier) {
    // Une ligne, réduite plutôt que coupée en très grande police (« 1 844 k / cal »).
    if (reduceMotion()) { FitText(text, style, modifier, minScale = 0.5f); return }
    // Roulement d'une ligne pleine (l'ancien texte sort en haut pendant que le nouveau entre par le bas, jamais
    // superposés) ; coupé en haut et en bas seulement : un texte plus large n'est jamais rogné (« 4 690 kca »).
    AnimatedContent(
        text, modifier.drawWithContent { clipRect(left = -size.width, right = size.width * 2) { this@drawWithContent.drawContent() } }, label = "rolling",
        transitionSpec = {
            (slideInVertically { it } + fadeIn()) togetherWith (slideOutVertically { -it } + fadeOut()) using
                androidx.compose.animation.SizeTransform(clip = false)
        },
    ) { FitText(it, style, minScale = 0.5f) }
}
