package app.shreddish.ui.recipes

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import app.shreddish.ui.rememberTabScrollState
import app.shreddish.ui.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.AllergyGuard
import app.shreddish.core.MealDTO
import app.shreddish.core.MealType
import app.shreddish.core.TextNormalizer
import app.shreddish.data.SavedRecipeEntity
import androidx.compose.runtime.key
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.market.*
import app.shreddish.ui.meal.AllergyWarningCard
import app.shreddish.ui.meal.IngredientGrid
import app.shreddish.ui.meal.RecipeHeader
import app.shreddish.ui.meal.RecipePage
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import app.shreddish.ui.week.mealTypeLabel

/** Filtre des recettes par moment du repas. */
private enum class RecipeFilter(val label: Int, val art: String) {
    ALL(R.string.toutes, "panier"), MORNING(R.string.petit_dejeuner, "avoine"), MEALS(R.string.dejeuner_diner, "poulet"), SNACKS(R.string.collation_71fd, "skyr");

    fun matches(type: MealType) = when (this) {
        ALL -> true
        MORNING -> type == MealType.BREAKFAST
        MEALS -> type == MealType.LUNCH || type == MealType.DINNER
        SNACKS -> type == MealType.SNACK
    }
}

/** Recette perso vide (spec 017, FR-1705). */
val BLANK_RECIPE = MealDTO(MealType.LUNCH, "", emptyList(), listOf(""), 15, 0.0, 0.0, 0.0, 0.0, 0.0)

/**
 * Recettes sauvegardées depuis les repas qui ont plu, à replacer dans une semaine suivante (portage de `RecipesView`, spec 014) :
 * cartes de couleur sur deux colonnes décalées, calendrier à toucher pour la semaine prochaine.
 */
@Composable
fun RecipesScreen(recipes: List<SavedRecipeEntity>, open: (String) -> Unit, create: () -> Unit, delete: (String) -> Unit, setQueued: (SavedRecipeEntity, Boolean) -> Unit) {
    var search by rememberSaveable { mutableStateOf("") }
    var filter by rememberSaveable { mutableStateOf(RecipeFilter.ALL) }
    var toDelete by rememberSaveable { mutableStateOf<String?>(null) }
    val query = TextNormalizer.basic(search.trim())
    val shown = recipes.filter { filter.matches(it.type) && (query.isEmpty() || TextNormalizer.basic(it.name).contains(query)) }
    val tint = Theme.palette.budget
    val createText = stringResource(R.string.creer_une_recette)
    val scroll = rememberTabScrollState()
    val built by rememberBuilt(scroll)
    RootPage(tint, spacing = 18.dp, width = if (isWide()) 1080.dp else ReadableWidth, scroll = scroll, header = {
        RootTitle(
            stringResource(R.string.recettes), ink = tint.ink,
            subtitle = when {
                recipes.isEmpty() -> stringResource(R.string.tes_plats_a_refaire)
                search.isNotEmpty() || filter != RecipeFilter.ALL -> stringResource(R.string.sur_bb23, shown.size, recipes.size)
                recipes.size == 1 -> stringResource(R.string.t_1_recette_sauvegardee)
                else -> stringResource(R.string.recettes_sauvegardees, recipes.size)
            },
        ) { RoundButton(createText, "plus", Modifier.testTag("createRecipe"), onClick = create) }
        if (recipes.isNotEmpty()) FieldBox(
            search, { search = it }, Modifier.testTag("recipeSearch"), placeholder = stringResource(R.string.chercher_une_recette), icon = "search", outer = Modifier.padding(top = 14.dp),
            keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
            trailing = if (search.isEmpty()) null else ({ RoundButton(stringResource(R.string.effacer), "x", kind = RoundKind.CLEAR, tint = Theme.palette.muted) { search = "" } }),
        )
        Spacer(Modifier.height(14.dp))
    }) {
        if (recipes.isEmpty()) { EmptyRecipes(create); return@RootPage }
        val moment = stringResource(R.string.moment_du_repas)
        Row(Modifier.bleed().horizontalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 6.dp).semantics { contentDescription = moment }, Arrangement.spacedBy(8.dp)) {
            for (item in RecipeFilter.entries) Chip(stringResource(item.label), filter == item, art = item.art) { filter = item }
        }
        if (search.isEmpty() && filter == RecipeFilter.ALL) QueuedCard(recipes.filter { it.isQueued }, open)
        if (built == 0) return@RootPage
        if (shown.isEmpty()) EmptyPlate(
            if (search.isEmpty()) stringResource(R.string.rien_ici_pour_l_instant) else stringResource(R.string.pas_de_recette, search), if (search.isEmpty()) stringResource(R.string.aucune_recette_pour_ce_moment) else stringResource(R.string.cree_la_ou_efface_la_recherche),
            Modifier.padding(top = 12.dp),
        ) { MarketButton(createText, icon = "plus", onClick = create) }
        else {
            BoxWithConstraints(Modifier.fillMaxWidth()) {
                // Deux colonnes décalées (davantage en grande fenêtre) : hauteurs selon le contenu, tuile de création à la fin.
                val count = (maxWidth / 210.dp).toInt().coerceIn(2, 4)
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    for (column in 0 until count) Column(Modifier.weight(1f), Arrangement.spacedBy(12.dp)) {
                        shown.forEachIndexed { index, recipe ->
                            if (index % count == column) key(recipe.id) {
                                RecipeCard(recipe, (index / count + column) % 2 != 0, { open(recipe.id) }, { toDelete = recipe.id }) { setQueued(recipe, it) }
                            }
                        }
                        if (shown.size % count == column) CreateTile(createText, create)
                    }
                }
            }
            NoteText(stringResource(R.string.touche_le_calendrier_d_une_recette_pour), Modifier.fillMaxWidth(), align = TextAlign.Center)
        }
    }
    recipes.firstOrNull { it.id == toDelete }?.let { recipe -> RemoveRecipeSheet(recipe, { toDelete = null }) { delete(recipe.id) } }
}

