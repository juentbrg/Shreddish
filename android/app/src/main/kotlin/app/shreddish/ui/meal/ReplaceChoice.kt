package app.shreddish.ui.meal

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.Craving
import app.shreddish.core.TextNormalizer
import app.shreddish.data.SavedRecipeEntity
import app.shreddish.ui.Format
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.week.MealTile
import app.shreddish.ui.week.mealTypeLabel

/** Ce qu'on peut choisir à la place d'un repas : envies compatibles (régimes, aliments bannis) et recettes sauvegardées. */
class ReplaceOptions(val cravings: List<Craving>, val recipes: List<SavedRecipeEntity>)

/**
 * « Une envie particulière ? » (iOS `ReplaceMealSheet`, spec 014 FR-1410 et FR-1411) : envies tirées d'une liste fermée
 * par autocomplétion, puis autre idée de l'IA ; ou recette sauvegardée placée sans IA.
 */
@Composable
fun ReplaceMealDialog(
    mealId: Long, mealName: String, options: suspend (Long) -> ReplaceOptions,
    replace: (List<Craving>) -> Unit, pick: (String) -> Unit, dismiss: () -> Unit,
) {
    val loaded by produceState(ReplaceOptions(emptyList(), emptyList()), mealId) { value = options(mealId) }
    var query by rememberSaveable { mutableStateOf("") }
    var picked by rememberSaveable { mutableStateOf(listOf<Craving>()) }
    val labels = Craving.entries.associateWith { cravingLabel(it) }
    val typed = TextNormalizer.basic(query)
    // Nom qui contient le texte tapé (accents et casse ignorés), début de mot d'abord, 5 au plus.
    val suggestions = if (typed.isEmpty()) emptyList() else loaded.cravings.filter { it !in picked }
        .map { it to TextNormalizer.basic(labels.getValue(it)) }.filter { it.second.contains(typed) }
        .sortedWith(compareBy({ if (it.second.startsWith(typed)) 0 else 1 }, { it.second })).take(5).map { it.first }
    fun add(craving: Craving) {
        if (picked.size < Craving.MAX_PICKED && craving !in picked) picked = picked + craving
        query = ""
    }
    AlertDialog(
        onDismissRequest = dismiss,
        title = { Text(stringResource(R.string.une_envie_particuliere)) },
        text = {
            Column(Modifier.heightIn(max = 520.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(stringResource(R.string.et_sa_recette_seront_remplaces, mealName), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                if (picked.isNotEmpty()) {
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        picked.forEach { craving ->
                            // Libellé lu « Retirer l'envie … » (iOS), croix décorative.
                            val remove = stringResource(R.string.retirer_l_envie, labels.getValue(craving))
                            Text(
                                labels.getValue(craving) + "  ✕",
                                Modifier.heightIn(min = 36.dp).background(Theme.palette.wheat.copy(alpha = 0.5f), RoundedCornerShape(50))
                                    .clickable(role = androidx.compose.ui.semantics.Role.Button) { picked = picked - craving }
                                    .clearAndSetSemantics { contentDescription = remove; role = androidx.compose.ui.semantics.Role.Button }
                                    .padding(horizontal = 12.dp, vertical = 8.dp),
                                style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink,
                            )
                        }
                    }
                }
                if (picked.size < Craving.MAX_PICKED) {
                    OutlinedTextField(
                        query, { query = it }, Modifier.fillMaxWidth().testTag("cravingField"),
                        placeholder = { Text(stringResource(R.string.epice_asiatique_rapide)) }, singleLine = true,
                        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.None, autoCorrectEnabled = false, imeAction = ImeAction.Done),
                        keyboardActions = KeyboardActions(onDone = { suggestions.firstOrNull()?.let(::add) }),
                    )
                    suggestions.forEach { craving ->
                        Text(
                            labels.getValue(craving),
                            Modifier.fillMaxWidth().clickable { add(craving) }.padding(horizontal = 12.dp, vertical = 10.dp).testTag("craving-${craving.raw}"),
                            style = MaterialTheme.typography.bodyLarge, color = Theme.palette.ink,
                        )
                    }
                }
                // Action principale en pilule pleine (`PillButtonStyle` iOS).
                app.shreddish.ui.PillButton(
                    stringResource(if (picked.isEmpty()) R.string.autre_idee_au_hasard else R.string.trouver_une_idee), Modifier.padding(vertical = 6.dp).testTag("replaceWithIdea"),
                ) { dismiss(); replace(picked) }
                if (loaded.recipes.isNotEmpty()) {
                    Text(stringResource(R.string.ou_une_de_tes_recettes), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, color = Theme.palette.ink)
                    Text(stringResource(R.string.sans_ia_quantites_ajustees_a_ce_qu), style = MaterialTheme.typography.bodySmall, color = Theme.palette.muted)
                    for (recipe in loaded.recipes) {
                        Row(
                            Modifier.fillMaxWidth().background(Theme.palette.card, RoundedCornerShape(16.dp)).clickable { dismiss(); pick(recipe.id) }
                                .padding(10.dp).testTag("chooseRecipe"),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
                        ) {
                            MealTile(recipe.type, 36)
                            Column(Modifier.weight(1f)) {
                                Text(recipe.name, style = MaterialTheme.typography.bodyMedium, fontWeight = FontWeight.SemiBold, color = Theme.palette.ink)
                                Text("${mealTypeLabel(recipe.type)} · ${Format.kcal(recipe.kcal)}", style = MaterialTheme.typography.labelSmall, color = Theme.palette.muted)
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {},
        dismissButton = { TextButton(onClick = dismiss) { Text(stringResource(R.string.annuler)) } },
    )
}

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
