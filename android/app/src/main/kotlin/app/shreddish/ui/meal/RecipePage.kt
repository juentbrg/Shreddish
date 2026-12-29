package app.shreddish.ui.meal

import android.view.WindowManager
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.zIndex
import app.shreddish.R
import app.shreddish.core.AIOutputValidator
import app.shreddish.core.Aisle
import app.shreddish.core.FoodArt
import app.shreddish.core.IngredientDTO
import app.shreddish.core.MealType
import app.shreddish.core.MeasureUnit
import app.shreddish.core.WholeProduce
import app.shreddish.ui.Feedback
import app.shreddish.ui.Format
import app.shreddish.ui.FullScreenDialogProperties
import app.shreddish.ui.FullScreenDialogWindow
import app.shreddish.ui.Haptics
import app.shreddish.ui.LocalBottomInset
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.findActivity
import app.shreddish.ui.market.*
import app.shreddish.ui.reduceMotion
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint
import app.shreddish.ui.theme.Type
import app.shreddish.ui.zoom
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch

/** Contenu d'une page recette (repas ou recette sauvegardée). */
data class RecipeHeader(
    val type: MealType, val subtitle: String, val name: String, val minutes: Int, val costEur: Double,
    val kcal: Double, val proteinG: Double, val carbsG: Double, val fatG: Double, val foods: List<IngredientDTO>,
    /** Étapes rédigées ; vides : `pending` à la place. */
    val steps: List<String>,
)

private enum class RecipeTab { INGREDIENTS, STEPS, NUTRITION }

/**
 * Page recette (portage de `RecipePage`, spec 035) : assiette qui se remplit des ingrédients sortis, onglets épinglés Ingrédients,
 * Étapes, Nutrition ; « Mode cuisine » en bas tant qu'il y a des étapes. Grande fenêtre : tout à l'écran, ingrédients et nutrition à
 * gauche, étapes à droite, sans onglets. `ingredients` reçoit les coches de la mise en place, gardées par la page.
 */
