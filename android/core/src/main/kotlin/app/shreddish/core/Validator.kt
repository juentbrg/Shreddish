package app.shreddish.core

import kotlin.math.abs

/** Contraintes vérifiées localement sur chaque réponse IA (portage de `GenerationConstraints`). */
data class GenerationConstraints(
    val targets: MacroTotals,
    val mealsPerDay: Int,
    val maxPrepMinutes: Int,
    val weeklyBudgetEur: Double,
    /** Dépassement toléré du budget hebdo, 0 à 0,20. */
    val budgetTolerance: Double,
    val batchCooking: Boolean,
    val allergies: List<String>,
    val excludedFoods: List<String>,
    val costLimitEur: Double? = null,
    val ownedSupplements: List<String> = emptyList(),
    val enforceVariety: Boolean = true,
    val eatingWindow: EatingWindow? = null,
    val diets: List<Diet> = emptyList(),
    val dayCount: Int = 7,
    val dayStructure: List<DaySlot>? = null,
    /** Libellés des produits achetés (allergies), branché sur le catalogue de prix. */
    val labels: PurchaseLabels = PurchaseLabels.CATALOG,
) {
    val budgetCeilingEur get() = weeklyBudgetEur * (1 + budgetTolerance)
}

/** Problème trouvé par la validation (portage de `ValidationIssue`) : fatal, corrigé ou avertissement. */
sealed class ValidationIssue(val case: String, vararg args: Pair<String, Any>) {
    /** Forme comparable aux jeux de référence Swift : nom du cas et arguments. */
    val args: Map<String, Any> = args.toMap()

    // Fatals : rejet + nouvel essai.
    data object WrongDays : ValidationIssue("wrongDays")
    data class WrongMealCount(val dayOffset: Int, val count: Int) : ValidationIssue("wrongMealCount", "dayOffset" to dayOffset, "count" to count)
    data class IncompleteMeal(val meal: String) : ValidationIssue("incompleteMeal", "meal" to meal)
    data class InvalidQuantity(val ingredient: String) : ValidationIssue("invalidQuantity", "ingredient" to ingredient)
    data class InvalidUnit(val ingredient: String, val unit: String) : ValidationIssue("invalidUnit", "ingredient" to ingredient, "unit" to unit)
    data class NegativeValue(val meal: String) : ValidationIssue("negativeValue", "meal" to meal)
    data class PrepTooLong(val meal: String, val minutes: Int) : ValidationIssue("prepTooLong", "meal" to meal, "minutes" to minutes)
    data class ExcludedFood(val meal: String, val food: String) : ValidationIssue("excludedFood", "meal" to meal, "food" to food)
    data class Allergen(val meal: String, val food: String) : ValidationIssue("allergen", "meal" to meal, "food" to food)
    data class DietViolation(val meal: String, val food: String, val diet: String) : ValidationIssue("dietViolation", "meal" to meal, "food" to food, "diet" to diet)
    data class PrepSessionCount(val count: Int) : ValidationIssue("prepSessionCount", "_0" to count)
    data class OrphanPrepSessionRef(val meal: String, val ref: Int) : ValidationIssue("orphanPrepSessionRef", "meal" to meal, "ref" to ref)
    data class ImplausibleQuantity(val ingredient: String) : ValidationIssue("implausibleQuantity", "ingredient" to ingredient)
    data class ImplausiblePrice(val ingredient: String) : ValidationIssue("implausiblePrice", "ingredient" to ingredient)
    data class AbsurdCost(val costEur: Double) : ValidationIssue("absurdCost", "costEur" to costEur)
    data class RepetitiveMeal(val name: String, val count: Int) : ValidationIssue("repetitiveMeal", "name" to name, "count" to count)
    // Corrections appliquées.
    data class KcalRecomputed(val meal: String) : ValidationIssue("kcalRecomputed", "meal" to meal)
    data class UnitConverted(val ingredient: String) : ValidationIssue("unitConverted", "ingredient" to ingredient)
    data class PrepSessionRefCleared(val meal: String) : ValidationIssue("prepSessionRefCleared", "meal" to meal)
    data class MealTypeCorrected(val meal: String) : ValidationIssue("mealTypeCorrected", "meal" to meal)
    data class SupplementCostCleared(val meal: String) : ValidationIssue("supplementCostCleared", "meal" to meal)
    data class InvalidTimeCleared(val meal: String) : ValidationIssue("invalidTimeCleared", "meal" to meal)
    data class MealTimesFitted(val dayOffset: Int) : ValidationIssue("mealTimesFitted", "dayOffset" to dayOffset)
    // Avertissements affichés.
    data class DayOffTarget(val dayOffset: Int, val deviation: Double) : ValidationIssue("dayOffTarget", "dayOffset" to dayOffset, "deviation" to deviation)
    data class WeekOverBudgetWithinTolerance(val costEur: Double, val budgetEur: Double) : ValidationIssue("weekOverBudgetWithinTolerance", "costEur" to costEur, "budgetEur" to budgetEur)
    data class WeekOverBudget(val costEur: Double, val ceilingEur: Double) : ValidationIssue("weekOverBudget", "costEur" to costEur, "ceilingEur" to ceilingEur)
    /** Ticket au-dessus du plafond seulement à cause du stock gardé pour la suite (FR-2723) : le mangé reste sous le plafond. */
    data class WeekStockOverCeiling(val costEur: Double, val stockEur: Double, val ceilingEur: Double) :
        ValidationIssue("weekStockOverCeiling", "costEur" to costEur, "stockEur" to stockEur, "ceilingEur" to ceilingEur)
    data class OverCostLimit(val costEur: Double, val limitEur: Double) : ValidationIssue("overCostLimit", "costEur" to costEur, "limitEur" to limitEur)
    data class UnverifiedMeals(val count: Int) : ValidationIssue("unverifiedMeals", "count" to count)
    data object BatchCookingSkipped : ValidationIssue("batchCookingSkipped")
    data class AllergyFlagged(val count: Int) : ValidationIssue("allergyFlagged", "count" to count)

