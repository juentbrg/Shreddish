package app.shreddish.ui.meal

import app.shreddish.ui.zoom
import app.shreddish.ui.week.mealTypeInk
import androidx.compose.material.icons.automirrored.outlined.ArrowBackIos
import androidx.compose.material.icons.filled.SoupKitchen
import app.shreddish.ui.Feedback
import app.shreddish.ui.feedbackOn
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.Haptics
import app.shreddish.ui.findActivity
import android.view.WindowManager
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.outlined.ArrowBack
import androidx.compose.material.icons.outlined.Check
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Euro
import androidx.compose.material.icons.outlined.LocalFireDepartment
import androidx.compose.material.icons.outlined.OutdoorGrill
import androidx.compose.material.icons.outlined.Timer
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import app.shreddish.R
import app.shreddish.core.AIOutputValidator
import app.shreddish.core.Aisle
import app.shreddish.core.AisleClassifier
import app.shreddish.core.IngredientDTO
import app.shreddish.core.MeasureUnit
import app.shreddish.core.MealType
import app.shreddish.core.WholeProduce
import app.shreddish.ui.Format
import app.shreddish.ui.PillButton
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.week.MealTile
import kotlinx.coroutines.launch

/** Contenu d'une page recette (repas ou recette sauvegardée). */
data class RecipeHeader(
    val type: MealType, val subtitle: String, val name: String, val minutes: Int, val costEur: Double,
    val kcal: Double, val proteinG: Double, val carbsG: Double, val fatG: Double, val ingredientCount: Int,
    /** Étapes rédigées ; vides : `pending` à la place. */
    val steps: List<String>,
)

private enum class RecipeTab { INGREDIENTS, STEPS, NUTRITION }

/**
 * Page recette en onglets (portage de `RecipePage`) : en-tête, onglets Ingrédients, Étapes, Nutrition, « Mode cuisine »
 * en bas tant qu'il y a des étapes.
 */
@Composable
fun RecipePage(
    header: RecipeHeader, back: () -> Unit, actions: @Composable () -> Unit = {}, top: @Composable ColumnScope.() -> Unit = {},
    /** Zoom depuis la carte du repas (`navigationTransition(.zoom)` iOS). */
    zoomKey: String? = null,
    ingredients: @Composable ColumnScope.() -> Unit, pending: @Composable ColumnScope.() -> Unit, bottom: @Composable ColumnScope.() -> Unit = {},
) {
    var tab by rememberSaveable { mutableStateOf(RecipeTab.INGREDIENTS) }
    var done by rememberSaveable { mutableStateOf(setOf<Int>()) }
    var cooking by rememberSaveable { mutableStateOf(false) }
    Box(Modifier.fillMaxSize().let { if (zoomKey != null) it.zoom(zoomKey, 0.dp) else it }.background(Theme.palette.paper)) {
        Column(Modifier.fillMaxSize()) {
            // Barre d'outils iOS : retour rond, actions groupées dans une capsule.
            Row(Modifier.fillMaxWidth().height(56.dp).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
                app.shreddish.ui.CircleButton(Icons.AutoMirrored.Outlined.ArrowBackIos, stringResource(R.string.android_back), Modifier.testTag("back"), tint = Theme.palette.ink, onClick = back)
                Spacer(Modifier.weight(1f))
                app.shreddish.ui.CircleCluster { actions() }
            }
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(bottom = 96.dp + app.shreddish.ui.LocalBottomInset.current), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Column(Modifier.padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                        MealTile(header.type, 44)
                        Text(header.subtitle, style = MaterialTheme.typography.labelMedium.copy(fontSize = 15.sp), fontWeight = FontWeight.Bold, color = mealTypeInk(header.type))
                    }
                    Text(header.name, style = MaterialTheme.typography.headlineMedium, color = Theme.palette.ink, modifier = Modifier.testTag("mealName"))
                    Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        Fact(Icons.Outlined.Timer, Format.shortDuration(header.minutes))
                        Fact(Icons.Outlined.Euro, Format.cost(header.costEur))
                        Fact(Icons.Outlined.LocalFireDepartment, Format.kcal(header.kcal))
                    }
                    top()
                }
                Row(Modifier.padding(horizontal = 20.dp).fillMaxWidth().height(androidx.compose.foundation.layout.IntrinsicSize.Min).background(Theme.palette.card, RoundedCornerShape(50)).padding(4.dp), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    val view = rememberHapticView()
                    fun select(target: RecipeTab) { if (tab != target) Haptics.tick(view); tab = target }
                    TabButton(stringResource(R.string.ingredients_e753), header.ingredientCount, tab == RecipeTab.INGREDIENTS, "recipeTab-ingredients") { select(RecipeTab.INGREDIENTS) }
                    TabButton(stringResource(R.string.etapes), header.steps.size.takeIf { it > 0 }, tab == RecipeTab.STEPS, "recipeTab-steps") { select(RecipeTab.STEPS) }
                    TabButton(stringResource(R.string.nutrition), null, tab == RecipeTab.NUTRITION, "recipeTab-nutrition") { select(RecipeTab.NUTRITION) }
                }
                AnimatedContent(tab, label = "onglet") { current ->
                    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                        when (current) {
                            RecipeTab.INGREDIENTS -> ingredients()
                            RecipeTab.STEPS -> if (header.steps.isEmpty()) pending() else RecipeSteps(header.steps, done) { done = it }
                            RecipeTab.NUTRITION -> RecipeNutrition(header.kcal, header.proteinG, header.carbsG, header.fatG, header.costEur)
                        }
                    }
                }
                bottom()
            }
        }
        if (header.steps.isNotEmpty() && tab != RecipeTab.NUTRITION) {
            PillButton(
                if (done.isEmpty()) stringResource(R.string.mode_cuisine) else stringResource(R.string.reprendre_a_l_etape, minOf(done.size + 1, header.steps.size)),
                Modifier.align(Alignment.BottomCenter).padding(horizontal = 20.dp).padding(top = 12.dp, bottom = 12.dp + app.shreddish.ui.LocalBottomInset.current).testTag("cookingMode"),
                icon = Icons.Filled.SoupKitchen,
            ) { cooking = true }
        }
    }
    if (cooking) {
        CookingMode(header.steps, header.name, header.steps.indices.firstOrNull { it !in done } ?: 0) { finished ->
            done = done + finished
            cooking = false
        }
    }
}

