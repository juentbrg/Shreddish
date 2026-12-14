package app.shreddish.ui.recipes

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.BookmarkBorder
import androidx.compose.material.icons.outlined.Edit
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.MealDTO
import app.shreddish.core.MealType
import app.shreddish.core.TextNormalizer
import app.shreddish.data.SavedRecipeEntity
import app.shreddish.ui.Format
import app.shreddish.ui.InlineField
import app.shreddish.ui.Segmented
import app.shreddish.ui.ToggleRow
import app.shreddish.ui.meal.IngredientGrid
import app.shreddish.ui.meal.RecipeHeader
import app.shreddish.ui.meal.RecipePage
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.week.MealTile
import app.shreddish.ui.week.mealTypeLabel

/** Filtre des recettes par moment du repas. */
private enum class RecipeFilter(val label: Int) {
    ALL(R.string.toutes), MORNING(R.string.petit_dejeuner), MEALS(R.string.dejeuner_diner), SNACKS(R.string.collation_71fd);

    fun matches(type: MealType) = when (this) {
        ALL -> true
        MORNING -> type == MealType.BREAKFAST
        MEALS -> type == MealType.LUNCH || type == MealType.DINNER
        SNACKS -> type == MealType.SNACK
    }
}

/** Recette perso vide (spec 017, FR-1705). */
val BLANK_RECIPE = MealDTO(MealType.LUNCH, "", emptyList(), listOf(""), 15, 0.0, 0.0, 0.0, 0.0, 0.0)

/** Recettes sauvegardées (portage de `RecipesView`, spec 014). */
@OptIn(ExperimentalFoundationApi::class, androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
fun RecipesScreen(recipes: List<SavedRecipeEntity>, open: (String) -> Unit, create: () -> Unit, delete: (String) -> Unit) {
    var search by rememberSaveable { mutableStateOf("") }
    var filter by rememberSaveable { mutableStateOf(RecipeFilter.ALL) }
    app.shreddish.ui.LargeTitleLayout(stringResource(R.string.recettes), actions = {
        app.shreddish.ui.CircleButton(Icons.Outlined.Add, stringResource(R.string.creer_une_recette), Modifier.testTag("createRecipe"), onClick = create)
    }) { scroll ->
        Column(scroll.fillMaxSize()) {
        if (recipes.isEmpty()) {
            Column(Modifier.fillMaxSize().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                Icon(Icons.Outlined.BookmarkBorder, null, tint = Theme.palette.accent, modifier = Modifier.size(44.dp))
                Text(stringResource(R.string.aucune_recette_sauvegardee), style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink, textAlign = TextAlign.Center)
                Text(stringResource(R.string.un_repas_t_a_plu_ouvre_le), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted, textAlign = TextAlign.Center)
            }
            return@Column
        }
        val queued = recipes.count { it.isQueued }
        var toDelete by remember { mutableStateOf<String?>(null) }
        // Confirmation, comme depuis la fiche de la recette.
        toDelete?.let { id ->
            AlertDialog(
                onDismissRequest = { toDelete = null },
                title = { Text(stringResource(R.string.retirer_cette_recette)) },
                confirmButton = { TextButton(onClick = { toDelete = null; delete(id) }) { Text(stringResource(R.string.retirer), color = Theme.palette.tomatoInk) } },
                dismissButton = { TextButton(onClick = { toDelete = null }) { Text(stringResource(R.string.annuler)) } },
            )
        }
        val query = TextNormalizer.basic(search.trim())
        val filtered = recipes.filter { filter.matches(it.type) && (query.isEmpty() || TextNormalizer.basic(it.name).contains(query)) }
        Column(Modifier.fillMaxSize().verticalScroll(app.shreddish.ui.rememberTabScrollState()).padding(horizontal = 20.dp).padding(bottom = 24.dp + app.shreddish.ui.LocalBottomInset.current), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            val saved = if (recipes.size == 1) stringResource(R.string.t_1_recette_sauvegardee) else stringResource(R.string.recettes_sauvegardees, recipes.size)
            Text(if (queued == 0) saved else stringResource(R.string.pour_la_semaine_prochaine_392c, saved, queued), style = MaterialTheme.typography.bodyMedium, color = Theme.palette.muted)
            Row(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(50)).padding(start = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Outlined.Search, null, tint = Theme.palette.muted)
                InlineField(search, { search = it }, stringResource(R.string.chercher_une_recette), Modifier.weight(1f).testTag("recipeSearch"))
            }
            Segmented(filter, RecipeFilter.entries, { stringResource(it.label) }) { filter = it }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalArrangement = Arrangement.spacedBy(10.dp), maxItemsInEachRow = 2) {
                for (recipe in filtered) {
                    var menu by remember { mutableStateOf(false) }
                    // Cartes et case « Créer » d'une même rangée à la même hauteur.
                    Box(Modifier.weight(1f).fillMaxRowHeight()) {
                        RecipeCard(recipe, Modifier.fillMaxHeight().combinedClickable(onClick = { open(recipe.id) }, onLongClick = { menu = true }).testTag("savedRecipe"))
                        DropdownMenu(menu, onDismissRequest = { menu = false }) {
                            DropdownMenuItem(text = { Text(stringResource(R.string.retirer_des_recettes), color = Theme.palette.tomatoInk) }, onClick = { menu = false; toDelete = recipe.id })
                        }
                    }
                }
                Column(
                    Modifier.weight(1f).fillMaxRowHeight().heightIn(min = 150.dp).dashedBorder(Theme.palette.muted.copy(alpha = 0.4f)).clip(RoundedCornerShape(22.dp)).clickable(onClick = create),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                ) {
                    Icon(Icons.Outlined.Add, null, tint = Theme.palette.tomatoInk)
                    Text(stringResource(R.string.creer_une_recette), style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = Theme.palette.tomatoInk)
                }
                // Recettes + case « Créer » : nombre impair → case vide pour compléter la ligne.
                if ((filtered.size + 1) % 2 == 1) Box(Modifier.weight(1f))
            }
            Text(stringResource(R.string.dans_une_recette_pour_la_semaine_prochaine), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
        }
    }
    }
}