    val isRecomputed get() = this is DayOffTarget
    val isBudget get() = this is WeekOverBudget || this is WeekOverBudgetWithinTolerance || this is WeekStockOverCeiling
}

class ValidationResult<T> {
    val fatal = mutableListOf<ValidationIssue>()
    val corrected = mutableListOf<ValidationIssue>()
    val warnings = mutableListOf<ValidationIssue>()
    var sanitized: T? = null

    val isValid get() = fatal.isEmpty()

    val overCeiling: Pair<Double, Double>?
        get() {
            for (issue in warnings.asReversed()) when (issue) {
                is ValidationIssue.WeekOverBudget -> return issue.costEur to issue.ceilingEur
                is ValidationIssue.OverCostLimit -> return issue.costEur to issue.limitEur
                else -> Unit
            }
            return null
        }

    internal fun merge(other: ValidationResult<*>) {
        fatal += other.fatal; corrected += other.corrected; warnings += other.warnings
    }
}

/** Validation locale des réponses de l'IA (portage de `AIOutputValidator.swift`). */
object AIOutputValidator {
    private const val KCAL_TOLERANCE = 0.10
    private const val COST_EPSILON = 0.005
    private const val MAX_PIECES = 12.0
    private const val MAX_GRAMS = 2000.0
    private const val MAX_PRICE_PER_KG = 80.0
    private const val MAX_PRICE_PER_PIECE = 10.0
    private const val ABSURD_COST_FACTOR = 3.0
    private const val MAX_REPEATS = 2

    fun validate(week: WeekPlanDTO, constraints: GenerationConstraints): ValidationResult<WeekPlanDTO> {
        val result = ValidationResult<WeekPlanDTO>()
        val offsets = week.days.map { it.dayOffset }.sorted()
        if (offsets != (0 until maxOf(constraints.dayCount, 1)).toList()) result.fatal += ValidationIssue.WrongDays
        val sessionIndexes = week.prepSessions.map { it.index }.toSet()
        var sessions = week.prepSessions
        if (constraints.batchCooking) {
            if (sessions.size !in 1..2) result.fatal += ValidationIssue.PrepSessionCount(sessions.size)
        } else sessions = emptyList()

        val days = mutableListOf<DayPlanDTO>()
        for (day in week.days.sortedBy { it.dayOffset }) {
            val dayResult = validate(day, constraints, day.dayOffset, sessionIndexes)
            result.merge(dayResult)
            dayResult.sanitized?.let { days += it }
        }
        if (constraints.enforceVariety) {
            // Jamais un rejet de la semaine : le générateur remplace les repas en trop un par un (spec 027).
            mostRepeatedMeal(days)?.let { if (it.second > MAX_REPEATS) result.corrected += ValidationIssue.RepetitiveMeal(it.first, it.second) }
        }
        if (result.fatal.isEmpty()) {
            val cost = BudgetMath.cents(days.flatMap { it.meals }.fold(0.0) { acc, m -> acc + m.costEur })
            if (cost > constraints.budgetCeilingEur * ABSURD_COST_FACTOR) result.fatal += ValidationIssue.AbsurdCost(cost)
            else result.warnings += budgetWarnings(cost, constraints)
        }
        if (result.fatal.isNotEmpty()) return result
        val (repaired, corrections) = BatchPlan.repair(WeekPlanDTO(sessions, days))
        result.corrected += corrections
        if (constraints.batchCooking && repaired.prepSessions.isEmpty()) result.warnings += ValidationIssue.BatchCookingSkipped
        result.sanitized = repaired
        return result
    }