@Composable
private fun Fact(icon: androidx.compose.ui.graphics.vector.ImageVector, text: String) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
        Icon(icon, null, tint = Theme.palette.muted, modifier = Modifier.size(18.dp))
        Text(text, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
    }
}

@Composable
private fun androidx.compose.foundation.layout.RowScope.TabButton(title: String, count: Int?, selected: Boolean, tag: String, onClick: () -> Unit) {
    Row(
        Modifier.weight(1f).fillMaxHeight().heightIn(min = 40.dp).background(if (selected) Theme.palette.accent else Color.Transparent, RoundedCornerShape(50))
            .clickable(onClick = onClick).testTag(tag).padding(horizontal = 8.dp, vertical = 4.dp),
        horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically,
    ) {
        val ink = if (selected) Theme.palette.onAccent else Theme.palette.ink
        // Grande police : compteur retiré plutôt que libellé coupé, titre réduit jusqu'à 60 % (comme iOS, « Schritte »).
        val large = androidx.compose.ui.platform.LocalDensity.current.fontScale >= 1.5f
        app.shreddish.ui.FitText(title, MaterialTheme.typography.labelMedium, Modifier.weight(1f, fill = false), color = ink, minScale = 0.6f)
        count?.takeIf { !large }?.let {
            Text(
                "$it", style = MaterialTheme.typography.labelSmall, color = ink,
                modifier = Modifier.padding(start = 5.dp).background(if (selected) Theme.palette.onAccent.copy(alpha = 0.25f) else Theme.palette.line, RoundedCornerShape(50)).padding(horizontal = 6.dp),
            )
        }
    }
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

/** Ingrédients à cocher pour la mise en place ; appui long : bannir (`IngredientGrid` iOS). */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun IngredientGrid(ingredients: List<IngredientDTO>, owned: List<String>, onBan: ((String) -> Unit)? = null) {
    var ready by remember(ingredients) { mutableStateOf(setOf<Int>()) }
    var menuFor by remember { mutableStateOf<Int?>(null) }
    // Tous les ingrédients sortis : confirmation.
    val view = rememberHapticView()
    val allOut = ingredients.isNotEmpty() && ready.size == ingredients.size
    androidx.compose.runtime.LaunchedEffect(allOut) { if (allOut) Haptics.confirm(view) }
    Column(Modifier.padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(22.dp)).padding(horizontal = 14.dp, vertical = 4.dp)) {
            ingredients.forEachIndexed { index, ingredient ->
                val isReady = index in ready
                val isOwned = AIOutputValidator.isOwnedSupplement(ingredient.name, owned)
                Box {
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 52.dp)
                            .combinedClickable(onClick = { ready = if (isReady) ready - index else ready + index }, onLongClick = { if (onBan != null) menuFor = index })
                            .testTag("ingredient-$index"),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Box(
                            Modifier.size(26.dp).border(2.dp, if (isReady) Theme.palette.success else Theme.palette.line, CircleShape)
                                .background(if (isReady) Theme.palette.success else Color.Transparent, CircleShape),
                            contentAlignment = Alignment.Center,
                        ) {
                            if (isReady) Icon(Icons.Outlined.Check, null, tint = Color.White, modifier = Modifier.size(14.dp))
                            else Box(Modifier.size(8.dp).background(aisleColor(AisleClassifier.corrected(ingredient.name, ingredient.aisle)), CircleShape))
                        }
                        Text(
                            ingredient.name, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold,
                            color = if (isReady) Theme.palette.muted else Theme.palette.ink, textDecoration = if (isReady) TextDecoration.LineThrough else null,
                        )
                        Column(horizontalAlignment = Alignment.End) {
                            Text(
                                WholeProduce.pieces(ingredient)?.let { piecesText(it) } ?: quantityText(ingredient.quantity, ingredient.measureUnit ?: MeasureUnit.G),
                                style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = if (isReady) Theme.palette.muted else Theme.palette.ink,
                            )
                            Text(
                                if (isOwned) stringResource(R.string.possede) else Format.cost(ingredient.costEur),
                                style = MaterialTheme.typography.labelSmall, color = if (isOwned) Theme.palette.success else Theme.palette.muted,
                            )
                        }
                    }
                    DropdownMenu(menuFor == index, onDismissRequest = { menuFor = null }) {
                        DropdownMenuItem(text = { Text(stringResource(R.string.ne_plus_jamais_proposer), color = Theme.palette.tomatoInk) }, onClick = { menuFor = null; onBan?.invoke(ingredient.name) })
                    }
                }
                if (index < ingredients.size - 1) androidx.compose.material3.HorizontalDivider(Modifier.padding(start = 38.dp), color = Theme.palette.line)
            }
        }
        if (ready.isNotEmpty()) Text(stringResource(R.string.sur_sortis, ready.size, ingredients.size), style = MaterialTheme.typography.labelMedium, color = Theme.palette.success)
        if (onBan != null) Text(stringResource(R.string.touche_un_ingredient_une_fois_sorti_appui), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
    }
}

