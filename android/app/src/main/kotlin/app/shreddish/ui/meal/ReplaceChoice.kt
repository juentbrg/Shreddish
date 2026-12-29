package app.shreddish.ui.meal

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.Craving
import app.shreddish.core.MealType
import app.shreddish.core.TextNormalizer
import app.shreddish.data.SavedRecipeEntity
import app.shreddish.ui.Format
import app.shreddish.ui.Haptics
import app.shreddish.ui.LocalSheetClose
import app.shreddish.ui.market.*
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type
import app.shreddish.ui.week.mealTypeLabel

/** Ce qu'on peut choisir à la place d'un repas : envies compatibles (régimes, aliments bannis) et recettes sauvegardées. */
class ReplaceOptions(val cravings: List<Craving>, val recipes: List<SavedRecipeEntity>)

/** Envies montrées d'emblée, les autres par la recherche ou « Voir tout ». */
private val firstCravings = listOf(
    Craving.SPICY, Craving.QUICK, Craving.ASIAN, Craving.ITALIAN, Craving.FRESH, Craving.OVEN, Craving.FISH, Craving.VEGETARIAN, Craving.COMFORTING,
    Craving.LIGHT, Craving.CHEESE, Craving.NO_COOKING,
)

/**
 * « Une envie particulière ? » (iOS `ReplaceMealSheet`, spec 014 FR-1410 et FR-1411) : envies tirées d'une liste fermée, en tuiles à
 * toucher ou à chercher, puis autre idée de l'IA ; ou recette sauvegardée placée sans IA.
 */
@Composable
fun ReplaceMealDialog(
    mealId: Long, mealName: String, type: MealType, options: suspend (Long) -> ReplaceOptions,
    replace: (List<Craving>) -> Unit, pick: (String) -> Unit, dismiss: () -> Unit,
) {
    // Choix appliqué une fois la feuille refermée.
    var after by remember { mutableStateOf<(() -> Unit)?>(null) }
    MarketSheet({ dismiss(); after?.invoke() }, tall = true) { ReplaceMealPage(mealId, mealName, type, options, { after = { replace(it) } }, { after = { pick(it) } }) }
}

@Composable
private fun ReplaceMealPage(
    mealId: Long, mealName: String, type: MealType, options: suspend (Long) -> ReplaceOptions, replace: (List<Craving>) -> Unit, pick: (String) -> Unit,
) {
    val loaded by produceState(ReplaceOptions(emptyList(), emptyList()), mealId) { value = options(mealId) }
    var query by rememberSaveable { mutableStateOf("") }
    var picked by rememberSaveable { mutableStateOf(listOf<Craving>()) }
    var showsAll by rememberSaveable { mutableStateOf(false) }
    val view = rememberHapticView()
    val close = LocalSheetClose.current ?: {}
    val labels = Craving.entries.associateWith { cravingLabel(it) }
    val typed = TextNormalizer.basic(query)
    // Choisies gardées en place ; texte tapé : accents et casse ignorés, début de mot d'abord.
    val shown = if (typed.isEmpty()) {
        val start = firstCravings.filter { it in loaded.cravings }
        start + loaded.cravings.filter { it !in start && (showsAll || it in picked) }
    } else loaded.cravings.map { it to TextNormalizer.basic(labels.getValue(it)) }.filter { it.second.contains(typed) }
        .sortedWith(compareBy({ if (it.second.startsWith(typed)) 0 else 1 }, { it.second })).map { it.first }
    fun toggle(craving: Craving) {
        if (craving in picked) picked = picked - craving
        else if (picked.size < Craving.MAX_PICKED) { picked = picked + craving; query = "" }
        Haptics.tick(view)
    }
    SheetPage(
        stringResource(R.string.une_envie_particuliere), subtitle = stringResource(R.string.et_sa_recette_seront_remplaces, mealName), closeLabel = stringResource(R.string.annuler),
        footer = {
            MarketButton(if (picked.isEmpty()) stringResource(R.string.autre_idee_au_hasard) else stringResource(R.string.trouver_une_idee), Modifier.testTag("replaceWithIdea"), icon = "swap") { replace(picked); close() }
        },
    ) {
        FieldBox(
            query, { query = it }, Modifier.testTag("cravingField"), placeholder = stringResource(R.string.epice_asiatique_rapide), icon = "search",
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Done),
            keyboardActions = KeyboardActions(onDone = { if (query.isNotEmpty()) shown.firstOrNull()?.let(::toggle) }),
            trailing = if (query.isEmpty()) null else ({ RoundButton(stringResource(R.string.effacer), "x", kind = RoundKind.CLEAR, tint = Theme.palette.muted) { query = "" } }),
        )
        TileGrid(100.dp) {
            for (craving in shown) androidx.compose.runtime.key(craving) {
                CravingTile(craving, labels.getValue(craving), craving in picked, craving in picked || picked.size < Craving.MAX_PICKED) { toggle(craving) }
            }
        }
        if (shown.isEmpty() && typed.isNotEmpty()) NoteText(stringResource(R.string.aucune_envie_a_ce_nom), Modifier.fillMaxWidth(), align = TextAlign.Center)
        if (query.isEmpty() && !showsAll && loaded.cravings.size > shown.size) MarketButton(stringResource(R.string.voir_tout), kind = ButtonKind.Calm, small = true) { showsAll = true }
        if (loaded.recipes.isNotEmpty()) {
            SectionHead(stringResource(R.string.ou_une_de_tes_recettes), Modifier.padding(top = 10.dp))
            NoteText(stringResource(R.string.sans_ia_quantites_ajustees_a_ce_qu), Modifier.padding(horizontal = 4.dp))
            RowCard {
                for (recipe in loaded.recipes.sortedBy { if (it.type == type) 0 else 1 }) MarketRow(
                    recipe.name, Modifier.tap(pressed = 0.98f) { pick(recipe.id); close() }.testTag("chooseRecipe"), "${mealTypeLabel(recipe.type)} · ${Format.kcal(recipe.kcal)}",
                    leading = { MealArtTile(recipe.type, recipe.arts(2), 52.dp) },
                ) { RowChevron() }
            }
        }
    }
}

