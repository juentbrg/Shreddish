package app.shreddish.ui.meal

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.Add
import androidx.compose.material.icons.outlined.Close
import androidx.compose.material.icons.outlined.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.material.icons.outlined.KeyboardArrowDown
import androidx.compose.material.icons.outlined.KeyboardArrowUp
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import app.shreddish.R
import app.shreddish.core.Aisle
import app.shreddish.core.AisleClassifier
import app.shreddish.core.AllergyGuard
import app.shreddish.core.Food
import app.shreddish.core.FoodSearch
import app.shreddish.core.IngredientDTO
import app.shreddish.core.MealDTO
import app.shreddish.core.MealType
import app.shreddish.core.MeasureUnit
import app.shreddish.core.NutritionResolver
import app.shreddish.ui.jsonSaver
import app.shreddish.ui.Format
import app.shreddish.ui.FormRow
import app.shreddish.ui.FormSection
import app.shreddish.ui.InlineField
import app.shreddish.ui.PickerRow
import app.shreddish.ui.PushedScreen
import app.shreddish.ui.RowDivider
import app.shreddish.ui.Segmented
import app.shreddish.ui.StepperRow
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.week.mealTypeLabel

/**
 * Repas ou recette modifié par l'utilisateur (portage de `MealEditView`, spec 017 FR-1705) : nom, ingrédients pris
 * dans Ciqual, quantités, étapes. Macros et coût recalculés sur l'appareil, sans IA.
 */
