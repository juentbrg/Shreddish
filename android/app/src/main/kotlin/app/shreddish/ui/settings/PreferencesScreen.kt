package app.shreddish.ui.settings

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.Diets
import app.shreddish.core.ShoppingHabits
import app.shreddish.core.Variety
import app.shreddish.data.PreferencesEntity
import app.shreddish.ui.Format
import app.shreddish.ui.Labels
import app.shreddish.ui.market.*
import app.shreddish.ui.theme.Theme
import app.shreddish.ui.theme.Tint

/** Préférences de génération (`PreferencesView`, spec 035) : cinq thèmes, chacun sa page. */
enum class PreferencePage(val route: String) { RHYTHM("rhythm"), TASTES("tastes"), HEALTH("health"), BUDGET("budget"), KITCHEN("kitchen") }

@Composable
fun PreferencesScreen(preferences: PreferencesEntity, store: ShoppingHabits.Store, variety: Variety?, open: (PreferencePage) -> Unit, back: () -> Unit) {
    val p = Theme.palette
    val prefs = preferences
    SubPage(stringResource(R.string.preferences_repas), back, subtitle = stringResource(R.string.l_ia_les_respecte_a_chaque_generation), tint = p.neutral, spacing = 12.dp) {
        Tile(stringResource(R.string.rythme), listOf(
            pluralStringResource(R.plurals.repas_f580, prefs.mealsPerDay, prefs.mealsPerDay), stringResource(R.string.min_au_plus, prefs.maxPrepMinutes),
            if (prefs.eatingWindow != null) stringResource(R.string.jeune_37a0) else if (prefs.dayStructure == null) stringResource(R.string.heures_automatiques) else stringResource(R.string.heures_choisies),
        ), p.carbs, "oeuf", "avoine", "prefRhythm") { open(PreferencePage.RHYTHM) }
        Tile(stringResource(R.string.gouts), listOf(
            when (variety) {
                Variety.ROUTINE -> stringResource(R.string.routine)
                Variety.BALANCED -> stringResource(R.string.equilibre)
                Variety.VARIED -> stringResource(R.string.varie)
                null -> stringResource(R.string.variete_automatique)
            }, pluralStringResource(R.plurals.aimes, prefs.likedFoods.size, prefs.likedFoods.size), pluralStringResource(R.plurals.bannis, prefs.excludedFoods.size, prefs.excludedFoods.size),
        ), p.leaf, "avocat", "tomate", "prefTastes") { open(PreferencePage.TASTES) }
        Tile(stringResource(R.string.sante), listOf(
            Diets.all.filter { it.id in prefs.dietIds }.map { Labels.diet(it) }.joinToString(", ").ifEmpty { stringResource(R.string.sans_regime) },
            pluralStringResource(R.plurals.allergies_f0f5, prefs.allergies.size, prefs.allergies.size), pluralStringResource(R.plurals.complements_ee2b, prefs.supplements.size, prefs.supplements.size),
        ), p.action, "epinard", "eau", "prefHealth") { open(PreferencePage.HEALTH) }
        Tile(stringResource(R.string.budget_7aeb), listOf(
            stringResource(R.string.par_semaine_a6e1, Format.money(prefs.weeklyBudget, whole = true)), if (store == ShoppingHabits.Store.SUPERMARKET) stringResource(R.string.hypermarche) else stringResource(R.string.proximite),
        ), p.budget, "ticket", "panier", "prefBudget") { open(PreferencePage.BUDGET) }
        Tile(stringResource(R.string.cuisine), listOfNotNull(
            if (prefs.batchCooking) stringResource(R.string.batch_cooking_31e9) else null, pluralStringResource(R.plurals.equipements, ownedEquipment(prefs).size, ownedEquipment(prefs).size),
        ), p.plum, "toque", "casserole", "prefKitchen") { open(PreferencePage.KITCHEN) }
    }
}

@Composable
private fun Tile(title: String, details: List<String>, tint: Tint, first: String, second: String, tag: String, onClick: () -> Unit) =
    ThemeTile(title, details.joinToString(", "), tint, Modifier.testTag(tag), minHeight = 122.dp, inset = 126.dp, onClick = onClick) {
        Box(Modifier.size(142.dp, 122.dp), contentAlignment = Alignment.Center) {
            FoodImage(first, 56.dp, Modifier.offset((-32).dp, 4.dp))
            FoodImage(second, 64.dp, Modifier.offset(30.dp, 8.dp))
        }
    }
