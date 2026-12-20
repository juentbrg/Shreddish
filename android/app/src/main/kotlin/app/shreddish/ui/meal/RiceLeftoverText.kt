package app.shreddish.ui.meal

import androidx.compose.runtime.Composable
import androidx.compose.ui.res.stringResource
import app.shreddish.R
import app.shreddish.core.MealType
import app.shreddish.core.MeasureUnit
import app.shreddish.core.PrepSessionDTO
import app.shreddish.core.RigidStarch
import app.shreddish.core.roundedSwift
import app.shreddish.data.PlanWithDays

/**
 * Restes de riz prévus (spec 033 ; `RiceLeftoverText` iOS) : textes de la liste de courses (FR-3312) et de la session de
 * batch cooking (FR-3313), quantités du foyer. Fiche du repas : `RiceLeftoverNote` (FR-3307).
 */
class RiceLeftoverText(private val plan: PlanWithDays, private val parts: Map<MealType, String>) {
    private val locale = java.util.Locale.getDefault()
    val days = plan.days.map { it.dto }

    /** « lundi soir » : jour et moment d'un repas du planning. */
    fun label(day: Int, index: Int): String? {
        val other = plan.days.firstOrNull { it.day.offset == day } ?: return null
        val type = other.meals.getOrNull(index)?.type ?: return null
        return other.day.day.dayOfWeek.getDisplayName(java.time.format.TextStyle.FULL, locale).lowercase(locale) + " " + parts[type]
    }

    fun label(slot: RigidStarch.MealSlot) = label(slot.day, slot.index)

    fun capitalized(text: String) = text.replaceFirstChar { it.titlecase(locale) }
}

/** Moments du repas (« matin », « midi »…), comme `RecipeGenerator.mealPart` iOS. */
@Composable
fun rememberRiceLeftoverText(plan: PlanWithDays): RiceLeftoverText {
    val parts = mapOf(
        MealType.BREAKFAST to stringResource(R.string.matin_b3fb), MealType.LUNCH to stringResource(R.string.midi),
        MealType.SNACK to stringResource(R.string.collation_aee2), MealType.DINNER to stringResource(R.string.soir),
    )
    return androidx.compose.runtime.remember(plan, parts) { RiceLeftoverText(plan, parts) }
}

/** Liste de courses : une ligne par paire de repas qui prennent le riz de cette ligne (riz cru du foyer). */
@Composable
fun riceShoppingLines(text: RiceLeftoverText, lineKey: String, accepted: Set<String>, portions: Double): List<String> {
    if (!RigidStarch.isRiceLine(lineKey)) return emptyList()
    return RigidStarch.leftovers(lineKey, text.days, accepted).mapNotNull { pair ->
        val cook = text.label(pair.cookDay, pair.cookIndex) ?: return@mapNotNull null
        val reuse = text.label(pair.reuseDay, pair.reuseIndex) ?: return@mapNotNull null
        val total = quantityText(((pair.cookRawG + pair.reuseRawG) * portions).roundedSwift(), MeasureUnit.G)
        text.capitalized(stringResource(R.string.et_cru_en_une_fois, cook, reuse, total))
    }
}

/** Session de batch cooking : riz cuit pendant la session pour les repas des 24 h suivantes, le jour même ensuite. */
@Composable
fun riceSessionLines(text: RiceLeftoverText, session: PrepSessionDTO, portions: Double): List<String> {
    val rice = RigidStarch.sessionRice(text.days, session) ?: return emptyList()
    val lines = mutableListOf<String>()
    val cooked = rice.cooked.mapNotNull { text.label(it) }
    if (cooked.isNotEmpty()) {
        val total = quantityText((rice.rawG * portions).roundedSwift(), MeasureUnit.G)
        lines += stringResource(R.string.riz_cuis_en_cru_en_une_fois, total, cooked.joinToString(", "))
    }
    val later = rice.sameDay.mapNotNull { text.label(it) }
    if (later.isNotEmpty()) lines += stringResource(R.string.riz_de_cuis_le_le_jour_meme, later.joinToString(", "))
    return lines
}