@Composable
fun MealEditScreen(meal: MealDTO, resolver: NutritionResolver, allergies: List<String>, title: String, save: (MealDTO) -> Unit, back: () -> Unit, recipe: Boolean = false) {
    // Saisie gardée à la rotation.
    var draft by rememberSaveable(stateSaver = jsonSaver(MealDTO.serializer())) { mutableStateOf(meal) }
    var searching by rememberSaveable { mutableStateOf(false) }
    var replacing by rememberSaveable { mutableStateOf<Int?>(null) }
    var confirmAllergy by rememberSaveable { mutableStateOf(false) }
    val resolved = remember(draft) { resolver.resolve(draft, keepCodes = true) }
    fun done() {
        val final = resolved.first
        save(final.copy(name = final.name.trim(), steps = final.steps.map { it.trim() }.filter { it.isNotEmpty() }))
        back()
    }
    val conflict = AllergyGuard.conflict(draft, allergies)
    val canSave = draft.name.isNotBlank() && draft.ingredients.isNotEmpty()
    PushedScreen(title, back, inline = true, actions = {
        app.shreddish.ui.ToolbarConfirmButton(stringResource(R.string.enregistrer), Modifier.testTag("saveMealEdit"), enabled = canSave) { if (conflict != null) confirmAllergy = true else done() }
    }) {
        conflict?.let { AllergyWarningCard(it) }
        FormSection {
            InlineField(draft.name, { draft = draft.copy(name = it) }, stringResource(if (recipe) R.string.nom_de_la_recette else R.string.nom_du_repas), Modifier.fillMaxWidth().testTag("editMealName"))
            RowDivider()
            PickerRow(stringResource(R.string.type), draft.type, MealType.entries, { mealTypeLabel(it) }) { draft = draft.copy(type = it) }
            RowDivider()
            StepperRow(stringResource(R.string.min_de_preparation, draft.prepMinutes), draft.prepMinutes, 0..180, step = 5) { draft = draft.copy(prepMinutes = it) }
        }
        FormSection(stringResource(R.string.ingredients_e753), stringResource(R.string.quantites_pour_ta_portion_pesees_crues_touche)) {
            draft.ingredients.forEachIndexed { index, ingredient ->
                if (index > 0) RowDivider()
                IngredientEditRow(ingredient, change = { updated -> draft = draft.copy(ingredients = draft.ingredients.toMutableList().also { it[index] = updated }) },
                    choose = { replacing = index; searching = true }, remove = { draft = draft.copy(ingredients = draft.ingredients.filterIndexed { i, _ -> i != index }) })
            }
            TextButton(onClick = { replacing = null; searching = true }, modifier = Modifier.testTag("addIngredient")) {
                Icon(Icons.Outlined.Add, null, tint = Theme.palette.accent); Text(stringResource(R.string.ajouter_un_ingredient), color = Theme.palette.accent)
            }
        }
        FormSection(stringResource(R.string.preparation)) {
            draft.steps.forEachIndexed { index, step ->
                if (index > 0) RowDivider()
                Row(verticalAlignment = Alignment.CenterVertically) {
                    androidx.compose.material3.TextField(
                        step, { text -> draft = draft.copy(steps = draft.steps.toMutableList().also { it[index] = text }) }, Modifier.weight(1f),
                        placeholder = { Text(stringResource(R.string.etape, index + 1)) },
                        colors = androidx.compose.material3.TextFieldDefaults.colors(
                            focusedContainerColor = androidx.compose.ui.graphics.Color.Transparent, unfocusedContainerColor = androidx.compose.ui.graphics.Color.Transparent,
                            focusedIndicatorColor = androidx.compose.ui.graphics.Color.Transparent, unfocusedIndicatorColor = androidx.compose.ui.graphics.Color.Transparent,
                        ),
                    )
                    // Réordonner (`onMove` iOS) : monter, descendre ; puis supprimer.
                    fun move(to: Int) { draft = draft.copy(steps = draft.steps.toMutableList().also { it.add(to, it.removeAt(index)) }) }
                    IconButton(onClick = { move(index - 1) }, enabled = index > 0, modifier = Modifier.testTag("moveStepUp")) {
                        Icon(Icons.Outlined.KeyboardArrowUp, stringResource(R.string.android_move_step_up, index + 1), tint = if (index > 0) Theme.palette.ink else Theme.palette.line)
                    }
                    IconButton(onClick = { move(index + 1) }, enabled = index < draft.steps.size - 1, modifier = Modifier.testTag("moveStepDown")) {
                        Icon(Icons.Outlined.KeyboardArrowDown, stringResource(R.string.android_move_step_down, index + 1), tint = if (index < draft.steps.size - 1) Theme.palette.ink else Theme.palette.line)
                    }
                    IconButton(onClick = { draft = draft.copy(steps = draft.steps.filterIndexed { i, _ -> i != index }) }) {
                        Icon(Icons.Outlined.Close, stringResource(R.string.android_delete_step, index + 1), tint = Theme.palette.muted)
                    }
                }
            }
            TextButton(onClick = { draft = draft.copy(steps = draft.steps + "") }, modifier = Modifier.testTag("addStep")) {
                Icon(Icons.Outlined.Add, null, tint = Theme.palette.accent); Text(stringResource(R.string.ajouter_une_etape), color = Theme.palette.accent)
            }
        }
        val total = resolved.first
        FormSection(stringResource(R.string.total_recalcule), if (!resolved.second) stringResource(R.string.un_ingredient_n_est_pas_reconnu_macros) else null) {
            FormRow(stringResource(R.string.calories), Modifier.testTag("editMealKcal")) { Text(Format.kcal(total.kcal), color = Theme.palette.ink) }
            // Une ligne par macro : jamais les calories répétées sous la ligne « Calories » (comme iOS).
            for ((label, grams) in listOf(R.string.proteines_3171 to total.proteinG, R.string.glucides_5e60 to total.carbsG, R.string.lipides_ad09 to total.fatG)) {
                RowDivider()
                FormRow(stringResource(label)) { Text(Format.grams(grams), color = Theme.palette.ink) }
            }
            RowDivider()
            FormRow(stringResource(R.string.cout)) { Text(Format.cost(total.costEur), color = Theme.palette.ink) }
        }
    }
    if (searching) {
        FoodSearchDialog(onDismiss = { searching = false }) { food ->
            searching = false
            val index = replacing
            draft = if (index != null && index in draft.ingredients.indices) {
                draft.copy(ingredients = draft.ingredients.toMutableList().also { it[index] = it[index].copy(name = food.name, foodCode = food.code) })
            } else draft.copy(ingredients = draft.ingredients + IngredientDTO(food.name, 100.0, MeasureUnit.G.raw, AisleClassifier.corrected(food.name, Aisle.AUTRE), 0.0, foodCode = food.code))
        }
    }
    if (confirmAllergy) {
        AlertDialog(
            onDismissRequest = { confirmAllergy = false },
            title = { Text(stringResource(R.string.ce_repas_contient_peut_etre_un_allergene)) },
            confirmButton = { TextButton(onClick = { confirmAllergy = false; done() }) { Text(stringResource(R.string.enregistrer_quand_meme), color = Theme.palette.tomatoInk) } },
            dismissButton = { TextButton(onClick = { confirmAllergy = false }) { Text(stringResource(R.string.annuler)) } },
        )
    }
}