@Composable
fun RecipePage(
    header: RecipeHeader, back: () -> Unit, actions: @Composable RowScope.() -> Unit = {}, top: @Composable ColumnScope.() -> Unit = {},
    /** Zoom depuis la carte du repas (`navigationTransition(.zoom)` iOS). */
    zoomKey: String? = null,
    ingredients: @Composable ColumnScope.(Set<Int>, (Set<Int>) -> Unit) -> Unit, pending: @Composable ColumnScope.() -> Unit, bottom: @Composable ColumnScope.() -> Unit = {},
) {
    var tab by rememberSaveable { mutableStateOf(RecipeTab.INGREDIENTS) }
    var done by rememberSaveable { mutableStateOf(setOf<Int>()) }
    var ready by rememberSaveable { mutableStateOf(setOf<Int>()) }
    var cooking by rememberSaveable { mutableStateOf(false) }
    val scroll = rememberScrollState()
    val view = rememberHapticView()
    val wide = isWide()
    val width = if (wide) 1080.dp else ReadableWidth
    val tint = Theme.palette.of(header.type)
    var pinnedHeight by remember { mutableIntStateOf(0) }
    var tabsTop by remember { mutableIntStateOf(Int.MAX_VALUE) }
    val density = LocalDensity.current
    val barHeight = WindowInsets.statusBars.getTop(density) + with(density) { 56.dp.roundToPx() }

    @Composable fun ColumnScope.steps() {
        if (header.steps.isEmpty()) pending() else RecipeSteps(header.steps, done) { done = it }
    }
    @Composable fun nutrition() = RecipeNutrition(header.kcal, header.proteinG, header.carbsG, header.fatG, header.costEur)

    Box(Modifier.fillMaxSize().let { if (zoomKey != null) it.zoom(zoomKey, 0.dp) else it }.background(Theme.palette.paper)) {
        Column(Modifier.fillMaxSize().verticalScroll(scroll)) {
            RecipePlate(header.name, header.foods, tint, ready)
            Column(Modifier.marketColumn(width).padding(top = 6.dp), Arrangement.spacedBy(8.dp)) {
                Text(header.subtitle, style = Type.sub(FontWeight.Bold), color = tint.ink)
                Text(header.name, Modifier.semantics { heading() }.testTag("mealName"), style = Type.display(32), color = Theme.palette.ink)
                Wrap(spacing = 16.dp) {
                    Fact("clock", Format.shortDuration(header.minutes))
                    Fact("euro", Format.cost(header.costEur))
                    Fact("flame", Format.kcal(header.kcal))
                }
                Column(Modifier.padding(top = 6.dp), Arrangement.spacedBy(12.dp), content = top)
            }
            // Onglets : collés sous la barre une fois passés.
            if (!wide) Box(Modifier.zIndex(1f).padding(top = 10.dp).onGloballyPositioned { tabsTop = it.positionInParent().y.roundToInt() }) {
                val paper = Theme.palette.paper
                Box(Modifier.offset { IntOffset(0, maxOf(0, scroll.value + barHeight - tabsTop)) }.fillMaxWidth().drawBehind { if (scroll.value + barHeight > tabsTop) drawRect(paper) }) {
                    SegmentBar(
                        listOf(
                            Segment(RecipeTab.INGREDIENTS, stringResource(R.string.ingredients_e753), "recipeTab-ingredients"), Segment(RecipeTab.STEPS, stringResource(R.string.etapes), "recipeTab-steps"),
                            Segment(RecipeTab.NUTRITION, stringResource(R.string.nutrition), "recipeTab-nutrition"),
                        ), tab, Modifier.marketColumn().padding(vertical = 6.dp),
                    ) { tab = it }
                }
            }
            Column(Modifier.marketColumn(width).padding(top = 12.dp, bottom = 28.dp + LocalBottomInset.current + with(density) { pinnedHeight.toDp() }), Arrangement.spacedBy(18.dp)) {
                if (wide) Row(Modifier.padding(top = 8.dp), Arrangement.spacedBy(36.dp)) {
                    Column(Modifier.weight(1f), Arrangement.spacedBy(16.dp)) {
                        SectionHead(stringResource(R.string.ingredients_e753))
                        ingredients(ready) { ready = it }
                        SectionHead(stringResource(R.string.nutrition), Modifier.padding(top = 12.dp))
                        nutrition()
                    }
                    Column(Modifier.weight(1f), Arrangement.spacedBy(16.dp)) {
                        SectionHead(stringResource(R.string.etapes))
                        steps()
                    }
                } else AnimatedContent(tab, transitionSpec = { fadeIn(tween(200)) + slideInVertically(tween(200)) { it / 30 } togetherWith fadeOut(tween(90)) }, label = "onglet") { current ->
                    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                        when (current) {
                            RecipeTab.INGREDIENTS -> ingredients(ready) { ready = it }
                            RecipeTab.STEPS -> steps()
                            RecipeTab.NUTRITION -> nutrition()
                        }
                    }
                }
                Column(Modifier.fillMaxWidth().wrapContentWidth().widthIn(max = ReadableWidth), Arrangement.spacedBy(10.dp), content = bottom)
            }
        }
        PageBar(header.name, back, scroll, tint, threshold = 250.dp, actions = actions)
        if (header.steps.isNotEmpty() && (wide || tab != RecipeTab.NUTRITION)) PinnedAction(Modifier.align(Alignment.BottomCenter).onSizeChanged { pinnedHeight = it.height }, width) {
            MarketButton(
                if (done.isEmpty()) stringResource(R.string.mode_cuisine) else stringResource(R.string.reprendre_a_l_etape, minOf(done.size + 1, header.steps.size)),
                Modifier.testTag("cookingMode"), art = "casserole",
            ) { Haptics.tick(view); cooking = true }
        }
    }
    if (cooking) CookingMode(header.steps, header.foods, header.name, header.steps.indices.firstOrNull { it !in done } ?: 0) { finished ->
        done = done + finished
        cooking = false
    }
}