/** Retirer une recette : les plannings ne changent pas. */
@Composable
private fun RemoveRecipeSheet(recipe: SavedRecipeEntity, dismiss: () -> Unit, remove: () -> Unit) = ConfirmSheet(
    Glyph.Food(recipe.arts(1).firstOrNull() ?: "plat"), stringResource(R.string.retirer_cette_recette), stringResource(R.string.quitte_tes_recettes_tes_plannings_ne_changent, recipe.name), dismiss,
    confirm = stringResource(R.string.retirer), tint = Theme.palette.of(recipe.type), action = remove,
)

/** Recettes mises de côté pour la suite. */
@Composable
private fun QueuedCard(next: List<SavedRecipeEntity>, open: (String) -> Unit) = AnimatedVisibility(next.isNotEmpty(), enter = fadeIn() + expandVertically(), exit = fadeOut() + shrinkVertically()) {
    MarketCard(spacing = 10.dp) {
        // Pastille toujours sur la ligne du titre, même replié.
        Row(Modifier.fillMaxWidth().padding(horizontal = 4.dp).heightIn(min = 32.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Text(stringResource(R.string.au_menu_la_semaine_prochaine), Modifier.weight(1f).semantics { heading() }, style = Type.display(18), color = Theme.palette.ink)
            Tag("${next.size}", tint = Theme.palette.action)
        }
        for (recipe in next) MarketRow(recipe.name, Modifier.tap(pressed = 0.98f) { open(recipe.id) }, minHeight = 48.dp, leading = {
            Box(Modifier.background(Theme.palette.of(recipe.type).soft, CircleShape)) { PairArt(recipe.arts(2), 44.dp) }
        }) { NoteText(Format.kcal(recipe.kcal)) }
    }
}

/** Carte d'une recette : teinte du moment, trois aliments, kcal, prix et macros ; calendrier : semaine prochaine. */
@Composable
private fun RecipeCard(recipe: SavedRecipeEntity, isTall: Boolean, open: () -> Unit, remove: () -> Unit, setQueued: (Boolean) -> Unit) {
    val tint = Theme.palette.of(recipe.type)
    val view = rememberHapticView()
    var menu by remember { mutableStateOf(false) }
    val removeText = stringResource(R.string.retirer_des_recettes)
    Box {
        Column(
            Modifier.fillMaxWidth().semantics { customActions = listOf(CustomAccessibilityAction(removeText) { remove(); true }) }.tap(pressed = 0.96f, onLongClick = { menu = true }, onClick = open)
                .background(tint.soft, RoundedCornerShape(26.dp)).padding(16.dp).testTag("savedRecipe"),
            Arrangement.spacedBy(3.dp),
        ) {
            RecipeScene(recipe.arts(3), if (isTall) 128.dp else 104.dp)
            Text(recipe.name, Modifier.padding(top = 7.dp), style = Type.body(FontWeight.Bold), color = Theme.palette.ink)
            NoteText("${Format.kcal(recipe.kcal)} · ${Format.cost(recipe.costEur)}", color = tint.ink)
            NoteText(stringResource(R.string.p_g_l_8913, Format.number(recipe.proteinG, 0), Format.number(recipe.carbsG, 0), Format.number(recipe.fatG, 0)), color = tint.ink)
        }
        val queued = recipe.isQueued
        Box(Modifier.align(Alignment.TopEnd).padding(8.dp).semantics { selected = queued }) {
            Box(Modifier.background(if (queued) Theme.palette.check else Color.Transparent, CircleShape)) {
                RoundButton(stringResource(R.string.pour_la_semaine_prochaine_d6f3), "cal", kind = if (queued) RoundKind.CLEAR else RoundKind.CARD, tint = if (queued) Color.White else tint.ink) { Haptics.tick(view); setQueued(!queued) }
            }
        }
        MarketMenu(menu, { menu = false }) { MenuItem(removeText, icon = "trash", danger = true) { menu = false; remove() } }
    }
}

/** Jusqu'à trois aliments posés en désordre. */
@Composable
private fun RecipeScene(arts: List<String>, height: Dp) {
    val spots = when (arts.size) {
        1 -> listOf(Triple(0.4f, 0.5f, 76))
        2 -> listOf(Triple(0.26f, 0.55f, 66), Triple(0.62f, 0.42f, 58))
        else -> listOf(Triple(0.22f, 0.5f, 60), Triple(0.56f, 0.3f, 50), Triple(0.6f, 0.78f, 46))
    }
    BoxWithConstraints(Modifier.fillMaxWidth().height(height).clearAndSetSemantics { }) {
        arts.zip(spots) { art, (x, y, size) -> FoodImage(art, size.dp, Modifier.offset(maxWidth * x - (size / 2).dp, maxHeight * y - (size / 2).dp)) }
    }
}

@Composable
private fun CreateTile(text: String, create: () -> Unit) {
    val line = Theme.palette.muted.copy(alpha = 0.45f)
    Column(
        Modifier.fillMaxWidth().tap(pressed = 0.96f, onClick = create).heightIn(min = 150.dp).drawBehind {
            val width = 2.dp.toPx()
            drawRoundRect(line, Offset(width / 2, width / 2), Size(size.width - width, size.height - width), CornerRadius(26.dp.toPx()), Stroke(width, pathEffect = PathEffect.dashPathEffect(floatArrayOf(7.dp.toPx(), 6.dp.toPx()))))
        }.padding(14.dp),
        Arrangement.spacedBy(12.dp, Alignment.CenterVertically), Alignment.CenterHorizontally,
    ) {
        RoundLabel("plus", kind = RoundKind.ACCENT)
        Text(text, style = Type.sub(FontWeight.Bold), color = Theme.palette.ink, textAlign = TextAlign.Center)
    }
}

/** Aucune recette : quatre idées qui flottent, comment en garder une. */
@Composable
private fun EmptyRecipes(create: () -> Unit) = Column(Modifier.fillMaxWidth().padding(top = 14.dp), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
    val samples = listOf(MealType.LUNCH to listOf("poulet", "riz"), MealType.BREAKFAST to listOf("avoine", "banane"), MealType.SNACK to listOf("skyr", "pomme"), MealType.DINNER to listOf("pates", "tomate"))
    Column(Modifier.clearAndSetSemantics { }, Arrangement.spacedBy(12.dp)) {
        samples.chunked(2).forEachIndexed { row, pair ->
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                pair.forEachIndexed { column, (type, arts) ->
                    val index = row * 2 + column
                    Row(
                        Modifier.weight(1f).bob(if (index % 2 == 0) 4.dp else 6.dp).rotate(listOf(-2f, 1.5f, 1.5f, -1.5f)[index]).height(128.dp).background(Theme.palette.of(type).soft, RoundedCornerShape(28.dp)),
                        Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally), Alignment.CenterVertically,
                    ) { arts.forEach { FoodImage(it, 58.dp) } }
                }
            }
        }
    }
    Text(stringResource(R.string.garde_tes_preferes), Modifier.padding(top = 12.dp).semantics { heading() }, style = Type.display(30), color = Theme.palette.ink, textAlign = TextAlign.Center)
    Text(stringResource(R.string.un_repas_t_a_plu_ouvre_le), style = Type.body(), color = Theme.palette.muted, textAlign = TextAlign.Center)
    MarketButton(stringResource(R.string.creer_une_recette), Modifier.padding(top = 6.dp), icon = "plus", onClick = create)
}

