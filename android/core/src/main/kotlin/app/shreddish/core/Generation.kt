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

    /** Source maigre : au moins 45 % des kcal en protéines (comme `BudgetGuide`), au moins 10 g pour 100 g. */
    private const val LEAN_SHARE = 0.45
    const val MIN_PROTEIN_G = 10.0
    /** Thon et poissons en conserve : au plus 2 repas sur 7 jours (consigne du prompt). */
    private val CANNED_FISH = setOf("thon", "sardine", "maquereau")

    /** Maximum de repas pour une protéine : `cap`, 2 pour le poisson en conserve. */
    fun cap(protein: String, cap: Int) = if (protein in CANNED_FISH) minOf(cap, 2) else cap

    /** Repas à remplacer pour la santé (poisson en conserve au-delà de 2 repas) : passent avant le prix (FR-2720). */
    fun healthRepeats(days: List<DayPlanDTO>, variety: Variety = Variety.BALANCED, catalog: FoodCatalog = FoodCatalog.shared) =
        repeatedMeals(days, variety, catalog).count { it.protein in CANNED_FISH }

    /** Déjeuners et dîners de la période. */
    fun mainMeals(days: List<DayPlanDTO>) = days.flatMap { it.meals }.count { it.type == MealType.LUNCH || it.type == MealType.DINNER }

    /** Déjeuners et dîners par protéine principale (batch cooking compris). */
    fun proteinCounts(days: List<DayPlanDTO>, catalog: FoodCatalog = FoodCatalog.shared): Map<String, Int> {
        val counts = LinkedHashMap<String, Int>()
        for (meal in days.flatMap { it.meals }) {
            if (meal.type != MealType.LUNCH && meal.type != MealType.DINNER) continue
            mainProtein(meal, catalog)?.let { counts[it] = (counts[it] ?: 0) + 1 }
        }
        return counts
    }

    /**
     * Protéine principale d'un déjeuner ou dîner : premier mot de la source maigre qui apporte le plus de protéines ;
     * null sans source maigre rapprochée (FR-2719).
     */
    fun mainProtein(meal: MealDTO, catalog: FoodCatalog = FoodCatalog.shared): String? {
        val sources = meal.ingredients.mapNotNull { ingredient ->
            val grams = ingredient.grams ?: return@mapNotNull null
            if (grams < 30) return@mapNotNull null
            val food = ingredient.foodCode?.let { catalog.food(it) } ?: return@mapNotNull null
            val per100g = food.per100g
            if (per100g.kcal <= 0 || per100g.proteinG < MIN_PROTEIN_G || per100g.proteinG * 4 / per100g.kcal < LEAN_SHARE) return@mapNotNull null
            val word = FoodMatcher.tokens(food.name).firstOrNull() ?: return@mapNotNull null
            word to per100g.proteinG * grams / 100
        }
        return sources.maxWithOrNull(compareBy<Pair<String, Double>> { it.second }.thenByDescending { it.first })?.first
    }

    /** Repas à remplacer : jour, rang, composition ; `protein` : protéine principale trop présente. */
    data class Repeat(val dayOffset: Int, val index: Int, val signature: List<String>, val protein: String? = null)

    /**
     * Déjeuners et dîners à remplacer pour la variété (ordre des jours puis des repas ; batch cooking exclu) :
     * composition déjà présente `variety.maxRepeats` fois, ou protéine principale déjà dans `variety.proteinCap`
     * déjeuners et dîners. Un repas compte une fois.
     */
    fun repeatedMeals(days: List<DayPlanDTO>, variety: Variety = Variety.BALANCED, catalog: FoodCatalog = FoodCatalog.shared): List<Repeat> {
        val mains = days.sortedBy { it.dayOffset }.flatMap { day ->
            day.meals.withIndex().filter { it.value.type == MealType.LUNCH || it.value.type == MealType.DINNER }
                .map { Triple(day.dayOffset, it.index, it.value) }
        }
        val cap = variety.proteinCap(mains.size)
        val seen = HashMap<List<String>, Int>()
        val proteins = HashMap<String, Int>()
        val repeats = mutableListOf<Repeat>()
        for ((offset, index, meal) in mains) {
            if (meal.prepSessionRef != null) continue
            val signature = signature(meal, catalog)
            if (signature.isNotEmpty()) {
                val count = (seen[signature] ?: 0) + 1
                seen[signature] = count
                if (count > variety.maxRepeats) {
                    repeats += Repeat(offset, index, signature)
                    continue
                }
            }
            val protein = mainProtein(meal, catalog) ?: continue
            val count = (proteins[protein] ?: 0) + 1
            proteins[protein] = count
            if (count > cap(protein, cap)) repeats += Repeat(offset, index, signature, protein)
        }
        return repeats
    }

    /** Jours avec un repas à remplacer pour la variété, compositions en cause (protéine : `[protéine]`). */
    fun repeatedDays(days: List<DayPlanDTO>, variety: Variety = Variety.BALANCED, catalog: FoodCatalog = FoodCatalog.shared): Map<Int, List<List<String>>> {
        val repeated = LinkedHashMap<Int, MutableList<List<String>>>()
        for (item in repeatedMeals(days, variety, catalog)) {
            repeated.getOrPut(item.dayOffset) { mutableListOf() } += item.protein?.let { listOf(it) } ?: item.signature
        }
        return repeated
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