    /** `stockEur` : restes gardés pour la suite, compris dans `cost` ; dépassement qu'ils expliquent seuls : adouci (FR-2723). */
    fun budgetWarnings(cost: Double, constraints: GenerationConstraints, stockEur: Double = 0.0): List<ValidationIssue> {
        val c = BudgetMath.cents(cost)
        val ceiling = BudgetMath.cents(constraints.budgetCeilingEur)
        if (c > constraints.budgetCeilingEur + COST_EPSILON) {
            if (stockEur > 0 && c - stockEur <= constraints.budgetCeilingEur + COST_EPSILON) {
                return listOf(ValidationIssue.WeekStockOverCeiling(c, BudgetMath.cents(stockEur), ceiling))
            }
            return listOf(ValidationIssue.WeekOverBudget(c, ceiling))
        }
        if (c > constraints.weeklyBudgetEur + COST_EPSILON) return listOf(ValidationIssue.WeekOverBudgetWithinTolerance(c, constraints.weeklyBudgetEur))
        return emptyList()
    }

    fun offTargetWarnings(days: List<DayPlanDTO>, targets: MacroTotals): List<ValidationIssue> = days.mapNotNull { day ->
        val deviation = Totals.deviation(Totals.planned(day.meals), targets.kcal)
        if (Totals.isOffTarget(deviation)) ValidationIssue.DayOffTarget(day.dayOffset, deviation) else null
    }

    /** Plat principal le plus répété : déjeuners et dîners hors batch cooking. Égalité : premier nom alphabétique. */
    internal fun mostRepeatedMeal(days: List<DayPlanDTO>): Pair<String, Int>? {
        val names = days.flatMap { it.meals }
            .filter { (it.type == MealType.LUNCH || it.type == MealType.DINNER) && it.prepSessionRef == null }
            .map { TextNormalizer.singular(it.name) }
        val counts = LinkedHashMap<String, Int>().apply { for (n in names) merge(n, 1, Int::plus) }
        return counts.entries.maxWithOrNull(compareBy<Map.Entry<String, Int>> { it.value }.thenByDescending { it.key })?.let { it.key to it.value }
    }

    fun validate(
        day: DayPlanDTO, constraints: GenerationConstraints, expectedOffset: Int,
        prepSessionIndexes: Set<Int> = emptySet(), strictPrepRefs: Boolean = false,
    ): ValidationResult<DayPlanDTO> {
        val result = ValidationResult<DayPlanDTO>()
        if (day.meals.size != constraints.mealsPerDay) result.fatal += ValidationIssue.WrongMealCount(expectedOffset, day.meals.size)
        var meals = mutableListOf<MealDTO>()
        for (meal in day.meals) {
            val mealResult = validate(meal, constraints)
            var sanitized = mealResult.sanitized
            val ref = sanitized?.prepSessionRef
            if (sanitized != null && ref != null && (!constraints.batchCooking || ref !in prepSessionIndexes)) {
                if (constraints.batchCooking && strictPrepRefs) {
                    mealResult.fatal += ValidationIssue.OrphanPrepSessionRef(sanitized.name, ref)
                } else {
                    sanitized = sanitized.copy(prepSessionRef = null)
                    mealResult.corrected += ValidationIssue.PrepSessionRefCleared(sanitized.name)
                }
                mealResult.sanitized = sanitized
            }
            result.merge(mealResult)
            if (mealResult.fatal.isEmpty()) mealResult.sanitized?.let { meals += it }
        }
        val timed = timed(meals, constraints)
        if (timed != meals) result.corrected += ValidationIssue.MealTimesFitted(expectedOffset)
        meals = timed.toMutableList()
        val deviation = Totals.deviation(Totals.planned(meals), constraints.targets.kcal)
        if (result.fatal.isEmpty() && Totals.isOffTarget(deviation)) result.warnings += ValidationIssue.DayOffTarget(expectedOffset, deviation)
        val cost = BudgetMath.cents(meals.fold(0.0) { acc, m -> acc + m.costEur })
        val limit = constraints.costLimitEur
        if (result.fatal.isEmpty() && limit != null && cost > limit + COST_EPSILON) result.warnings += ValidationIssue.OverCostLimit(cost, BudgetMath.cents(limit))
        result.sanitized = if (result.fatal.isEmpty()) DayPlanDTO(expectedOffset, meals) else null
        return result
    }