/** Assiette posée sur le bord du champ de couleur ; dès le premier ingrédient sorti, les autres s'effacent. */
@Composable
private fun RecipePlate(name: String, foods: List<IngredientDTO>, tint: Tint, ready: Set<Int>) {
    val reduce = reduceMotion()
    val view = rememberHapticView()
    val scope = rememberCoroutineScope()
    val arts = rememberArts(name, foods, 5)
    val out = remember(foods, ready) { ready.mapNotNull { foods.getOrNull(it) }.map { FoodArt.art(it.name, it.aisle) }.toSet() }
    val turn = remember { Animatable(0f) }
    val served = remember { Animatable(if (reduce) 1f else 0.86f) }
    LaunchedEffect(Unit) { served.animateTo(1f, spring(dampingRatio = 0.6f, stiffness = 300f)) }
    Box(Modifier.fillMaxWidth().clearAndSetSemantics { }) {
        Column(Modifier.matchParentSize().padding(bottom = 34.dp)) {
            Box(Modifier.weight(1f).fillMaxWidth().background(tint.soft))
            FieldEdge(tint)
        }
        StillPlate(
            arrange(arts, if (out.isEmpty()) emptySet() else arts.toSet() - out), 232.dp,
            Modifier.align(Alignment.Center).statusBarsPadding().padding(top = 14.dp, bottom = 14.dp).graphicsLayer { scaleX = served.value; scaleY = served.value }
                .pointerInput(reduce) {
                    detectTapGestures {
                        if (reduce) return@detectTapGestures
                        Haptics.tick(view)
                        scope.launch { turn.animateTo(turn.targetValue + 360f, spring(dampingRatio = 0.75f, stiffness = 50f)) }
                    }
                },
        ) { turn.value }
    }
}

@Composable
private fun Fact(icon: String, text: String) = Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
    Ico(icon, 19.dp, tint = Theme.palette.muted)
    Text(text, style = Type.sub(FontWeight.SemiBold), color = Theme.palette.ink)
}

/** Couleur de la pastille d'un rayon (`Aisle.dotColor` iOS). */
@Composable
fun aisleColor(aisle: Aisle): Color {
    val dark = Theme.palette.paper.luminance() < 0.5f
    fun pick(light: Long, darkHex: Long) = Color(0xFF000000 or if (dark) darkHex else light)
    return when (aisle) {
        Aisle.FRUITS_LEGUMES -> pick(0xD9A441, 0xE9C27A)
        Aisle.VIANDE_POISSON -> Theme.palette.tomato
        Aisle.CREMERIE -> pick(0x4E7BA6, 0x8DB4DA)
        Aisle.EPICERIE -> Theme.palette.wheatInk
        Aisle.SURGELES -> pick(0x3E8FB0, 0x7CC3DE)
        Aisle.BOULANGERIE -> pick(0xB07A2E, 0xDDAA62)
        Aisle.AUTRE -> Theme.palette.muted
    }
}

@Composable
fun aisleLabel(aisle: Aisle) = stringResource(
    when (aisle) {
        Aisle.FRUITS_LEGUMES -> R.string.fruits_et_legumes; Aisle.VIANDE_POISSON -> R.string.viande_et_poisson
        Aisle.CREMERIE -> R.string.cremerie; Aisle.EPICERIE -> R.string.epicerie; Aisle.SURGELES -> R.string.surgeles
        Aisle.BOULANGERIE -> R.string.boulangerie; Aisle.AUTRE -> R.string.autre
    },
)

/** « 250 g », « 1,2 kg », « × 2 ». */
@Composable
fun quantityText(value: Double, unit: MeasureUnit): String = when (unit) {
    MeasureUnit.G -> if (value >= 1000) stringResource(R.string.kg, Format.number(value / 1000, 2)) else "${Math.round(value)}\u00A0g"
    MeasureUnit.ML -> if (value >= 1000) stringResource(R.string.l_f53d, Format.number(value / 1000, 2)) else "${Math.round(value)}\u00A0ml"
    MeasureUnit.PIECE -> stringResource(R.string.texte_07a0, Format.number(value))
}

/** Part d'un fruit ou légume : « ½ pièce », « 1 ½ pièce ». */
@Composable
fun piecesText(count: Double): String {
    val whole = count.toInt()
    val half = count - whole >= 0.5
    return stringResource(R.string.piece_ea93, if (whole == 0) "½" else if (half) "$whole ½" else "$whole")
}

/** Ingrédients en tuiles à cocher pour la mise en place ; appui long : bannir (`IngredientGrid` iOS). */
@Composable
fun IngredientGrid(ingredients: List<IngredientDTO>, owned: List<String>, ready: Set<Int>, change: (Set<Int>) -> Unit, onBan: ((String) -> Unit)? = null) {
    val view = rememberHapticView()
    // Tous les ingrédients sortis : confirmation.
    val allOut = ingredients.isNotEmpty() && ready.size == ingredients.size
    var wasOut by remember { mutableStateOf(allOut) }
    LaunchedEffect(allOut) { if (allOut && !wasOut) Haptics.confirm(view); wasOut = allOut }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(
            if (ready.isEmpty()) stringResource(R.string.touche_ce_que_tu_as_sorti) else stringResource(R.string.sur_sortis, ready.size, ingredients.size),
            Modifier.padding(horizontal = 4.dp), style = Type.sub(FontWeight.Bold), color = if (ready.isEmpty()) Theme.palette.muted else Theme.palette.ink,
        )
        TileGrid(150.dp) {
            ingredients.forEachIndexed { index, ingredient ->
                IngredientTile(ingredient, AIOutputValidator.isOwnedSupplement(ingredient.name, owned), index in ready, "ingredient-$index", onBan?.let { ban -> { ban(ingredient.name) } }) {
                    Haptics.tick(view)
                    change(if (index in ready) ready - index else ready + index)
                }
            }
        }
        if (onBan != null) NoteText(stringResource(R.string.appui_long_sur_un_ingredient_pour_ne), Modifier.padding(horizontal = 4.dp))
    }
}

