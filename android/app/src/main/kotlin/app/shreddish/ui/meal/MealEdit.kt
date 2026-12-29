package app.shreddish.ui.meal

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.Aisle
import app.shreddish.core.AisleClassifier
import app.shreddish.core.AllergyGuard
import app.shreddish.core.Food
import app.shreddish.core.FoodArt
import app.shreddish.core.FoodSearch
import app.shreddish.core.IngredientDTO
import app.shreddish.core.MealDTO
import app.shreddish.core.MealType
import app.shreddish.core.MeasureUnit
import app.shreddish.core.NutritionResolver
import app.shreddish.ui.FitText
import app.shreddish.ui.Format
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.LocalSheetDrag
import app.shreddish.ui.LocalSheetStyle
import app.shreddish.ui.RollingText
import app.shreddish.ui.journal.FoodRow
import app.shreddish.ui.jsonSaver
import app.shreddish.ui.market.*
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import app.shreddish.ui.week.mealTypeLabel

/**
 * Repas ou recette modifié par l'utilisateur (portage de `MealEditView`, spec 017 FR-1705) : nom en grand, assiette qui se remplit,
 * ingrédients pris dans Ciqual, quantités, étapes. Macros et coût recalculés sur l'appareil, sans IA. `recent` : ingrédients des
 * derniers repas, à ajouter d'un toucher dans une nouvelle recette.
 */
