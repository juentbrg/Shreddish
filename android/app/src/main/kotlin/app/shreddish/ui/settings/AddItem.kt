package app.shreddish.ui.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.FoodArt
import app.shreddish.core.TextNormalizer
import app.shreddish.ui.FoodNames
import app.shreddish.ui.Haptics
import app.shreddish.ui.Suggestions
import app.shreddish.ui.market.*
import app.shreddish.ui.rememberHapticView
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Type

/** Même nom, sans accent ni casse. */
internal fun List<String>.has(name: String): Boolean = TextNormalizer.basic(name).let { key -> any { TextNormalizer.basic(it) == key } }
internal fun List<String>.without(name: String): List<String> = TextNormalizer.basic(name).let { key -> filter { TextNormalizer.basic(it) != key } }
internal fun List<String>.toggled(name: String): List<String> = if (has(name)) without(name) else this + name

/**
 * Ajout à une liste (allergie, équipement, complément, aliment) : recherche dans les suggestions, ou nom libre. `added` : déjà dans la
 * liste, pas reproposés ; `showsArt` : dessin de l'aliment devant chaque proposition.
 */
@Composable
fun AddItemSheet(title: String, placeholder: String, suggestions: List<String>, added: List<String>, dismiss: () -> Unit, showsArt: Boolean = false, add: (String) -> Unit) {
    var query by rememberSaveable { mutableStateOf("") }
    val trimmed = query.trim()
    val context = LocalContext.current
    val matches = remember(query, added) {
        val key = TextNormalizer.singular(query)
        val known = added.map(TextNormalizer::singular).toSet()
        suggestions.filter { TextNormalizer.singular(it) !in known }
            .filter { key.isEmpty() || TextNormalizer.singular(it).contains(key) || TextNormalizer.singular(FoodNames.label(context, it)).contains(key) }.take(24)
    }
    // Nom libre, sauf s'il figure déjà dans les propositions ou dans la liste.
    val isNew = trimmed.isNotEmpty() && (matches + added).none { TextNormalizer.basic(it) == TextNormalizer.basic(trimmed) || TextNormalizer.basic(FoodNames.label(context, it)) == TextNormalizer.basic(trimmed) }
    val choose: (String) -> Unit = { add(it); dismiss() }
    MarketSheet(dismiss) {
        val focus = remember { FocusRequester() }
        LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
        SheetPage(title, closeLabel = stringResource(R.string.annuler)) {
            FieldBox(
                query, { query = it }, Modifier.focusRequester(focus).testTag("addItemField"), placeholder = placeholder, icon = "search",
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions { (if (isNew) trimmed else matches.firstOrNull())?.let(choose) },
            )
            Wrap {
                if (isNew) Chip(stringResource(R.string.ajouter_720f, trimmed), true, Modifier.testTag("addFreeItem"), icon = "plus") { choose(trimmed) }
                for (item in matches) Chip(FoodNames.label(item), false, Modifier.testTag("suggestion-$item"), art = if (showsArt) FoodArt.art(item) else null) { choose(item) }
            }
        }
    }
}

/** Allergies en pastilles : les 14 allergènes réglementaires, les ajouts libres, « Autre ». */
@Composable
fun AllergyPicker(items: List<String>, onChange: (List<String>) -> Unit) {
    var adding by rememberSaveable { mutableStateOf(false) }
    val view = rememberHapticView()
    val p = Theme.palette
    Wrap {
        for (item in Suggestions.allergens + items.filterNot(Suggestions.allergens::has)) {
            val on = items.has(item)
            val interaction = remember { MutableInteractionSource() }
            Row(
                Modifier.springPress(interaction).toggleable(on, interaction, null, role = Role.Checkbox) { Haptics.tick(view); onChange(items.toggled(item)) }.testTag("allergy-$item")
                    .then(if (on) Modifier.background(p.action.ink, CircleShape) else Modifier.cardBackground(22.dp)).heightIn(min = 44.dp).padding(horizontal = 16.dp),
                Arrangement.spacedBy(7.dp), Alignment.CenterVertically,
            ) {
                val ink = if (on) p.action.soft else p.ink
                if (on) Ico("alert", 17.dp, tint = ink)
                Text(FoodNames.label(item), style = Type.sub(FontWeight.SemiBold), color = ink)
            }
        }
        Chip(stringResource(R.string.autre), false, Modifier.testTag("addAllergy"), icon = "plus", inset = true) { adding = true }
    }
    if (adding) AddItemSheet(stringResource(R.string.autre_allergie), stringResource(R.string.ex_kiwi), Suggestions.foods, items, { adding = false }) { if (!items.has(it)) onChange(items + it) }
}
