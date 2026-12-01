package app.shreddish.core

import java.math.BigDecimal
import java.math.MathContext
import java.math.RoundingMode
import kotlin.math.abs

/**
 * Variété jugée sur la composition, pas sur le nom (portage de `VarietyCheck`, spec 010) : l'IA renomme volontiers
 * le même plat (« Pâtes au thon et tomate », « Thon à la tomate avec pâtes »).
 */
object VarietyCheck {
    const val MAX_REPEATS = 2

    /** Premier mot des aliments énergétiques d'au moins 30 g ; légumes et matières grasses ignorés. */
    fun signature(meal: MealDTO, catalog: FoodCatalog = FoodCatalog.shared): List<String> {
        val words = meal.ingredients.mapNotNull { ingredient ->
            if ((ingredient.grams ?: 0.0) < 30) return@mapNotNull null
            val code = ingredient.foodCode
            val food = code?.let { catalog.food(it) }
            val name = if (food != null) {
                if (food.per100g.kcal < 60 || food.per100g.fatG >= 50) return@mapNotNull null
                food.name
            } else ingredient.name
            FoodMatcher.tokens(name).firstOrNull()
        }
        return words.toSet().sorted()
    }

    /**
     * Jours dont un déjeuner ou un dîner reprend une composition déjà présente `MAX_REPEATS` fois (dans l'ordre des
     * jours ; batch cooking exclu), avec les compositions en cause.
     */
    fun repeatedDays(days: List<DayPlanDTO>, catalog: FoodCatalog = FoodCatalog.shared): Map<Int, List<List<String>>> {
        val seen = HashMap<List<String>, Int>()
        val repeated = LinkedHashMap<Int, MutableList<List<String>>>()
        for (day in days.sortedBy { it.dayOffset }) {
            for (meal in day.meals) {
                if ((meal.type != MealType.LUNCH && meal.type != MealType.DINNER) || meal.prepSessionRef != null) continue
                val signature = signature(meal, catalog)
                if (signature.isEmpty()) continue
                val count = (seen[signature] ?: 0) + 1
                seen[signature] = count
                if (count > MAX_REPEATS) repeated.getOrPut(day.dayOffset) { mutableListOf() } += signature
            }
        }
        return repeated
    }

    /** Repas répété : jour, rang dans le jour, composition. */
    data class Repeat(val dayOffset: Int, val index: Int, val signature: List<String>)

    /** Déjeuners et dîners qui reprennent une composition déjà présente `MAX_REPEATS` fois : ceux à remplacer. */
    fun repeatedMeals(days: List<DayPlanDTO>, catalog: FoodCatalog = FoodCatalog.shared): List<Repeat> {
        val seen = HashMap<List<String>, Int>()
        val repeats = mutableListOf<Repeat>()
        for (day in days.sortedBy { it.dayOffset }) {
            day.meals.forEachIndexed { index, meal ->
                if ((meal.type != MealType.LUNCH && meal.type != MealType.DINNER) || meal.prepSessionRef != null) return@forEachIndexed
                val signature = signature(meal, catalog)
                if (signature.isEmpty()) return@forEachIndexed
                val count = (seen[signature] ?: 0) + 1
                seen[signature] = count
                if (count > MAX_REPEATS) repeats += Repeat(day.dayOffset, index, signature)
            }
        }
        return repeats
    }
}

/** Étapes rédigées pour d'autres quantités que celles du repas (portage de `RecipeConsistency`) : à réécrire. */
object RecipeConsistency {
    /** Chaque ingrédient en g ou ml (5 g et plus) cité avec sa quantité exacte ; fruits et légumes par moitié non vérifiés. */
    fun stepsMatch(meal: MealDTO): Boolean {
        if (meal.steps.isEmpty()) return true
        val text = meal.steps.joinToString(" ").replace(' ', ' ').replace(' ', ' ')
        return meal.ingredients.all { ingredient ->
            val unit = ingredient.measureUnit
            if (unit == null || unit == MeasureUnit.PIECE || ingredient.quantity < 5 || WholeProduce.isWhole(ingredient)) return@all true
            val symbol = if (unit == MeasureUnit.ML) "ml" else "g"
            spellings(ingredient.quantity).any { text.contains("$it $symbol") || text.contains("$it$symbol") }
        }
    }

    /** « 52,5 » et « 52.5 », ou « 70 ». */
    fun spellings(quantity: Double): List<String> {
        if (quantity == Math.rint(quantity) && abs(quantity) < 1e18) return listOf(quantity.toLong().toString())
        val dotted = formatG(quantity)
        return listOf(dotted, dotted.replace('.', ','))
    }

    /** `String(format: "%g")` de C : 6 chiffres significatifs, zéros finaux retirés, exposant hors de [-4, 6[. */
    fun formatG(value: Double): String {
        if (value == 0.0) return "0"
        val rounded = BigDecimal(value).round(MathContext(6, RoundingMode.HALF_EVEN))
        val exponent = rounded.precision() - rounded.scale() - 1
        if (exponent in -4..5) return rounded.setScale(maxOf(5 - exponent, 0), RoundingMode.HALF_EVEN).stripTrailingZeros().toPlainString()
        val mantissa = rounded.movePointLeft(exponent).stripTrailingZeros().toPlainString()
        val sign = if (exponent < 0) "-" else "+"
        return "${mantissa}e$sign${abs(exponent).toString().padStart(2, '0')}"
    }
}

/** Recettes sauvegardées replacées par l'IA (portage de `SavedRecipeMatcher`, spec 014). */
object SavedRecipeMatcher {
    /** Étapes d'une recette sauvegardée reprises quand l'IA l'a replacée telle quelle (mêmes ingrédients, ±10 %). */
    fun restoreSteps(days: List<DayPlanDTO>, recipes: List<MealDTO>): List<DayPlanDTO> {
        if (recipes.isEmpty()) return days
        val byKey = LinkedHashMap<String, MealDTO>()
        for (recipe in recipes) byKey.putIfAbsent(TextNormalizer.singular(recipe.name), recipe)
        return days.map { day ->
            day.copy(meals = day.meals.map { meal ->
                val recipe = byKey[TextNormalizer.singular(meal.name)]
                if (meal.steps.isEmpty() && recipe != null && recipe.steps.isNotEmpty() && sameIngredients(meal.ingredients, recipe.ingredients)) {
                    meal.copy(steps = recipe.steps)
                } else meal
            })
        }
    }

    fun sameIngredients(lhs: List<IngredientDTO>, rhs: List<IngredientDTO>): Boolean {
        fun quantities(items: List<IngredientDTO>) = items.groupBy { "${TextNormalizer.singular(it.name)}|${it.unit}" }
            .mapValues { (_, list) -> list.sumOf { it.quantity } }
        val left = quantities(lhs)
        val right = quantities(rhs)
        if (left.keys != right.keys) return false
        return left.all { (key, value) ->
            val other = right[key]
            if (other == null || other <= 0) value == 0.0 else abs(value / other - 1) <= 0.1
        }
    }

    /** Recettes d'un jour quand la période est demandée jour par jour : la n-ième recette au jour n mod `dayCount`. */
    fun recipes(recipes: List<MealDTO>, forDay: Int, dayCount: Int = 7) =
        recipes.filterIndexed { index, _ -> index % maxOf(dayCount, 1) == forDay }
}