@Composable
fun MealEditScreen(
    meal: MealDTO, resolver: NutritionResolver, allergies: List<String>, title: String, save: (MealDTO) -> Unit, back: () -> Unit, recipe: Boolean = false,
    recent: List<IngredientDTO> = emptyList(),
) {
    // Saisie gardée à la rotation.
    var draft by rememberSaveable(stateSaver = jsonSaver(MealDTO.serializer())) { mutableStateOf(meal) }
    var searching by rememberSaveable { mutableStateOf(false) }
    var replacing by rememberSaveable { mutableStateOf<Int?>(null) }
    var confirmAllergy by rememberSaveable { mutableStateOf(false) }
    val resolved = remember(draft) { resolver.resolve(draft, keepCodes = true) }
    val scroll = rememberScrollState()
    val tint = Theme.palette.of(draft.type)
    val close = LocalSheetClose.current ?: back
    val sheet = LocalSheetStyle.current
    SideEffect { sheet?.fill?.invoke(tint.soft); sheet?.guard?.invoke(draft != meal) }
    fun done() {
        val final = resolved.first
        save(final.copy(name = final.name.trim(), steps = final.steps.map { it.trim() }.filter { it.isNotEmpty() }))
        close()
    }
    fun ingredients(change: (MutableList<IngredientDTO>) -> Unit) { draft = draft.copy(ingredients = draft.ingredients.toMutableList().also(change)) }
    fun steps(change: (MutableList<String>) -> Unit) { draft = draft.copy(steps = draft.steps.toMutableList().also(change)) }
    val conflict = AllergyGuard.conflict(draft, allergies)
    val canSave = draft.name.isNotBlank() && draft.ingredients.isNotEmpty()
    Column(Modifier.fillMaxSize().background(Theme.palette.paper)) {
        Row(
            Modifier.fillMaxWidth().background(tint.soft).then(LocalSheetDrag.current).padding(horizontal = 20.dp).padding(bottom = 8.dp),
            Arrangement.spacedBy(10.dp), Alignment.CenterVertically,
        ) {
            RoundButton(stringResource(R.string.annuler), "x", Modifier.testTag("back"), onClick = close)
            CapFont(1.3f) { FitText(title, Type.body(FontWeight.Bold), Modifier.weight(1f).semantics { heading() }, color = Theme.palette.ink, minScale = 0.7f, textAlign = TextAlign.Center) }
            MarketButton(stringResource(R.string.enregistrer), Modifier.testTag("saveMealEdit"), kind = ButtonKind.Ink, small = true, hugging = true, enabled = canSave) { if (conflict != null) confirmAllergy = true else done() }
        }
        Column(Modifier.weight(1f).verticalScroll(scroll)) {
            // Nom en grand sur la teinte du moment, assiette qui se remplit avec les ingrédients.
            Box(Modifier.fillMaxWidth()) {
                Column(Modifier.matchParentSize().padding(bottom = 32.dp)) {
                    Box(Modifier.weight(1f).fillMaxWidth().background(tint.soft))
                    FieldEdge(tint)
                }
                Column(Modifier.marketColumn().padding(top = 8.dp, bottom = 10.dp), Arrangement.spacedBy(14.dp), Alignment.CenterHorizontally) {
                    PlainField(
                        draft.name, { draft = draft.copy(name = it) }, if (recipe) stringResource(R.string.nom_de_la_recette) else stringResource(R.string.nom_du_repas), Modifier.fillMaxWidth().testTag("editMealName"),
                        Type.display(30).copy(color = Theme.palette.ink), singleLine = false,
                    )
                    StillPlate(if (draft.ingredients.isEmpty()) emptyList() else arrange(rememberArts(draft.name, draft.ingredients, 5)), 200.dp)
                }
            }
            Column(Modifier.marketColumn().padding(top = 20.dp, bottom = 32.dp), Arrangement.spacedBy(28.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    EditTotals(resolved.first, resolved.second || draft.ingredients.isEmpty())
                    conflict?.let { AllergyWarningCard(it) }
                }
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    SegmentBar(MealType.entries.map { Segment(it, mealTypeShort(it)) }, draft.type) { draft = draft.copy(type = it) }
                    RowCard {
                        MarketRow(stringResource(R.string.duree)) {
                            MarketStepper(
                                stringResource(R.string.duree), Format.shortDuration(draft.prepMinutes), draft.prepMinutes > 0, draft.prepMinutes < 180,
                                decrease = { draft = draft.copy(prepMinutes = maxOf(0, draft.prepMinutes - 5)) }, increase = { draft = draft.copy(prepMinutes = minOf(180, draft.prepMinutes + 5)) },
                            )
                        }
                    }
                }
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    SectionHead(stringResource(R.string.ingredients_e753))
                    val used = draft.ingredients.mapNotNull { it.foodCode }.toSet()
                    val quick = recent.filter { it.foodCode != null && it.foodCode !in used }.distinctBy { it.foodCode }.take(10)
                    if (quick.isNotEmpty()) Row(Modifier.bleed().horizontalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 4.dp), Arrangement.spacedBy(8.dp)) {
                        for (item in quick) Chip(item.name, art = FoodArt.art(item.name, item.aisle), icon = "plus") { ingredients { it.add(item) } }
                    }
                    if (draft.ingredients.isNotEmpty()) RowCard(padding = 14.dp) {
                        draft.ingredients.forEachIndexed { index, ingredient ->
                            key(index, ingredient.name) {
                                IngredientEditRow(ingredient, { updated -> ingredients { it[index] = updated } }, { replacing = index; searching = true }) { ingredients { it.removeAt(index) } }
                            }
                        }
                    }
                    MarketButton(stringResource(R.string.ajouter_un_ingredient), Modifier.testTag("addIngredient"), icon = "plus", kind = ButtonKind.Card) { replacing = null; searching = true }
                    NoteText(stringResource(R.string.quantites_pour_ta_portion_pesees_crues_touche), Modifier.padding(horizontal = 4.dp))
                }
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    SectionHead(stringResource(R.string.preparation))
                    if (draft.steps.isNotEmpty()) RowCard(padding = 14.dp) {
                        draft.steps.forEachIndexed { index, step ->
                            Row(Modifier.fillMaxWidth().heightIn(min = 56.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                                Box(Modifier.size(30.dp).background(tint.soft, CircleShape), contentAlignment = Alignment.Center) { CapFont(1.2f) { Text("${index + 1}", style = Type.sub(FontWeight.Bold), color = tint.ink) } }
                                PlainField(step, { text -> steps { it[index] = text } }, stringResource(R.string.etape, index + 1), Modifier.weight(1f).padding(vertical = 12.dp), Type.body().copy(color = Theme.palette.ink), singleLine = false)
                                RoundButton(stringResource(R.string.supprimer_l_etape, index + 1), "x", kind = RoundKind.CLEAR, tint = Theme.palette.muted, side = 40.dp, iconSize = 18.dp) { steps { it.removeAt(index) } }
                                if (draft.steps.size > 1) ReorderGrip(index, draft.steps.size, stringResource(R.string.android_move_step_up, index + 1), stringResource(R.string.android_move_step_down, index + 1)) { from, to -> steps { it.add(to, it.removeAt(from)) } }
                            }
                        }
                    }
                    MarketButton(stringResource(R.string.ajouter_une_etape), Modifier.testTag("addStep"), icon = "plus", kind = ButtonKind.Card) { steps { it.add("") } }
                }
            }
        }
    }
    if (searching) FoodSearchDialog({ searching = false }) { food ->
        val index = replacing
        ingredients { list ->
            if (index != null && index in list.indices) list[index] = list[index].copy(name = food.name, foodCode = food.code)
            else list.add(IngredientDTO(food.name, 100.0, MeasureUnit.G.raw, AisleClassifier.corrected(food.name, Aisle.AUTRE), 0.0, foodCode = food.code))
        }
    }
    if (confirmAllergy) ConfirmSheet(
        Glyph.Icon("alert"), stringResource(R.string.allergene_possible_c087), stringResource(R.string.ce_repas_contient_peut_etre_un_allergene), { confirmAllergy = false },
        confirm = stringResource(R.string.enregistrer_quand_meme), kind = ButtonKind.Danger,
    ) { done() }
}