/** Ligne d'ingrédient : nom (choix Ciqual), quantité, unité, poids d'une pièce. */
@Composable
private fun IngredientEditRow(ingredient: IngredientDTO, change: (IngredientDTO) -> Unit, choose: () -> Unit, remove: () -> Unit) {
    var quantity by rememberSaveable(ingredient.name) { mutableStateOf(Format.number(ingredient.quantity, 1)) }
    var piece by rememberSaveable(ingredient.name) { mutableStateOf(ingredient.pieceG?.let { Format.number(it, 0) } ?: "") }
    Column(Modifier.padding(horizontal = 16.dp, vertical = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(Modifier.fillMaxWidth().clickable(onClick = choose), verticalAlignment = Alignment.CenterVertically) {
            Text(ingredient.name, Modifier.weight(1f), color = Theme.palette.ink, style = MaterialTheme.typography.bodyLarge)
            Icon(Icons.Outlined.Search, null, tint = Theme.palette.muted)
            IconButton(onClick = remove) { Icon(Icons.Outlined.Close, stringResource(R.string.retirer), tint = Theme.palette.muted) }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            InlineField(quantity, { quantity = it; Format.parse(it)?.let { v -> change(ingredient.copy(quantity = v)) } }, stringResource(R.string.quantite),
                Modifier.width(110.dp).background(Theme.palette.paper, RoundedCornerShape(10.dp)).testTag("quantity-${ingredient.name}"), number = true)
            Segmented(ingredient.measureUnit ?: MeasureUnit.G, MeasureUnit.entries, { if (it == MeasureUnit.PIECE) stringResource(R.string.piece_a25e) else it.raw }, Modifier.weight(1f)) {
                change(ingredient.copy(unit = it.raw))
            }
        }
        if (ingredient.measureUnit == MeasureUnit.PIECE) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.poids_d_une_piece), Modifier.weight(1f), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                InlineField(piece, { piece = it; change(ingredient.copy(pieceG = Format.parse(it)?.takeIf { v -> v > 0 })) }, "g", Modifier.width(90.dp), number = true, align = TextAlign.End)
                Text("g", color = Theme.palette.muted)
            }
        }
    }
}

/** Recherche d'un aliment dans la table Ciqual (`FoodSearchView`). */
@Composable
fun FoodSearchDialog(onDismiss: () -> Unit, onPick: (Food) -> Unit) {
    var query by rememberSaveable { mutableStateOf("") }
    val results = rememberFoodSearch(query)
    Dialog(onDismissRequest = onDismiss, properties = DialogProperties(usePlatformDefaultWidth = false)) {
        Column(Modifier.fillMaxSize().background(Theme.palette.paper)) {
            Row(Modifier.fillMaxWidth().padding(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(stringResource(R.string.aliment), Modifier.weight(1f).padding(start = 12.dp), style = MaterialTheme.typography.titleLarge, color = Theme.palette.ink)
                TextButton(onClick = onDismiss) { Text(stringResource(R.string.annuler), color = Theme.palette.accent) }
            }
            Box(Modifier.padding(horizontal = 16.dp).background(Theme.palette.card, RoundedCornerShape(14.dp))) {
                InlineField(query, { query = it }, stringResource(R.string.ex_riz_basmati), Modifier.fillMaxWidth().testTag("foodSearch"))
            }
            if (query.trim().length < 2) {
                Column(Modifier.fillMaxSize().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                    Icon(Icons.Outlined.Search, null, tint = Theme.palette.muted)
                    Text(stringResource(R.string.cherche_un_aliment), style = MaterialTheme.typography.titleMedium, color = Theme.palette.ink)
                    Text(stringResource(R.string.table_ciqual_plus_de_3_000_aliments), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                }
            } else {
                LazyColumn(Modifier.fillMaxSize().padding(16.dp)) {
                    items(results, key = { it.code }) { food ->
                        Column(Modifier.fillMaxWidth().clickable { onPick(food) }.padding(vertical = 10.dp).testTag("food-${food.code}")) {
                            Text(food.name, color = Theme.palette.ink, style = MaterialTheme.typography.bodyLarge)
                            Text(stringResource(R.string.p_pour_100_g, Format.kcal(food.per100g.kcal), Format.grams(food.per100g.proteinG)), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                        }
                        androidx.compose.material3.HorizontalDivider(color = Theme.palette.line)
                    }
                }
            }
        }
    }
}

/** Résultats Ciqual calculés hors du fil principal, après une courte pause de frappe. */
@Composable
fun rememberFoodSearch(query: String): List<Food> {
    val results by androidx.compose.runtime.produceState(initialValue = emptyList<Food>(), query) {
        if (query.trim().length < 2) { value = emptyList(); return@produceState }
        kotlinx.coroutines.delay(200)
        value = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { FoodSearch.search(query) }
    }
    return results
}
