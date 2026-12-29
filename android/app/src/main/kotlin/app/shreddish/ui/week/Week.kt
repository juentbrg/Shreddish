package app.shreddish.ui.week

import androidx.compose.material.icons.outlined.LightMode
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import app.shreddish.R
import app.shreddish.core.MealType
import app.shreddish.data.MealEntity
import app.shreddish.data.PlanWithDays
import app.shreddish.ui.theme.Theme
import java.time.LocalDate

/** Actions sur les plannings (onglet Repas, historique). `plan` : ouvre « Planifier » à partir d'un jour. */
class WeekActions(
    val plan: (LocalDate) -> Unit,
    val delete: (String) -> Unit,
    val openMeal: (Long) -> Unit = {},
    /** Autre idée de l'IA pour un repas selon les envies choisies (« Une envie particulière ? »). */
    val replaceMeal: (Long, List<app.shreddish.core.Craving>) -> Unit = { _, _ -> },
    /** Envies et recettes sauvegardées proposées à la place d'un repas, et choix (repas, recette). */
    val replaceOptions: suspend (Long) -> app.shreddish.ui.meal.ReplaceOptions = { app.shreddish.ui.meal.ReplaceOptions(emptyList(), emptyList()) },
    val placeRecipe: (Long, String) -> Unit = { _, _ -> },
    val regenerateDay: (Long) -> Unit = {},
    val undo: () -> Unit = {},
    val dismissUndo: () -> Unit = {},
    val openPrep: (String, Int?) -> Unit = { _, _ -> },
    /** « Réduire le coût » (spec 027) d'un planning. */
    val reduceCost: (String) -> Unit = {},
    /**
     * Bandeau du budget d'un planning (courses du foyer), vu à chaque ouverture et pas seulement après une action :
     * alerte au-dessus du plafond, information sous le plafond (2026-12-15) ; null : rien à montrer ou effacé.
     */
    val budgetNotice: suspend (PlanWithDays) -> BudgetNoticeText? = { null },
    val history: () -> Unit = {},
    val share: (PlanWithDays) -> Unit = {},
    /** Repas à venir qui contiennent un aliment banni. */
    val bannedMeals: suspend () -> List<MealEntity> = { emptyList() },
    val replaceAll: (List<Long>) -> Unit = {},
    /** Ticket de la semaine (tous les repas, mangés compris) et préférences pour le budget. */
    val budget: suspend (PlanWithDays) -> WeekBudget? = { null },
    /** Onglet Courses, depuis les courses estimées. */
    val openShopping: () -> Unit = {},
)

/** Ticket estimé d'un planning face au budget. */
class WeekBudget(val summary: app.shreddish.core.ShoppingSummary, val preferences: app.shreddish.data.PreferencesEntity, val portions: Double = 1.0)

/** Bandeau du budget : position des courses du foyer et texte (`budgetNotice` iOS). */
data class BudgetNoticeText(val standing: app.shreddish.core.BudgetStanding, val text: String)

/** Données de la journée affichée en plus du planning. */
class DayExtras(
    val allergies: List<String> = emptyList(), val undoable: app.shreddish.ReplacedMeal? = null, val portions: Double = 1.0,
    /** Ajustement auto des cibles (spec 002, US2), vu à l'ouverture et pas seulement dans Profil. */
    val calibrationMessage: String? = null,
    val dismissCalibration: () -> Unit = {},
    val dismissWarning: () -> Unit = {},
    /** Planning de la dernière action : avertissement et « Réduire le coût » sur lui seul ; null : partout. */
    val warningPlanId: String? = null,
    /** Planning visé par une alerte (budget, allergène, jour hors cible) : affiché à la fin de la génération. */
    val alertPlanId: String? = null,
    /** Aliments bannis : le bandeau des repas concernés se met à jour dès qu'un aliment est banni (`@Query` iOS). */
    val excludedFoods: List<String> = emptyList(),
)

/** Feuille « Une envie particulière ? » du repas choisi. */
@Composable
internal fun ReplaceMealSheet(meal: MealEntity?, actions: WeekActions, dismiss: () -> Unit) {
    if (meal == null) return
    app.shreddish.ui.meal.ReplaceMealDialog(
        meal.id, meal.name, actions.replaceOptions, replace = { actions.replaceMeal(meal.id, it) }, pick = { actions.placeRecipe(meal.id, it) },
        dismiss = dismiss,
    )
}

@Composable
fun SectionTitle(title: String, trailing: String? = null) = app.shreddish.ui.market.SectionHead(title, note = trailing)

private data class TileStyle(val icon: ImageVector, val soft: @Composable () -> Color, val ink: @Composable () -> Color)

private fun tile(type: MealType) = when (type) {
    // Mêmes symboles que l'app iOS : lever du soleil, soleil, carotte, lune étoilée.
    MealType.BREAKFAST -> TileStyle(app.shreddish.ui.ShreddishIcons.Sunrise, { Theme.palette.carbsSoft }, { Theme.palette.carbsInk })
    MealType.LUNCH -> TileStyle(Icons.Outlined.LightMode, { Theme.palette.successSoft }, { Theme.palette.success })
    MealType.SNACK -> TileStyle(app.shreddish.ui.ShreddishIcons.Carrot, { Theme.palette.proteinSoft }, { Theme.palette.proteinInk })
    MealType.DINNER -> TileStyle(app.shreddish.ui.ShreddishIcons.MoonStars, { Theme.palette.plumSoft }, { Theme.palette.plumInk })
}

/** Encre du moment du repas (libellé « Déjeuner · 12:30 »). */
@Composable
fun mealTypeInk(type: MealType) = tile(type).ink()

@Composable
fun mealTypeLabel(type: MealType) = stringResource(
    when (type) {
        MealType.BREAKFAST -> R.string.petit_dejeuner
        MealType.LUNCH -> R.string.dejeuner
        MealType.SNACK -> R.string.collation_71fd
        MealType.DINNER -> R.string.diner
    },
)

@Composable
fun MealTile(type: MealType, size: Int = 44) {
    val style = tile(type)
    Box(Modifier.size(size.dp).background(style.soft(), RoundedCornerShape((size * 0.3).dp)), contentAlignment = Alignment.Center) {
        Icon(style.icon, null, tint = style.ink(), modifier = Modifier.size((size * 0.5).dp))
    }
}

/** Bandeau teinté du moment du repas, symbole au centre (carte de recette, `tileColors` iOS). */
@Composable
fun MealTypeBand(type: MealType, modifier: Modifier = Modifier) {
    val style = tile(type)
    Box(modifier.fillMaxWidth().heightIn(min = 76.dp).background(style.soft()), contentAlignment = Alignment.Center) {
        Icon(style.icon, null, tint = style.ink(), modifier = Modifier.size(30.dp))
    }
}