/** Contour en pointillés de la case « Créer une recette » (iOS : trait 2, tirets 6 et 5). */
private fun Modifier.dashedBorder(color: androidx.compose.ui.graphics.Color) = drawBehind {
    val width = 2.dp.toPx()
    drawRoundRect(
        color, topLeft = androidx.compose.ui.geometry.Offset(width / 2, width / 2),
        size = androidx.compose.ui.geometry.Size(size.width - width, size.height - width),
        cornerRadius = androidx.compose.ui.geometry.CornerRadius(22.dp.toPx() - width / 2),
        style = androidx.compose.ui.graphics.drawscope.Stroke(width, pathEffect = androidx.compose.ui.graphics.PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 5.dp.toPx()))),
    )
}

/** Carte d'une recette : bandeau teinté par moment du repas, macros et prix (`RecipeCard`). */
@Composable
private fun RecipeCard(recipe: SavedRecipeEntity, modifier: Modifier) {
    Column(modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(Theme.palette.card)) {
        Box(Modifier.fillMaxWidth()) {
            app.shreddish.ui.week.MealTypeBand(recipe.type)
            if (recipe.isQueued) {
                Text(
                    stringResource(R.string.sem_prochaine), style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold, color = Theme.palette.paper,
                    modifier = Modifier.align(Alignment.TopStart).padding(8.dp).background(Theme.palette.ink, RoundedCornerShape(50)).padding(horizontal = 8.dp, vertical = 4.dp),
                )
            }
        }
        Column(Modifier.padding(horizontal = 12.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(recipe.name, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink, maxLines = 2)
            Text("${Format.kcal(recipe.kcal)} · ${Format.cost(recipe.costEur)}", style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
            Text(listOf("P" to recipe.proteinG, "G" to recipe.carbsG, "L" to recipe.fatG).joinToString(" · ") { "${it.first} ${Format.number(it.second, 0)}" }, style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
        }
    }
}

/** Recette sauvegardée : ingrédients, étapes, mise en attente pour la semaine suivante (`SavedRecipeView`). */
@Composable
fun SavedRecipeScreen(recipe: SavedRecipeEntity, owned: List<String>, setQueued: (Boolean) -> Unit, edit: () -> Unit, delete: () -> Unit, back: () -> Unit) {
    var confirm by remember { mutableStateOf(false) }
    RecipePage(
        RecipeHeader(recipe.type, mealTypeLabel(recipe.type), recipe.name, recipe.prepMinutes, recipe.costEur, recipe.kcal, recipe.proteinG, recipe.carbsG, recipe.fatG, recipe.ingredients.size, recipe.steps),
        back,
        actions = { IconButton(onClick = edit, modifier = Modifier.testTag("editRecipe")) { Icon(Icons.Outlined.Edit, stringResource(R.string.modifier), tint = Theme.palette.ink) } },
        top = {
            Box(Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(20.dp))) {
                ToggleRow(stringResource(R.string.pour_la_semaine_prochaine_d6f3), recipe.isQueued, Modifier.testTag("queueRecipe"), onChange = setQueued)
            }
        },
        ingredients = {
            IngredientGrid(recipe.ingredients, owned)
            Text(stringResource(R.string.quantites_de_la_semaine_ou_tu_l), style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted, modifier = Modifier.padding(horizontal = 20.dp))
        },
        pending = {},
        bottom = {
            OutlinedButton(onClick = { confirm = true }, modifier = Modifier.padding(horizontal = 20.dp).fillMaxWidth(), shape = RoundedCornerShape(50)) {
                Text(stringResource(R.string.retirer_des_recettes), color = Theme.palette.tomatoInk, modifier = Modifier.padding(vertical = 8.dp))
            }
        },
    )
    if (confirm) {
        AlertDialog(
            onDismissRequest = { confirm = false },
            title = { Text(stringResource(R.string.retirer_cette_recette)) },
            confirmButton = { TextButton(onClick = { confirm = false; delete(); back() }) { Text(stringResource(R.string.retirer), color = Theme.palette.tomatoInk) } },
            dismissButton = { TextButton(onClick = { confirm = false }) { Text(stringResource(R.string.annuler)) } },
        )
    }
}