/** Envie : dessin et nom, cerclée une fois choisie. */
@Composable
private fun CravingTile(craving: Craving, label: String, isOn: Boolean, enabled: Boolean, onClick: () -> Unit) {
    val p = Theme.palette
    val fill by animateColorAsState(if (isOn) p.action.soft else p.card, tween(160), label = "craving")
    Column(
        Modifier.graphicsLayer { alpha = if (enabled) 1f else 0.5f }.semantics { selected = isOn }.tap(enabled, pressed = 0.94f, onClick = onClick).cardBackground(24.dp, fill)
            .then(if (isOn) Modifier.border(2.5.dp, p.action.ink, RoundedCornerShape(24.dp)) else Modifier)
            .heightIn(min = 92.dp).padding(horizontal = 6.dp, vertical = 8.dp).testTag("craving-${craving.raw}"),
        Arrangement.spacedBy(6.dp, Alignment.CenterVertically), Alignment.CenterHorizontally,
    ) {
        FoodImage(cravingArts[craving] ?: "plat", 42.dp)
        Text(label, style = Type.note(FontWeight.SemiBold), color = p.ink, maxLines = 2, textAlign = TextAlign.Center)
    }
}

private val cravingArts = mapOf(
    Craving.SPICY to "epices", Craving.QUICK to "oeuf", Craving.COMFORTING to "casserole", Craving.LIGHT to "courgette", Craving.FRESH to "citron",
    Craving.CRUNCHY to "radis", Craving.CREAMY to "avocat", Craving.NO_COOKING to "salade", Craving.ONE_POT to "casserole", Craving.OVEN to "patate",
    Craving.GRILLED to "saucisse", Craving.SOUP to "soupe", Craving.SALAD to "salade", Craving.PASTA to "pates", Craving.RICE to "riz", Craving.POTATOES to "patate",
    Craving.EGGS to "oeufs", Craving.FISH to "saumon", Craving.CHICKEN to "poulet", Craving.BEEF to "boeuf", Craving.PORK to "porc", Craving.VEGETARIAN to "lentilles",
    Craving.LEGUMES to "haricots", Craving.CHEESE to "fromage", Craving.SWEET to "fraise", Craving.ASIAN to "riz", Craving.ITALIAN to "pizza", Craving.MEXICAN to "tortilla",
    Craving.INDIAN to "poischiche", Craving.MEDITERRANEAN to "tomate", Craving.ORIENTAL to "semoule", Craving.FRENCH to "croissant",
)

/** Libellé traduit d'une envie (`CravingText.label` iOS). */
@Composable
fun cravingLabel(craving: Craving): String = stringResource(
    when (craving) {
        Craving.SPICY -> R.string.epice
        Craving.QUICK -> R.string.rapide
        Craving.COMFORTING -> R.string.reconfortant
        Craving.LIGHT -> R.string.leger
        Craving.FRESH -> R.string.frais
        Craving.CRUNCHY -> R.string.croquant
        Craving.CREAMY -> R.string.cremeux
        Craving.NO_COOKING -> R.string.sans_cuisson
        Craving.ONE_POT -> R.string.tout_en_une_casserole
        Craving.OVEN -> R.string.au_four
        Craving.GRILLED -> R.string.grille
        Craving.SOUP -> R.string.soupe
        Craving.SALAD -> R.string.salade
        Craving.PASTA -> R.string.pates
        Craving.RICE -> R.string.riz
        Craving.POTATOES -> R.string.pommes_de_terre
        Craving.EGGS -> R.string.ufs
        Craving.FISH -> R.string.poisson
        Craving.CHICKEN -> R.string.poulet
        Craving.BEEF -> R.string.boeuf
        Craving.PORK -> R.string.porc
        Craving.VEGETARIAN -> R.string.vegetarien
        Craving.LEGUMES -> R.string.legumineuses
        Craving.CHEESE -> R.string.fromage
        Craving.SWEET -> R.string.sucre_29be
        Craving.ASIAN -> R.string.asiatique
        Craving.ITALIAN -> R.string.italien
        Craving.MEXICAN -> R.string.mexicain
        Craving.INDIAN -> R.string.indien
        Craving.MEDITERRANEAN -> R.string.mediterraneen
        Craving.ORIENTAL -> R.string.oriental
        Craving.FRENCH -> R.string.cuisine_francaise
    },
)