    private fun timed(meals: List<MealDTO>, constraints: GenerationConstraints): List<MealDTO> {
        var result = meals
        constraints.eatingWindow?.let { result = it.fit(result) }
        constraints.dayStructure?.let { result = DayStructure.apply(it, result) }
        return result
    }

    fun validate(meal: MealDTO, constraints: GenerationConstraints, expectedType: MealType? = null): ValidationResult<MealDTO> {
        val result = ValidationResult<MealDTO>()
        var m = meal
        val name = meal.name.trim()
        if (name.isEmpty() || meal.ingredients.isEmpty()) result.fatal += ValidationIssue.IncompleteMeal(meal.name)
        if (expectedType != null && m.type != expectedType) {
            m = m.copy(type = expectedType)
            result.corrected += ValidationIssue.MealTypeCorrected(name)
        }
        if (listOf(m.kcal, m.proteinG, m.carbsG, m.fatG, m.costEur).any { it < 0 } || m.prepMinutes < 0) result.fatal += ValidationIssue.NegativeValue(name)
        if (m.prepMinutes > constraints.maxPrepMinutes) result.fatal += ValidationIssue.PrepTooLong(name, m.prepMinutes)

        m = m.copy(ingredients = m.ingredients.map { original ->
            val ingredient = normalizeUnit(original, result)
            ingredient.copy(aisle = AisleClassifier.corrected(ingredient.name, ingredient.aisle))
        })
        m = applyUnitPrices(m)

        AllergyGuard.conflict(m, constraints.allergies, constraints.labels)?.let { result.fatal += ValidationIssue.Allergen(name, it.food) }
        excludedFood(m, constraints.excludedFoods, constraints.labels)?.let { result.fatal += ValidationIssue.ExcludedFood(name, it) }
        Diets.violation(m, constraints.diets)?.let { result.fatal += ValidationIssue.DietViolation(name, it.food, it.diet.id) }
        m = clearSupplementCosts(m, constraints.ownedSupplements, name, result)
        val time = m.time
        if (time != null && !isValidTime(time)) {
            m = m.copy(time = null)
            result.corrected += ValidationIssue.InvalidTimeCleared(name)
        }
        if (expectedType != null) constraints.eatingWindow?.let { m = m.copy(time = it.fit(m.time)) }
        val computed = m.macros.kcalFromMacros
        if (computed > 0 && abs(m.kcal - computed) / computed > KCAL_TOLERANCE) {
            m = m.copy(kcal = computed)
            result.corrected += ValidationIssue.KcalRecomputed(name)
        }
        m = m.copy(name = name)
        result.sanitized = if (result.fatal.isEmpty()) m else null
        return result
    }

    /** Coût déterministe (spec 005) : quantité × prix unitaire, coût du repas = somme. */
    fun applyUnitPrices(meal: MealDTO): MealDTO {
        if (meal.ingredients.isEmpty()) return meal
        val ingredients = meal.ingredients.map(Pricing::withUnitPrice)
        val cost = if (ingredients.any { it.unitPriceEur != null }) BudgetMath.cents(ingredients.fold(0.0) { acc, i -> acc + i.costEur }) else meal.costEur
        return meal.copy(ingredients = ingredients, costEur = cost)
    }

    private fun clearSupplementCosts(meal: MealDTO, owned: List<String>, name: String, result: ValidationResult<*>): MealDTO {
        var removed = 0.0
        val ingredients = meal.ingredients.map { ingredient ->
            if (ingredient.costEur <= 0 || !isOwnedSupplement(ingredient.name, owned)) return@map ingredient
            removed += ingredient.costEur
            ingredient.copy(costEur = 0.0)
        }
        if (removed <= 0) return meal.copy(ingredients = ingredients)
        result.corrected += ValidationIssue.SupplementCostCleared(name)
        return meal.copy(ingredients = ingredients, costEur = maxOf(0.0, meal.costEur - removed))
    }