@Composable
private fun IngredientTile(ingredient: IngredientDTO, isOwned: Boolean, isReady: Boolean, tag: String, ban: (() -> Unit)?, toggle: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    val p = Theme.palette
    val never = stringResource(R.string.ne_plus_jamais_proposer)
    val fill by animateColorAsState(if (isReady) p.leaf.soft else p.card, tween(180), label = "tile")
    Box {
        Column(
            Modifier.fillMaxSize().semantics {
                selected = isReady
                if (ban != null) customActions = listOf(CustomAccessibilityAction(never) { ban(); true })
            }.tap(pressed = 0.95f, onLongClick = ban?.let { { menu = true } }, onClick = toggle).cardBackground(24.dp, fill).heightIn(min = 150.dp).padding(14.dp).testTag(tag),
            Arrangement.spacedBy(2.dp),
        ) {
            Row(Modifier.fillMaxWidth().padding(bottom = 6.dp), Arrangement.SpaceBetween) {
                FoodImage(remember(ingredient.name, ingredient.aisle) { FoodArt.art(ingredient.name, ingredient.aisle) }, 50.dp)
                CheckCircle(isReady)
            }
            Text(WholeProduce.pieces(ingredient)?.let { piecesText(it) } ?: quantityText(ingredient.quantity, ingredient.measureUnit ?: MeasureUnit.G), style = Type.display(22), color = p.ink)
            Text(ingredient.name, style = Type.sub(FontWeight.SemiBold), color = p.ink)
            NoteText(if (isOwned) stringResource(R.string.possede) else Format.cost(ingredient.costEur), color = if (isOwned) p.leaf.ink else p.muted)
        }
        if (ban != null) MarketMenu(menu, { menu = false }) { MenuItem(never, icon = "ban", danger = true) { menu = false; ban() } }
    }
}

/** Étapes : frise à cocher, étape en cours mise en avant (`RecipeSteps` iOS). */
@Composable
fun RecipeSteps(steps: List<String>, done: Set<Int>, onChange: (Set<Int>) -> Unit) {
    val current = steps.indices.firstOrNull { it !in done }
    // Toutes les étapes faites : confirmation (une fois par passage à « tout fait »).
    val view = rememberHapticView()
    val allDone = steps.isNotEmpty() && steps.indices.all { it in done }
    var wasDone by remember { mutableStateOf(allDone) }
    LaunchedEffect(allDone) { if (allDone && !wasDone) Haptics.confirm(view); wasDone = allDone }
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text(
            if (done.isEmpty()) stringResource(R.string.touche_une_etape_une_fois_faite) else stringResource(R.string.sur_faites, done.size, steps.size),
            Modifier.padding(horizontal = 4.dp), style = Type.sub(FontWeight.Bold), color = if (done.isEmpty()) Theme.palette.muted else Theme.palette.ink,
        )
        Column(Modifier.testTag("recipeSteps")) {
            steps.forEachIndexed { index, step ->
                TimelineStep(index + 1, step, index in done, index == current, index == steps.size - 1) { onChange(if (index in done) done - index else done + index) }
            }
        }
    }
}

