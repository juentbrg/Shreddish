package app.shreddish.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
enum class SupplementKind(val raw: String) {
    @SerialName("macro") MACRO("macro"), @SerialName("dose") DOSE("dose");

    companion object {
        /** Devine la nature depuis le nom ; modifiable par l'utilisateur. */
        fun infer(name: String): SupplementKind {
            val key = TextNormalizer.basic(name)
            val macroWords = listOf("whey", "protein", "proteine", "caseine", "casein", "gainer", "barre", "isolat", "mass")
            return if (macroWords.any { key.contains(it) }) MACRO else DOSE
        }
    }
}

@Serializable
enum class SupplementUnit(val raw: String) {
    @SerialName("g") G("g"), @SerialName("mg") MG("mg"), @SerialName("µg") UG("µg"), @SerialName("ml") ML("ml"),
    @SerialName("gelule") GELULE("gelule"), @SerialName("comprime") COMPRIME("comprime"), @SerialName("sachet") SACHET("sachet"),
}

/** Détail d'un complément possédé (spec 007). */
@Serializable
data class SupplementInfo(
    val kind: SupplementKind? = null,
    val servingG: Double? = null,
    val kcalPerServing: Double? = null,
    val proteinPerServingG: Double? = null,
    val carbsPerServingG: Double? = null,
    val fatPerServingG: Double? = null,
    val doseAmount: Double? = null,
    val doseUnit: SupplementUnit? = null,
    val dosesPerDay: Int? = null,
    val flavor: String? = null,
) {
    fun resolvedKind(name: String) = kind ?: SupplementKind.infer(name)
}

/** Complément possédé envoyé à l'IA (spec 007), JSON snake_case comme l'app iOS. */
@Serializable
data class OwnedSupplement(
    val name: String,
    val kind: SupplementKind,
    @SerialName("serving_g") val servingG: Double? = null,
    @SerialName("kcal_per_serving") val kcalPerServing: Double? = null,
    @SerialName("protein_g_per_serving") val proteinGPerServing: Double? = null,
    @SerialName("carbs_g_per_serving") val carbsGPerServing: Double? = null,
    @SerialName("fat_g_per_serving") val fatGPerServing: Double? = null,
    val dose: String? = null,
    @SerialName("doses_per_day") val dosesPerDay: Int? = null,
    val flavor: String? = null,
) {
    /** Macros pour `grams` g d'après la dose saisie ; null sans valeurs saisies. */
    fun macros(grams: Double?): MacroTotals? {
        if (kind != SupplementKind.MACRO || grams == null) return null
        val serving = servingG ?: return null
        if (serving <= 0) return null
        val protein = proteinGPerServing ?: return null
        val factor = grams / serving
        val carbs = carbsGPerServing ?: 0.0
        val fat = fatGPerServing ?: 0.0
        val kcal = kcalPerServing ?: (4 * protein + 4 * carbs + 9 * fat)
        return MacroTotals(kcal * factor, protein * factor, carbs * factor, fat * factor)
    }

    /**
     * Quantité d'un complément à macros en g (spec 007, FR-605) : l'IA écrit parfois le nombre de doses (« Whey | 1 g »,
     * « 1,5 g (45 g) ») ou des pièces (« 1 piece (30 g) ») ; ramenée à doses × taille de dose, au gramme. Quantité
     * plausible en g, ou complément « dose simple » : inchangé. Portage de `OwnedSupplement.normalized`.
     */
    fun normalized(ingredient: IngredientDTO): IngredientDTO {
        if (kind != SupplementKind.MACRO || ingredient.quantity <= 0) return ingredient
        val serving = servingG?.takeIf { it > 0 } ?: DEFAULT_SERVING_G
        val grams = when (ingredient.measureUnit) {
            // Pièce = dose ; le poids entre parenthèses est parfois celui du total (« 1.5 piece (45 g) ») : taille de dose
            // saisie d'abord.
            MeasureUnit.PIECE -> ingredient.quantity * (servingG?.takeIf { it > 0 } ?: ingredient.pieceG ?: serving)
            MeasureUnit.G, MeasureUnit.ML -> {
                if (ingredient.quantity > MAX_DOSE_COUNT || ingredient.quantity >= serving / 4) return ingredient
                ingredient.quantity * serving
            }
            null -> return ingredient
        }
        return ingredient.copy(quantity = maxOf(1.0, grams.roundedSwift()), unit = MeasureUnit.G.raw, pieceG = null)
    }

    companion object {
        /** Dose supposée d'un complément à macros sans taille de dose saisie (une mesure de whey). */
        const val DEFAULT_SERVING_G = 30.0
        /** Au plus ce nombre, une quantité en g d'un complément à macros est un nombre de doses. */
        const val MAX_DOSE_COUNT = 4.0

        fun of(name: String, info: SupplementInfo = SupplementInfo()): OwnedSupplement {
            val flavor = info.flavor?.trim()?.ifEmpty { null }
            return when (val kind = info.resolvedKind(name)) {
                SupplementKind.MACRO -> OwnedSupplement(
                    name, kind, info.servingG, info.kcalPerServing, info.proteinPerServingG, info.carbsPerServingG, info.fatPerServingG,
                    flavor = flavor,
                )
                SupplementKind.DOSE -> {
                    val dose = info.doseAmount?.let { amount ->
                        val value = if (amount.roundedSwift() == amount) amount.toLong().toString() else amount.toString()
                        "$value ${(info.doseUnit ?: SupplementUnit.G).raw}"
                    }
                    OwnedSupplement(name, kind, dose = dose, dosesPerDay = info.dosesPerDay, flavor = flavor)
                }
            }
        }
    }
}

/** Prises de compléments « dose » placées par l'application (portage de `SupplementPlacement`, spec 010). */
object SupplementPlacement {
    /** « Créatine : 5 g » ou « Oméga-3 : 1 gelule, 2 fois par jour ». */
    fun doses(supplements: List<OwnedSupplement>): List<String> = supplements.filter { it.kind == SupplementKind.DOSE }.map { s ->
        buildString {
            append(s.name)
            s.flavor?.let { append(" goût $it") }
            s.dose?.let { append(" : $it") }
            s.dosesPerDay?.takeIf { it > 1 }?.let { append(", $it fois par jour") }
        }
    }

    /** Repas qui reçoit les prises : premier à partir de l'heure d'entraînement, sinon le déjeuner, sinon le premier. */
    fun hostIndex(meals: List<MealDTO>, trainingTimeMinutes: Int?): Int? {
        if (meals.isEmpty()) return null
        if (trainingTimeMinutes != null) {
            meals.indices.filter { (clockMinutes(meals[it].time) ?: -1) >= trainingTimeMinutes }
                .minByOrNull { clockMinutes(meals[it].time) ?: 0 }?.let { return it }
        }
        return meals.indexOfFirst { it.type == MealType.LUNCH }.takeIf { it >= 0 } ?: 0
    }
}
