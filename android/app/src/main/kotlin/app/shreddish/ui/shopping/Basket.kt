package app.shreddish.ui.shopping

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.ui.Format
import app.shreddish.ui.RollingText
import app.shreddish.ui.Text
import app.shreddish.ui.market.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type

/** Vol d'un article vers le panier : départ au dessin de la ligne, arrivée au panier de la barre (`BasketFlight` iOS). */
class BasketFlight {
    class Food(val art: String, val from: Rect, val to: Rect)

    val foods = mutableStateListOf<Food>()
    /** Article arrivé : le panier sursaute. */
    var landed by mutableIntStateOf(0)
        private set
    /** Place du panier dans la fenêtre. */
    var basket = Rect.Zero

    fun launch(art: String, from: Rect, reduce: Boolean) {
        if (reduce || from.isEmpty || basket.isEmpty) landed++ else foods += Food(art, from, basket)
    }

    fun land(food: Food) { foods -= food; landed++ }
}

/** Articles en vol, au-dessus de la page. */
@Composable
fun FlyingFoods(flight: BasketFlight) {
    var origin by remember { mutableStateOf(Offset.Zero) }
    Box(Modifier.fillMaxSize().onGloballyPositioned { origin = it.positionInWindow() }.clearAndSetSemantics { }) {
        for (food in flight.foods) key(food) {
            val progress = remember { Animatable(0f) }
            LaunchedEffect(Unit) { progress.animateTo(1f, tween(620, easing = CubicBezierEasing(0.4f, 0.1f, 0.5f, 1f))); flight.land(food) }
            // Cloche : l'article monte, retombe dans le panier en rapetissant.
            FoodImage(food.art, with(LocalDensity.current) { food.from.width.toDp() }, Modifier.graphicsLayer {
                val t = progress.value
                val arc = kotlin.math.sin(t * Math.PI).toFloat()
                translationX = food.from.left - origin.x + (food.to.center.x - food.from.center.x) * t
                translationY = food.from.top - origin.y + (food.to.center.y - food.from.center.y) * t * t - 90.dp.toPx() * arc
                scaleX = 1 + 0.25f * arc - 0.55f * t; scaleY = scaleX
                rotationZ = t * 50
                alpha = if (t > 0.92f) (1 - t) / 0.08f else 1f
            })
        }
    }
}

/**
 * Panier posé au-dessus de la barre (`BasketBar` iOS, FR-3511) : articles pris, reste à payer ; tout coché, « Valider les courses » ;
 * validé, la date et « Rouvrir ». Le panier reçoit les articles cochés et sursaute à chacun.
 */
@Composable
fun BasketBar(remaining: Double, checked: Int, total: Int, validatedOn: String?, flight: BasketFlight, validate: () -> Unit, reopen: () -> Unit) = CapFont(1.6f) {
    val p = Theme.palette
    val reduce = reduceMotion()
    val large = LocalDensity.current.fontScale >= 1.6f
    val jump = remember { Animatable(0f) }
    // Déjà arrivés avant l'ouverture de la page : pas de sursaut au retour sur l'onglet.
    val before = remember { flight.landed }
    LaunchedEffect(flight.landed) { if (flight.landed > before && !reduce) { jump.animateTo(1f, tween(100)); jump.animateTo(0f, spring(dampingRatio = 0.4f, stiffness = 500f)) } }
    Row(
        Modifier.fillMaxWidth().wrapContentWidth().widthIn(max = 560.dp).fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp)
            .floatingBackground(34.dp, p.ink).heightIn(min = 68.dp).padding(start = 12.dp, end = 8.dp, top = 6.dp, bottom = 6.dp),
        Arrangement.spacedBy(12.dp), Alignment.CenterVertically,
    ) {
        FoodImage("panier", 50.dp, Modifier.onGloballyPositioned { flight.basket = it.boundsInWindow() }.graphicsLayer {
            scaleX = 1 + 0.16f * jump.value; scaleY = 1 - 0.14f * jump.value; transformOrigin = TransformOrigin(0.5f, 1f)
        })
        val state = if (validatedOn != null) 2 else if (total > 0 && checked == total) 1 else 0
        AnimatedContent(state, Modifier.weight(1f), { fadeIn(tween(200)) togetherWith fadeOut(tween(120)) }, label = "basket") { shown ->
            when (shown) {
                2 -> CapFont(1.3f) { ValidatedRow {
                    Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(1.dp)) {
                        Text(stringResource(R.string.courses_validees), style = Type.body(FontWeight.Bold), color = p.paper)
                        validatedOn?.let { NoteText(it, color = p.paper.copy(alpha = 0.8f)) }
                    }
                    Box(Modifier.tap(onClick = reopen).background(p.paper.copy(alpha = 0.18f), CircleShape).heightIn(min = 46.dp).padding(horizontal = 18.dp).testTag("reopenShopping"), contentAlignment = Alignment.Center) {
                        Text(stringResource(R.string.rouvrir), style = Type.sub(FontWeight.Bold), color = p.paper)
                    }
                } }
                1 -> MarketButton(stringResource(R.string.valider_les_courses), Modifier.testTag("validateShopping"), onClick = validate)
                else -> Row(Modifier.padding(end = 12.dp).semantics(mergeDescendants = true) {}.testTag("remainingCost"), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), Arrangement.spacedBy(6.dp)) {
                        Text(stringResource(R.string.sur_au_panier, checked, total), style = Type.body(FontWeight.Bold), color = p.paper)
                        if (!large) MarketBar(checked.toDouble() / maxOf(total, 1), fill = Color(0xFF3B9157), track = p.paper.copy(alpha = 0.22f), height = 6)
                    }
                    Column(horizontalAlignment = Alignment.End) {
                        NoteText(stringResource(R.string.reste_6813), color = p.paper.copy(alpha = 0.8f))
                        RollingText(Format.cost(remaining), Type.display(21).copy(color = p.paper))
                    }
                }
            }
        }
    }
}

/** Texte puis bouton à droite ; dessous si un mot du texte n'a plus la place (« abgeschlossen » en grande police). */
@Composable
private fun ValidatedRow(content: @Composable () -> Unit) = Layout(content, Modifier.fillMaxWidth()) { (text, button), constraints ->
    val width = constraints.maxWidth
    val gap = 8.dp.roundToPx()
    val side = button.measure(Constraints(maxWidth = width))
    val inline = text.minIntrinsicWidth(Constraints.Infinity) + gap + side.width <= width
    val words = text.measure(Constraints(maxWidth = if (inline) width - gap - side.width else width))
    if (inline) {
        val height = maxOf(words.height, side.height)
        layout(width, height) { words.placeRelative(0, (height - words.height) / 2); side.placeRelative(width - side.width, (height - side.height) / 2) }
    } else {
        layout(width, words.height + gap + side.height) { words.placeRelative(0, 0); side.placeRelative(0, words.height + gap) }
    }
}