/** Étapes : frise à cocher, étape en cours mise en avant (`RecipeSteps` iOS). */
@Composable
fun RecipeSteps(steps: List<String>, done: Set<Int>, onChange: (Set<Int>) -> Unit) {
    val current = steps.indices.firstOrNull { it !in done }
    // Toutes les étapes faites : confirmation (une fois par passage à « tout fait »).
    val view = rememberHapticView()
    val allDone = steps.isNotEmpty() && steps.indices.all { it in done }
    var wasDone by androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(allDone) }
    androidx.compose.runtime.LaunchedEffect(allDone) { if (allDone && !wasDone) Haptics.confirm(view); wasDone = allDone }
    Column(Modifier.padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(24.dp)).padding(16.dp).testTag("recipeSteps")) {
            steps.forEachIndexed { index, step ->
                val isDone = index in done
                Row(Modifier.fillMaxWidth().clickable { onChange(if (isDone) done - index else done + index) }.padding(vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        Box(
                            Modifier.size(28.dp).background(
                                when { isDone -> Theme.palette.success; index == current -> Theme.palette.accent; else -> Theme.palette.paper }, CircleShape,
                            ),
                            contentAlignment = Alignment.Center,
                        ) {
                            if (isDone) Icon(Icons.Outlined.Check, null, tint = Color.White, modifier = Modifier.size(16.dp))
                            else Text("${index + 1}", style = MaterialTheme.typography.labelMedium, color = if (index == current) Theme.palette.onAccent else Theme.palette.ink)
                        }
                    }
                    Text(
                        step, Modifier.weight(1f), style = if (index == current) MaterialTheme.typography.bodyLarge else MaterialTheme.typography.bodyMedium,
                        color = if (isDone) Theme.palette.muted else Theme.palette.ink, textDecoration = if (isDone) TextDecoration.LineThrough else null,
                    )
                }
            }
        }
        Text(
            if (done.isEmpty()) stringResource(R.string.touche_une_etape_une_fois_faite) else stringResource(R.string.sur_faites, done.size, steps.size),
            style = MaterialTheme.typography.labelMedium, color = if (done.isEmpty()) Theme.palette.muted else Theme.palette.success,
        )
    }
}