    fun isOwnedSupplement(ingredient: String, owned: List<String>): Boolean = owned.any { isSupplement(ingredient, it) }

    /**
     * Mots avant le complément qui font de l'ingrédient un aliment ordinaire : « lait enrichi en vitamine D », « cola sans
     * caféine », « jus multivitaminé ».
     */
    private val foodMarkers = setOf(
        "sans", "enrichi", "enrichie", "source", "riche", "jus", "nectar", "lait", "cola", "soda", "yaourt", "cereale", "margarine",
    )

    /** L'ingrédient est le complément `supplement` (« Whey vanille » pour « Whey »), pas un aliment qui le mentionne. */
    fun isSupplement(ingredient: String, supplement: String): Boolean {
        val haystack = TextNormalizer.singular(ingredient)
        val needle = TextNormalizer.singular(supplement)
        val start = if (needle.isEmpty()) -1 else haystack.indexOf(needle)
        if (start < 0) return false
        // « Protéines végétales texturées » : aliment, pas la poudre « Protéine végétale ».
        val after = TextNormalizer.words(haystack.substring(start + needle.length)).firstOrNull()
        return TextNormalizer.words(haystack.substring(0, start)).none { it in foodMarkers } && after != "texturee"
    }

    /** « HH:mm » 00:00 à 23:59 (« 7:30 » accepté). */
    fun isValidTime(text: String): Boolean {
        val parts = text.split(":")
        if (parts.size != 2 || parts[1].length != 2 || parts[0].length !in 1..2) return false
        val hours = parts[0].toIntOrNull() ?: return false
        val minutes = parts[1].toIntOrNull() ?: return false
        return hours in 0..23 && minutes in 0..59
    }

    private fun normalizeUnit(original: IngredientDTO, result: ValidationResult<*>): IngredientDTO {
        var ingredient = original
        if (ingredient.quantity <= 0 || ingredient.costEur < 0) {
            result.fatal += ValidationIssue.InvalidQuantity(ingredient.name)
            return ingredient
        }
        val raw = TextNormalizer.basic(ingredient.unit).replace(".", "")
        val conversion: Pair<MeasureUnit, Double>? = when (raw) {
            "g", "gr", "gramme", "grammes" -> MeasureUnit.G to 1.0
            "kg", "kilo", "kilos", "kilogramme", "kilogrammes" -> MeasureUnit.G to 1000.0
            "ml", "millilitre", "millilitres" -> MeasureUnit.ML to 1.0
            "cl", "centilitre", "centilitres" -> MeasureUnit.ML to 10.0
            "l", "litre", "litres" -> MeasureUnit.ML to 1000.0
            "piece", "pieces", "pc", "pcs", "unite", "unites" -> MeasureUnit.PIECE to 1.0
            else -> null
        }
        if (conversion == null) {
            result.fatal += ValidationIssue.InvalidUnit(ingredient.name, ingredient.unit)
            return ingredient
        }
        val (unit, factor) = conversion
        if (factor != 1.0 || ingredient.unit != unit.raw) {
            if (factor != 1.0) result.corrected += ValidationIssue.UnitConverted(ingredient.name)
            ingredient = ingredient.copy(quantity = ingredient.quantity * factor, unit = unit.raw)
        }
        val maxQuantity = if (unit == MeasureUnit.PIECE) MAX_PIECES else MAX_GRAMS
        if (ingredient.quantity > maxQuantity) result.fatal += ValidationIssue.ImplausibleQuantity(ingredient.name)
        val price = ingredient.unitPriceEur
        if (price != null && price > (if (unit == MeasureUnit.PIECE) MAX_PRICE_PER_PIECE else MAX_PRICE_PER_KG)) {
            result.fatal += ValidationIssue.ImplausiblePrice(ingredient.name)
        }
        val piece = ingredient.pieceG
        if (piece != null && (piece <= 0 || piece > 1500)) ingredient = ingredient.copy(pieceG = null)
        return ingredient
    }

    /** Premier aliment exclu présent dans le nom du repas, d'un ingrédient ou de son produit acheté (mots entiers). */
    fun excludedFood(meal: MealDTO, excluded: List<String>, labels: PurchaseLabels = PurchaseLabels.CATALOG): String? {
        val haystacks = listOf(meal.name) + meal.ingredients.map { it.name } + meal.ingredients.mapNotNull(labels::label)
        return excluded.firstOrNull { food -> haystacks.any { TextNormalizer.containsWords(it, food) } }
    }
}