/** Nom court d'un moment du repas, pour un choix en ligne (`shortLabel` iOS). */
@Composable
fun mealTypeShort(type: MealType) = if (type == MealType.BREAKFAST) stringResource(R.string.petit_dej) else mealTypeLabel(type)

/** Kcal, coût et macros recalculés à chaque changement. */
@Composable
private fun EditTotals(meal: MealDTO, verified: Boolean) = MarketCard(spacing = 14.dp) {
    val cost = stringResource(R.string.cout_8c9c, Format.cost(meal.costEur))
    Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}.testTag("editMealKcal"), verticalAlignment = Alignment.CenterVertically) {
        RollingText(Format.number(meal.kcal, 0), Type.display(40).copy(color = Theme.palette.ink))
        Text("kcal", Modifier.weight(1f).padding(start = 6.dp, top = 12.dp), style = Type.sub(), color = Theme.palette.muted)
        Text(Format.cost(meal.costEur), Modifier.semantics { contentDescription = cost }, style = Type.display(20, FontWeight.Bold), color = Theme.palette.ink)
    }
    EvenRow(spacing = 8.dp) {
        MacroTile(stringResource(R.string.proteines_3171), meal.proteinG, null, Theme.palette.protein)
        MacroTile(stringResource(R.string.glucides_5e60), meal.carbsG, null, Theme.palette.carbs)
        MacroTile(stringResource(R.string.lipides_ad09), meal.fatG, null, Theme.palette.fat)
    }
    if (!verified) Text(stringResource(R.string.un_ingredient_n_est_pas_reconnu_macros), style = Type.note(), color = Theme.palette.tomatoInk)
}

