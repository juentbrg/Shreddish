package app.shreddish.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Ingrédient échangé avec l'IA (portage de `IngredientDTO`). JSON snake_case. */
@Serializable
data class IngredientDTO(
    val name: String,
    val quantity: Double,
    /** Brute telle que reçue ; `g`, `ml` ou `piece` après validation. */
    val unit: String,
    val aisle: Aisle,
    /** Coût calculé par l'application ; l'IA n'envoie plus de prix. */
    @SerialName("cost_eur") val costEur: Double = 0.0,
    @SerialName("unit_price_eur") val unitPriceEur: Double? = null,
    /** Poids d'une pièce en g. */
    @SerialName("piece_g") val pieceG: Double? = null,
    /** Aliment Ciqual rapproché par l'application. */
    @SerialName("food_code") val foodCode: Int? = null,
) {
    val measureUnit get() = MeasureUnit.of(unit)

    /** Poids en g (ml comptés comme g) ; null pour une pièce sans poids connu. */
    val grams: Double?
        get() = when (measureUnit) {
            MeasureUnit.G, MeasureUnit.ML -> quantity
            MeasureUnit.PIECE -> pieceG?.let { quantity * it }
            null -> null
        }
}

/** Repas échangé avec l'IA (portage de `MealDTO`). */
@Serializable
data class MealDTO(
    val type: MealType,
    val name: String,
    val ingredients: List<IngredientDTO>,
    val steps: List<String> = emptyList(),
    @SerialName("prep_minutes") val prepMinutes: Int,
    @SerialName("cost_eur") val costEur: Double = 0.0,
    val kcal: Double,
    @SerialName("protein_g") val proteinG: Double,
    @SerialName("carbs_g") val carbsG: Double,
    @SerialName("fat_g") val fatG: Double,
    @SerialName("prep_session_ref") val prepSessionRef: Int? = null,
    /** Heure conseillée « HH:mm ». */
    val time: String? = null,
) {
    val macros get() = MacroTotals(kcal, proteinG, carbsG, fatG)

    fun withMacros(m: MacroTotals) = copy(kcal = m.kcal, proteinG = m.proteinG, carbsG = m.carbsG, fatG = m.fatG)

    /** Recette pas encore rédigée. */
    val needsRecipe get() = steps.isEmpty()
}