/** Onglet Nutrition : kcal, répartition des macros, coût. */
@Composable
fun RecipeNutrition(kcal: Double, proteinG: Double, carbsG: Double, fatG: Double, costEur: Double) {
    Column(Modifier.padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(24.dp)).padding(18.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(Format.number(kcal, 0), style = MaterialTheme.typography.displaySmall, color = Theme.palette.ink)
                Text("kcal", style = MaterialTheme.typography.titleMedium, color = Theme.palette.muted)
            }
            MacroSplitDetail(proteinG, carbsG, fatG)
        }
        Column(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(22.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Row {
                Text(stringResource(R.string.cout_de_la_portion), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
                Text(Format.cost(costEur), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
            }
            // « Prix : estimation France » comme `FrancePriceNote` iOS.
            if (Format.pricesAreForeign) Text(stringResource(R.string.prix_estimation_france), Modifier.testTag("francePriceNote"), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
        }
        Text(stringResource(R.string.valeurs_ciqual_anses_estimations_pas_un_avis), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
    }
}

/** Répartition des kcal : barre et grammes par macro (`MacroSplit` iOS). */
@Composable
fun MacroSplitDetail(proteinG: Double, carbsG: Double, fatG: Double) {
    data class Part(val name: String, val grams: Double, val kcal: Double, val bar: Color, val ink: Color)
    val parts = listOf(
        Part(stringResource(R.string.proteines_3171), proteinG, proteinG * 4, Theme.palette.proteinBar, Theme.palette.proteinInk),
        Part(stringResource(R.string.glucides_5e60), carbsG, carbsG * 4, Theme.palette.carbsBar, Theme.palette.carbsInk),
        Part(stringResource(R.string.lipides_ad09), fatG, fatG * 9, Theme.palette.fatBar, Theme.palette.fatInk),
    )
    val total = maxOf(parts.sumOf { it.kcal }, 1.0)
    val shares = Format.percentShares(parts.map { it.kcal })
    Row(Modifier.fillMaxWidth().height(8.dp), horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        for (part in parts) Box(Modifier.weight(maxOf((part.kcal / total).toFloat(), 0.02f)).fillMaxHeight().background(part.bar, RoundedCornerShape(50)))
    }
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        for ((index, part) in parts.withIndex()) Column(Modifier.weight(1f)) {
            Text(Format.grams(part.grams), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = part.ink)
            app.shreddish.ui.FitText("${part.name} · ${Format.percent(shares[index] / 100.0)}", MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
        }
    }
}

/** Mode cuisine : une étape à la fois en grand, écran gardé allumé (`CookingModeView`). */
@Composable
fun CookingMode(steps: List<String>, title: String, start: Int, onClose: (Set<Int>) -> Unit) {
    val pager = rememberPagerState(initialPage = start) { steps.size }
    val scope = rememberCoroutineScope()
    val activity = LocalContext.current.findActivity()
    DisposableEffect(Unit) {
        activity?.window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        onDispose { activity?.window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON) }
    }
    val index = pager.currentPage
    fun close(upTo: Int) = onClose((0 until minOf(upTo, steps.size)).toSet())
    // Plein écran bord à bord : marges des barres système (boutons jamais sous la barre de navigation).
    Dialog(onDismissRequest = { close(index) }, properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        // Plein écran réel : barre d'état et barre de navigation (trois boutons) ne recouvrent ni le titre ni les boutons.
        app.shreddish.ui.FullScreenDialogWindow()
        Column(Modifier.fillMaxSize().background(Theme.palette.paper).safeDrawingPadding().padding(20.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
            Row(verticalAlignment = Alignment.Top) {
                Column(Modifier.weight(1f)) {
                    Text(stringResource(R.string.etape_sur, index + 1, steps.size), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.Bold, color = Theme.palette.accent)
                    if (title.isNotEmpty()) Text(title, style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink, maxLines = 2)
                }
                IconButton(onClick = { close(index) }, modifier = Modifier.background(Theme.palette.card, CircleShape).testTag("closeCookingMode")) {
                    Icon(Icons.Outlined.Close, stringResource(R.string.fermer), tint = Theme.palette.ink)
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                steps.indices.forEach { Box(Modifier.weight(1f).height(5.dp).background(if (it <= index) Theme.palette.accent else Theme.palette.line, RoundedCornerShape(50))) }
            }
            HorizontalPager(pager, Modifier.weight(1f).testTag("currentStep"), pageSpacing = 12.dp) { position ->
                Column(Modifier.fillMaxSize().background(Theme.palette.card, RoundedCornerShape(28.dp)).verticalScroll(rememberScrollState()).padding(22.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    Text("${position + 1}", fontSize = 72.sp, style = MaterialTheme.typography.displaySmall, color = Theme.palette.accent.copy(alpha = if (app.shreddish.ui.isDarkPalette()) 0.5f else 0.25f), modifier = Modifier.clearAndSetSemantics {})
                    Text(steps[position], fontSize = 26.sp, lineHeight = 34.sp, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Box(Modifier.weight(1f)) {
                    PillButton(stringResource(R.string.precedente), prominent = false, enabled = index > 0) { scope.launch { pager.animateScrollToPage(index - 1) } }
                }
                Box(Modifier.weight(1f)) {
                    PillButton(
                        stringResource(if (index == steps.size - 1) R.string.termine else R.string.etape_suivante), Modifier.testTag("nextStep"),
                    ) { if (index == steps.size - 1) close(steps.size) else scope.launch { pager.animateScrollToPage(index + 1) } }
                }
            }
        }
    }
}