/** Ligne d'ingrédient : nom (choix Ciqual), quantité, unité, poids d'une pièce, retrait. */
@Composable
private fun IngredientEditRow(ingredient: IngredientDTO, change: (IngredientDTO) -> Unit, choose: () -> Unit, remove: () -> Unit) {
    var quantity by rememberSaveable { mutableStateOf(Format.number(ingredient.quantity, 1)) }
    var piece by rememberSaveable { mutableStateOf(ingredient.pieceG?.let { Format.number(it, 0) } ?: "") }
    var units by remember { mutableStateOf(false) }
    val p = Theme.palette
    val unit: @Composable (MeasureUnit) -> String = { if (it == MeasureUnit.PIECE) stringResource(R.string.piece_a25e) else it.raw }
    val number = Type.body(FontWeight.Bold).copy(color = p.ink, textAlign = TextAlign.End)
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            val hint = stringResource(R.string.choisir_dans_la_table_ciqual)
            Row(Modifier.weight(1f).heightIn(min = 44.dp).semantics { onClick(hint, null) }.tap(pressed = 0.98f, onClick = choose), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                FoodImage(remember(ingredient.name, ingredient.aisle) { FoodArt.art(ingredient.name, ingredient.aisle) }, 38.dp)
                Text(ingredient.name, Modifier.weight(1f), style = Type.sub(FontWeight.SemiBold), color = p.ink)
            }
            Row(Modifier.background(p.well, CircleShape).padding(start = 12.dp, end = 8.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                PlainField(
                    quantity, { quantity = it; Format.parse(it)?.let { v -> change(ingredient.copy(quantity = v)) } }, "0",
                    Modifier.width(numberWidth(quantity.ifEmpty { "0" }, number).coerceIn(34.dp, 72.dp)).testTag("quantity-${ingredient.name}"), number, number = true, label = stringResource(R.string.quantite),
                )
                Box {
                    Box(Modifier.heightIn(min = 44.dp).widthIn(min = 24.dp).semantics { role = Role.DropdownList }.tap { units = true }, contentAlignment = Alignment.Center) {
                        Text(unit(ingredient.measureUnit ?: MeasureUnit.G), style = Type.note(FontWeight.SemiBold), color = p.muted)
                    }
                    MarketMenu(units, { units = false }) {
                        for (option in MeasureUnit.entries) MenuItem(unit(option), selected = option == (ingredient.measureUnit ?: MeasureUnit.G)) { units = false; change(ingredient.copy(unit = option.raw)) }
                    }
                }
            }
            RoundButton(stringResource(R.string.retirer), "x", kind = RoundKind.CLEAR, tint = p.muted, side = 40.dp, iconSize = 18.dp, onClick = remove)
        }
        if (ingredient.measureUnit == MeasureUnit.PIECE) Row(Modifier.padding(start = 48.dp, end = 50.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            NoteText(stringResource(R.string.poids_d_une_piece), Modifier.weight(1f))
            PlainField(
                piece, { piece = it; change(ingredient.copy(pieceG = Format.parse(it)?.takeIf { v -> v > 0 })) }, "0", Modifier.width(56.dp).padding(vertical = 8.dp),
                Type.sub(FontWeight.Bold).copy(color = p.ink, textAlign = TextAlign.End), number = true, label = stringResource(R.string.poids_d_une_piece),
            )
            NoteText("g")
        }
    }
}

/** Recherche d'un aliment dans la table Ciqual (`FoodSearchView`). */
@Composable
fun FoodSearchDialog(onDismiss: () -> Unit, onPick: (Food) -> Unit) {
    // Hors de la feuille : gardé quand l'activité est recréée.
    var query by rememberSaveable { mutableStateOf("") }
    MarketSheet(onDismiss, tall = true) {
        val results = rememberFoodSearch(query)
        val close = LocalSheetClose.current ?: onDismiss
        val focus = remember { FocusRequester() }
        LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
        SheetPage(stringResource(R.string.aliment), closeLabel = stringResource(R.string.annuler)) {
            FieldBox(
                query, { query = it }, Modifier.focusRequester(focus).testTag("foodSearch"), placeholder = stringResource(R.string.ex_riz_basmati), icon = "search",
                keyboardOptions = KeyboardOptions(autoCorrectEnabled = false, imeAction = ImeAction.Search),
            )
            if (results.isNotEmpty()) RowCard {
                for (food in results) FoodRow(food.name, food.per100g, Modifier.tap(pressed = 0.98f) { onPick(food); close() }.testTag("food-${food.code}"), highlight = query.trim())
            } else if (query.trim().length >= 2) EmptyPlate(stringResource(R.string.rien_trouve), stringResource(R.string.essaie_un_autre_mot), Modifier.padding(top = 20.dp))
            NoteText(stringResource(R.string.table_ciqual_plus_de_3_000_aliments), Modifier.padding(horizontal = 4.dp))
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