/** Étape d'une frise : pastille numérotée puis cochée, trait jusqu'à la suivante. */
@Composable
fun TimelineStep(number: Int, text: String, isDone: Boolean, isCurrent: Boolean, isLast: Boolean, modifier: Modifier = Modifier, toggle: () -> Unit) {
    val p = Theme.palette
    val view = rememberHapticView()
    val line = if (isDone) p.check.copy(alpha = 0.45f) else p.line
    val fill by animateColorAsState(if (isDone) p.check else if (isCurrent) p.accent else p.well, tween(180), label = "step")
    Row(
        modifier.fillMaxWidth().semantics { selected = isDone }.tap(pressed = 0.98f) { if (!isDone) Haptics.tick(view); toggle() }
            .drawBehind {
                if (isLast) return@drawBehind
                val x = 18.dp.toPx()
                drawLine(line, Offset(x, 40.dp.toPx()), Offset(x, size.height - 4.dp.toPx()), 3.dp.toPx(), StrokeCap.Round)
            },
        Arrangement.spacedBy(14.dp),
    ) {
        Box(Modifier.size(36.dp).feedbackOn(isDone, p.check) { if (it == true) Feedback.BURST else null }.background(fill, CircleShape), contentAlignment = Alignment.Center) {
            CapFont(1.2f) {
                if (isDone) Ico("check", 20.dp, tint = Color.White) else Text("$number", style = Type.sub(FontWeight.Bold), color = if (isCurrent) p.onAccent else p.ink)
            }
        }
        Text(
            text, Modifier.weight(1f).heightIn(min = 36.dp).padding(top = 6.dp, bottom = if (isLast) 0.dp else 30.dp), style = Type.body(if (isCurrent) FontWeight.Bold else FontWeight.Normal),
            color = if (isDone) p.muted else p.ink,
        )
    }
}

/** Onglet Nutrition : kcal de la portion, part de chaque macro en ligne pleine, coût. */
@Composable
fun RecipeNutrition(kcal: Double, proteinG: Double, carbsG: Double, fatG: Double, costEur: Double) {
    val shares = Format.percentShares(listOf(proteinG * 4, carbsG * 4, fatG * 9))
    val p = Theme.palette
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(Modifier.padding(horizontal = 4.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(6.dp)) {
            Text(Format.number(kcal, 0), Modifier.alignByBaseline(), style = Type.display(52), color = p.ink)
            Text(stringResource(R.string.kcal_ta_portion), Modifier.alignByBaseline(), style = Type.body(), color = p.muted)
        }
        MacroShare(stringResource(R.string.proteines_3171), proteinG, shares[0], p.protein, 0)
        MacroShare(stringResource(R.string.glucides_5e60), carbsG, shares[1], p.carbs, 70)
        MacroShare(stringResource(R.string.lipides_ad09), fatG, shares[2], p.fat, 140)
        Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp).padding(top = 6.dp).semantics(mergeDescendants = true) {}, verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(R.string.cout_de_la_portion), Modifier.weight(1f), style = Type.body(), color = p.ink)
            Text(Format.cost(costEur), style = Type.display(20), color = p.ink)
        }
        FrancePriceNote()
        NoteText(stringResource(R.string.valeurs_ciqual_anses_estimations_pas_un_avis), Modifier.padding(horizontal = 4.dp))
    }
}

/** « Prix : estimation France », hors de la zone euro française (`FrancePriceNote` iOS). */
@Composable
fun FrancePriceNote(modifier: Modifier = Modifier) {
    if (Format.pricesAreForeign) NoteText(stringResource(R.string.prix_estimation_france), modifier.padding(horizontal = 4.dp).testTag("francePriceNote"))
}

/** Macro : ligne remplie selon sa part des kcal. */
@Composable
private fun MacroShare(title: String, grams: Double, share: Int, tint: Tint, delay: Int) {
    val reduce = reduceMotion()
    val fill = remember { Animatable(if (reduce) 1f else 0f) }
    LaunchedEffect(Unit) { kotlinx.coroutines.delay(delay.toLong()); fill.animateTo(1f, spring(dampingRatio = 0.85f, stiffness = 90f)) }
    Row(
        Modifier.fillMaxWidth().cardBackground(22.dp).clip(RoundedCornerShape(22.dp)).drawBehind {
            val least = 44.dp.toPx()
            drawRoundRect(tint.soft, size = Size(least + (maxOf(least, size.width * share / 100f) - least) * fill.value, size.height), cornerRadius = CornerRadius(22.dp.toPx()))
        }.heightIn(min = 60.dp).padding(horizontal = 18.dp, vertical = 8.dp).semantics(mergeDescendants = true) {},
        Arrangement.spacedBy(10.dp), Alignment.CenterVertically,
    ) {
        Text(title, Modifier.weight(1f), style = Type.body(FontWeight.Bold), color = tint.ink)
        Text(Format.grams(grams), style = Type.display(22), color = Theme.palette.ink)
        NoteText(Format.percent(share / 100.0), Modifier.widthIn(min = 40.dp), align = TextAlign.End)
    }
}

