package app.shreddish.core

/**
 * Réglages de génération enregistrés (forme de `Preferences` iOS, partie utile à l'IA) et leur traduction en
 * message pour l'IA et en contraintes de validation (portage de `promptPreferences` et `constraints(targets:)`).
 */
data class GenerationSettings(
    val mealsPerDay: Int = 4,
    val maxPrepMinutes: Int = 20,
    /** Budget courses de la semaine, devise locale. */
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
    val budgetBasis: BudgetBasis = BudgetBasis.CHECKOUT,
    /** Achats malins acceptés (spec 027, FR-2711). */
    val acceptedSmartBuys: Set<String> = emptySet(),
    /** Façon de manger (spec 027, FR-2719). */
    val variety: Variety = Variety.BALANCED,
) {
    /** Nombre de repas : celui de la structure choisie, sinon le réglage. */
    val effectiveMealsPerDay get() = dayStructure?.size ?: mealsPerDay

    /** Budget d'une période de 1 à 7 jours, au prorata (spec 021). */
    fun budget(days: Int) = weeklyBudget * days.coerceIn(1, 7) / 7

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
        dayStructure = dayStructure, budgetBasis = budgetBasis,
    )

    /** Contexte de génération d'une portion (foyer et niveau de prix : 1 tant qu'ils ne sont pas portés). */
    fun context(targets: MacroTotals, goal: Goal, trainingSessionsPerWeek: Int?, language: String?, cache: FoodMatchCache, budgetShare: Double = 1.0) =
        GenerationContext.of(targets, goal, promptPreferences(trainingSessionsPerWeek, language), constraints(targets), budgetShare, cache)

    companion object {
        /** Langue des plats : celle de l'appareil, null en français. */
        fun outputLanguage(code: String) = code.takeUnless { it == "fr" || it.isEmpty() }
    }
}
