package app.shreddish.core

/**
 * Réglages de génération enregistrés (forme de `Preferences` iOS, partie utile à l'IA) et leur traduction en
 * message pour l'IA et en contraintes de validation (portage de `promptPreferences` et `constraints(targets:)`).
 */
data class GenerationSettings(
    val mealsPerDay: Int = 4,
    val maxPrepMinutes: Int = 20,
    /**
     * Budget courses de la semaine POUR UNE PORTION (ce que mange une personne adulte du foyer), tel que saisi, devise
     * locale (2026-12-15). Le budget du foyer suit le nombre de portions (`budget(days, portions)`).
     */
    val weeklyBudget: Double = 60.0,
    /** Dépassement toléré, 0 à 0,20. */
    val tolerance: Double = 0.10,
    val excludedFoods: List<String> = emptyList(),
    val likedFoods: List<String> = emptyList(),
    val equipment: List<String> = emptyList(),
    val batchCooking: Boolean = false,
    /** Allergies du foyer entier (utilisateur et membres). */
    val allergies: List<String> = emptyList(),
    val availability: IngredientAvailability = IngredientAvailability.EVERYWHERE,
    val supplements: List<OwnedSupplement> = emptyList(),
    /** Heure d'entraînement, minutes depuis minuit. */
    val trainingTimeMinutes: Int? = null,
    val eatingWindow: EatingWindow? = null,
    val diets: List<Diet> = emptyList(),
    /** Structure de la journée choisie (spec 026) ; null : automatique. */
    val dayStructure: List<DaySlot>? = null,
    /** Achats malins acceptés (spec 027, FR-2711). */
    val acceptedSmartBuys: Set<String> = emptySet(),
    /** Façon de manger (spec 027, FR-2719). */
    val variety: Variety = Variety.BALANCED,
) {
    /** Nombre de repas : celui de la structure choisie, sinon le réglage. */
    val effectiveMealsPerDay get() = dayStructure?.size ?: mealsPerDay

    /**
     * Budget du foyer pour une période de 1 à 7 jours : budget saisi × portions du foyer, au prorata des jours
     * (spec 021 ; 2026-12-15). `portions` : `Household.portions` (1 = utilisateur seul).
     */
    fun budget(days: Int, portions: Double) = weeklyBudget * maxOf(portions, 1.0) * days.coerceIn(1, 7) / 7

    /** Plafond du foyer pour une période : budget de la période × (1 + tolérance). */
    fun budgetCeiling(days: Int, portions: Double) = budget(days, portions) * (1 + tolerance)

    /** `language` : langue des plats, null en français (spec 017, FR-1712). */
    fun promptPreferences(trainingSessionsPerWeek: Int?, language: String?) = PromptPreferences(
        mealsPerDay = effectiveMealsPerDay, maxPrepMinutes = maxPrepMinutes, weeklyBudgetEur = weeklyBudget,
        budgetTolerance = tolerance, allergies = AllergyGuard.promptAllergies(allergies), dislikedFoods = excludedFoods,
        likedFoods = likedFoods, equipment = equipment, batchCooking = batchCooking, ingredientAvailability = availability,
        ownedSupplements = supplements, trainingTime = trainingTimeMinutes?.let(::clockText),
        trainingSessionsPerWeek = trainingSessionsPerWeek, eatingWindow = eatingWindow?.label,
        diets = diets.takeIf { it.isNotEmpty() }?.map { it.id }, language = language,
        dayStructure = dayStructure?.map { PromptSlot(it.type, it.time) }, acceptedSmartBuys = acceptedSmartBuys.sorted(),
        variety = variety,
    )

    fun constraints(targets: MacroTotals, costLimitEur: Double? = null) = GenerationConstraints(
        targets = targets, mealsPerDay = effectiveMealsPerDay, maxPrepMinutes = maxPrepMinutes, weeklyBudgetEur = weeklyBudget,
        budgetTolerance = tolerance, batchCooking = batchCooking, allergies = allergies, excludedFoods = excludedFoods,
        costLimitEur = costLimitEur, ownedSupplements = supplements.map { it.name }, eatingWindow = eatingWindow, diets = diets,
        dayStructure = dayStructure,
    )

    /** Contexte de génération d'une portion : budget saisi (une portion) ramené en euros France par `priceFactor`. */
    fun context(targets: MacroTotals, goal: Goal, trainingSessionsPerWeek: Int?, language: String?, cache: FoodMatchCache, priceFactor: Double = 1.0) =
        GenerationContext.of(targets, goal, promptPreferences(trainingSessionsPerWeek, language), constraints(targets), priceFactor, cache)

    companion object {
        /** Langue des plats : celle de l'appareil, null en français. */
        fun outputLanguage(code: String) = code.takeUnless { it == "fr" || it.isEmpty() }
    }
}
