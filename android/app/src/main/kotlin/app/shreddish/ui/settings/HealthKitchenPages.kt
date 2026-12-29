package app.shreddish.ui.settings

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.Diet
import app.shreddish.core.Diets
import app.shreddish.core.IngredientAvailability
import app.shreddish.core.SupplementKind
import app.shreddish.data.PreferencesEntity
import app.shreddish.data.PreferencesEntity.ListField
import app.shreddish.ui.FoodNames
import app.shreddish.ui.Haptics
import app.shreddish.ui.Labels
import app.shreddish.ui.Suggestions
import app.shreddish.ui.market.*
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type

@Composable
internal fun PageSection(title: String, note: String? = null, content: @Composable ColumnScope.() -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    SectionHead(title, note = note)
    content()
}

@Composable
internal fun SideNote(text: String, modifier: Modifier = Modifier) = NoteText(text, modifier.padding(horizontal = 4.dp))

/** Santé : régimes cumulables (spec 017, FR-1703), allergies, compléments possédés (spec 004, FR-301). */
@Composable
fun HealthPreferencesPage(preferences: PreferencesEntity, save: (PreferencesEntity) -> Unit, openSupplement: (String) -> Unit, back: () -> Unit) {
    val p = preferences
    val view = rememberHapticView()
    var adding by rememberSaveable { mutableStateOf(false) }
    SubPage(stringResource(R.string.sante), back, tint = Theme.palette.action, spacing = 28.dp) {
        PageSection(stringResource(R.string.regime), stringResource(R.string.cumulables)) {
            TileGrid(100.dp, spacing = 12.dp) {
                for (diet in Diets.all) {
                    val on = diet.id in p.dietIds
                    ChoiceTile(Labels.diet(diet), on, Theme.palette.leaf, Modifier.semantics(mergeDescendants = true) { selected = on }.tap {
                        Haptics.tick(view)
                        val chosen = (if (on) p.dietIds - diet.id else p.dietIds + diet.id).toSet()
                        save(p.withList(ListField.DIETS, Diets.all.map { it.id }.filter { it in chosen }))
                    }.testTag("diet-${diet.id}"), art = diet.art)
                }
            }
            SideNote(stringResource(R.string.respectes_dans_chaque_ingredient_comme_les_allergies))
        }
        PageSection(stringResource(R.string.allergies_276d)) {
            AllergyPicker(p.allergies) { save(p.withList(ListField.ALLERGIES, it)) }
            SideNote(stringResource(R.string.verifiees_sur_chaque_repas_ingredients_recette_produits))
        }
        PageSection(stringResource(R.string.complements_31a9)) {
            if (p.supplements.isNotEmpty()) RowCard {
                for (name in p.supplements) {
                    val info = p.supplementInfo(name)
                    val macro = info.resolvedKind(name) == SupplementKind.MACRO
                    LinkRow(FoodNames.label(name), Modifier.testTag("item-$name"), supplementSummary(info, name), if (macro) "box" else "bolt", tint = if (macro) Theme.palette.plum else Theme.palette.carbs) { openSupplement(name) }
                }
            }
            MarketButton(stringResource(R.string.ajouter_un_complement), Modifier.testTag("addSupplement"), icon = "plus", kind = ButtonKind.Card) { adding = true }
            SideNote(stringResource(R.string.comptes_a_0_hors_liste_de_courses))
        }
    }
    if (adding) AddItemSheet(stringResource(R.string.ajouter_un_complement), stringResource(R.string.ex_whey), Suggestions.supplements, p.supplements, { adding = false }) {
        // Valeurs à préciser dans la foulée.
        save(p.withList(ListField.SUPPLEMENTS, p.supplements + it))
        openSupplement(it)
    }
}

private val Diet.art get() = when (id) {
    "vegetarian" -> "epinard"
    "vegan" -> "lentilles"
    "pescatarian" -> "saumon"
    "halal" -> "boeuf"
    "kosher" -> "poulet"
    "gluten_free", "glutenFree" -> "pain"
    else -> "skyr"
}

// MARK: Cuisine

/** Toujours supposés présents. */
private val BASICS = listOf("Plaques de cuisson", "Casserole", "Poêle", "Four")
private val COMMON = listOf("Airfryer", "Micro-ondes", "Mixeur plongeant", "Autocuiseur", "Cuiseur vapeur", "Gaufrier", "Grill")

internal fun ownedEquipment(preferences: PreferencesEntity) = BASICS + preferences.equipment.filterNot(BASICS::has)

/** Cuisine : batch cooking, équipement, disponibilité des ingrédients (FR-205). */
@Composable
fun KitchenPage(preferences: PreferencesEntity, save: (PreferencesEntity) -> Unit, back: () -> Unit) {
    val p = preferences
    val view = rememberHapticView()
    val plum = Theme.palette.plum
    var adding by rememberSaveable { mutableStateOf(false) }
    SubPage(stringResource(R.string.cuisine), back, tint = plum, art = "casserole", spacing = 28.dp) {
        MarketCard(padding = 0.dp) {
            SwitchRow(stringResource(R.string.batch_cooking_31e9), p.batchCooking, Modifier.testTag("batchCookingToggle").padding(horizontal = 18.dp, vertical = 8.dp), stringResource(R.string.une_session_prepare_plusieurs_repas),
                leading = { FoodImage("casserole", 48.dp) }) { save(p.copy(batchCooking = it)) }
        }
        PageSection(stringResource(R.string.equipement)) {
            val included = stringResource(R.string.inclus)
            TileGrid(100.dp, spacing = 12.dp) {
                for (item in BASICS) ChoiceTile(FoodNames.label(item), true, plum, Modifier.semantics(mergeDescendants = true) { stateDescription = included })
                for (item in COMMON + p.equipment.filterNot((COMMON + BASICS)::has)) {
                    val on = p.equipment.has(item)
                    ChoiceTile(FoodNames.label(item), on, plum, Modifier.semantics(mergeDescendants = true) { selected = on }.tap {
                        Haptics.tick(view)
                        save(p.withList(ListField.EQUIPMENT, p.equipment.toggled(item)))
                    }.testTag("equipment-$item"))
                }
                val dash = Theme.palette.muted.copy(alpha = 0.6f)
                Box(
                    Modifier.tap { adding = true }.testTag("addEquipment").fillMaxWidth().heightIn(min = 72.dp).drawBehind {
                        val line = 2.dp.toPx()
                        drawRoundRect(dash, Offset(line / 2, line / 2), Size(size.width - line, size.height - line), CornerRadius(23.dp.toPx()),
                            Stroke(line, pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 6.dp.toPx()))))
                    },
                    contentAlignment = Alignment.Center,
                ) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Ico("plus", 18.dp, tint = Theme.palette.ink)
                        Text(stringResource(R.string.autre), style = Type.sub(FontWeight.SemiBold), color = Theme.palette.ink)
                    }
                }
            }
            SideNote(stringResource(R.string.plaques_casserole_poele_et_four_inclus))
        }
        PageSection(stringResource(R.string.ou_trouver_les_ingredients)) {
            RowCard {
                for (option in IngredientAvailability.entries) OptionRow(
                    Labels.availability(option), p.availability == option, Modifier.testTag("availability-${option.name.lowercase()}"), Labels.availabilityDetail(option),
                ) { save(p.copy(availabilityRaw = option.name.lowercase())) }
            }
        }
    }
    if (adding) AddItemSheet(stringResource(R.string.autre_equipement), stringResource(R.string.ex_airfryer), Suggestions.equipment, ownedEquipment(p), { adding = false }) { save(p.withList(ListField.EQUIPMENT, p.equipment + it)) }
}