/** Mode cuisine : pile de cartes, une étape à la fois en grand, au doigt ou aux boutons ; écran gardé allumé (`CookingModeView`). */
@Composable
fun CookingMode(steps: List<String>, foods: List<IngredientDTO>, title: String, start: Int, onClose: (Set<Int>) -> Unit) {
    val pager = rememberPagerState(initialPage = start) { steps.size }
    val scope = rememberCoroutineScope()
    val view = rememberHapticView()
    val reduce = reduceMotion()
    val activity = LocalContext.current.findActivity()
    DisposableEffect(Unit) {
        activity?.window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        onDispose { activity?.window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) }
    }
    val index = pager.currentPage
    LaunchedEffect(pager) { snapshotFlow { pager.currentPage }.drop(1).collect { Haptics.tick(view) } }
    fun close(upTo: Int) = onClose((0 until minOf(upTo, steps.size)).toSet())
    val action = Theme.palette.action
    Dialog(onDismissRequest = { close(index) }, properties = FullScreenDialogProperties) {
        // Plein écran réel : barre d'état et barre de navigation (trois boutons) ne recouvrent ni le titre ni les boutons.
        FullScreenDialogWindow()
        Column(Modifier.fillMaxSize().background(Theme.palette.protein.soft).safeDrawingPadding().padding(vertical = 16.dp), Arrangement.spacedBy(18.dp)) {
            Row(Modifier.marketColumn(800.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(9.dp)) {
                    Text(title.ifEmpty { stringResource(R.string.mode_cuisine) }, style = Type.sub(FontWeight.Bold), color = action.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    val position = stringResource(R.string.etape_sur, index + 1, steps.size)
                    Row(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = position }, Arrangement.spacedBy(5.dp)) {
                        steps.indices.forEach { Box(Modifier.weight(1f).height(7.dp).background(action.ink.copy(alpha = if (it <= index) 1f else 0.25f), CircleShape)) }
                    }
                }
                RoundButton(stringResource(R.string.fermer), "x", Modifier.testTag("closeCookingMode"), side = 50.dp) { close(index) }
            }
            HorizontalPager(pager, Modifier.weight(1f).marketPager().testTag("currentStep"), contentPadding = PaddingValues(horizontal = 20.dp), pageSpacing = 14.dp) { position ->
                Column(
                    Modifier.fillMaxSize().graphicsLayer {
                        val phase = ((pager.currentPage - position) + pager.currentPageOffsetFraction).coerceIn(-1f, 1f)
                        if (!reduce) { rotationZ = -phase * 3; val scale = 1f - 0.06f * abs(phase); scaleX = scale; scaleY = scale; transformOrigin = TransformOrigin(0.5f, 1f) }
                    }.cardBackground(36.dp).clip(RoundedCornerShape(36.dp)).verticalScroll(rememberScrollState()).padding(26.dp),
                    Arrangement.spacedBy(20.dp),
                ) {
                    val cited = remember(steps, foods) { FoodArt.cited(steps[position], foods) }
                    Text("${position + 1}", Modifier.clearAndSetSemantics { }, style = Type.display(72), color = action.ink)
                    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp).bob(), Arrangement.spacedBy(18.dp, Alignment.CenterHorizontally)) {
                        (if (cited.size < 2) cited + "casserole" else cited).forEach { FoodImage(it, 118.dp) }
                    }
                    Text(steps[position], style = Type.display(30, FontWeight.Bold), color = Theme.palette.ink)
                }
            }
            Row(Modifier.marketColumn(800.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                RoundButton(stringResource(R.string.precedente), "left", side = 62.dp, enabled = index > 0) { scope.launch { pager.animateScrollToPage(index - 1) } }
                val last = index == steps.size - 1
                MarketButton(if (last) stringResource(R.string.termine) else stringResource(R.string.etape_suivante), Modifier.weight(1f).testTag("nextStep"), kind = ButtonKind.Tinted(action)) {
                    if (last) close(steps.size) else scope.launch { pager.animateScrollToPage(index + 1) }
                }
            }
        }
    }
}

/** Grande fenêtre : étape en grand dans une colonne centrée, pas sur toute la largeur. */
private fun Modifier.marketPager() = fillMaxWidth().wrapContentWidth().widthIn(max = 800.dp).fillMaxWidth()
