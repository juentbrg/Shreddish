package app.shreddish.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/**
 * Envie choisie au remplacement d'un repas (« Une envie particulière ? », spec 014, FR-1411, portage de `Craving.swift`) :
 * liste fermée, jamais de texte libre dans le prompt. Identifiants envoyés à l'IA dans `cravings`.
 */
@Serializable
enum class Craving(val raw: String, val food: String? = null) {
    @SerialName("spicy") SPICY("spicy"), @SerialName("quick") QUICK("quick"), @SerialName("comforting") COMFORTING("comforting"),
    @SerialName("light") LIGHT("light"), @SerialName("fresh") FRESH("fresh"), @SerialName("crunchy") CRUNCHY("crunchy"),
    @SerialName("creamy") CREAMY("creamy"), @SerialName("no_cooking") NO_COOKING("no_cooking"), @SerialName("one_pot") ONE_POT("one_pot"),
    @SerialName("oven") OVEN("oven"), @SerialName("grilled") GRILLED("grilled"), @SerialName("soup") SOUP("soup"),
    @SerialName("salad") SALAD("salad"), @SerialName("pasta") PASTA("pasta", "pâtes"), @SerialName("rice") RICE("rice", "riz"),
    @SerialName("potatoes") POTATOES("potatoes", "pomme de terre"), @SerialName("eggs") EGGS("eggs", "œuf"),
    @SerialName("fish") FISH("fish", "poisson"), @SerialName("chicken") CHICKEN("chicken", "poulet"), @SerialName("beef") BEEF("beef", "bœuf"),
    @SerialName("pork") PORK("pork", "porc"), @SerialName("vegetarian") VEGETARIAN("vegetarian"), @SerialName("legumes") LEGUMES("legumes", "lentilles"),
    @SerialName("cheese") CHEESE("cheese", "fromage"), @SerialName("sweet") SWEET("sweet"), @SerialName("asian") ASIAN("asian"),
    @SerialName("italian") ITALIAN("italian"), @SerialName("mexican") MEXICAN("mexican"), @SerialName("indian") INDIAN("indian"),
    @SerialName("mediterranean") MEDITERRANEAN("mediterranean"), @SerialName("oriental") ORIENTAL("oriental"), @SerialName("french") FRENCH("french");

    /** Compatible avec les régimes et les aliments bannis (une envie « porc » n'est jamais proposée en halal). */
    fun allowed(diets: List<Diet>, excluded: List<String>): Boolean {
        val name = food ?: return true
        val probe = MealDTO(MealType.LUNCH, name, emptyList(), emptyList(), 0, 0.0, 0.0, 0.0, 0.0, 0.0)
        return Diets.violation(probe, diets) == null && AIOutputValidator.excludedFood(probe, excluded) == null
    }

    companion object {
        /** Envies au plus par remplacement. */
        const val MAX_PICKED = 3
        fun of(raw: String) = entries.firstOrNull { it.raw == raw }
    }
}