/** Recette sauvegardée : ingrédients, étapes, mise en attente pour la semaine suivante (`SavedRecipeView`). */
@Composable
fun SavedRecipeScreen(recipe: SavedRecipeEntity, owned: List<String>, allergies: List<String>, setQueued: (Boolean) -> Unit, edit: () -> Unit, delete: () -> Unit, back: () -> Unit) {
    var confirm by rememberSaveable { mutableStateOf(false) }
    val view = rememberHapticView()
    RecipePage(
        RecipeHeader(recipe.type, mealTypeLabel(recipe.type), recipe.name, recipe.prepMinutes, recipe.costEur, recipe.kcal, recipe.proteinG, recipe.carbsG, recipe.fatG, recipe.ingredients, recipe.steps),
        back,
        actions = { RoundButton(stringResource(R.string.modifier), "pen", Modifier.testTag("editRecipe"), onClick = edit) },
        top = {
            SoftCard(
                Theme.palette.budget, Modifier.fillMaxWidth().toggleable(recipe.isQueued, remember { MutableInteractionSource() }, null, role = Role.Switch) { Haptics.tick(view); setQueued(it) }.testTag("queueRecipe"),
                padding = 14.dp,
            ) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Ico("cal", 22.dp, tint = Theme.palette.budget.ink)
                    Text(stringResource(R.string.pour_la_semaine_prochaine_d6f3), Modifier.weight(1f), style = Type.body(FontWeight.SemiBold), color = Theme.palette.ink)
                    MarketSwitch(recipe.isQueued)
                }
            }
            AllergyGuard.conflict(recipe.dto, allergies)?.let { AllergyWarningCard(it) }
        },
        ingredients = { ready, change ->
            IngredientGrid(recipe.ingredients, owned, ready, change)
            NoteText(stringResource(R.string.quantites_de_la_semaine_ou_tu_l), Modifier.padding(horizontal = 4.dp))
        },
        pending = {},
        bottom = { MarketButton(stringResource(R.string.retirer_des_recettes), Modifier.padding(top = 4.dp), kind = ButtonKind.Calm, ink = Theme.palette.tomatoInk) { confirm = true } },
    )
    if (confirm) RemoveRecipeSheet(recipe, { confirm = false }) { delete(); back() }
}
