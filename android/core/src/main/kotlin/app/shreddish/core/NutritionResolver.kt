package app.shreddish.core

import java.util.concurrent.ConcurrentHashMap

/** Correspondances nom → code Ciqual mémorisées sur l'appareil (spec 010). `Result` : code, ou absent connu. */
interface FoodMatchCache {
    /** null : inconnu ; `Known(null)` : connu comme absent de Ciqual. */
    fun code(key: String): Known?
    fun store(code: Int?, key: String)

    data class Known(val code: Int?)
}

class InMemoryFoodMatchCache(entries: Map<String, Int?> = emptyMap()) : FoodMatchCache {
    private val map = ConcurrentHashMap<String, FoodMatchCache.Known>().apply { entries.forEach { (k, v) -> put(k, FoodMatchCache.Known(v)) } }
    override fun code(key: String) = map[key]
    override fun store(code: Int?, key: String) { map[key] = FoodMatchCache.Known(code) }
}

/** Ingrédient ambigu soumis à l'IA avec ses candidats Ciqual. */
@kotlinx.serialization.Serializable
data class FoodQuestion(val index: Int, val name: String, val candidates: List<Candidate>) {
    @kotlinx.serialization.Serializable
    data class Candidate(val code: Int, val name: String)
}

/** Choix de l'IA pour une question (position, code ou aucun). */
@kotlinx.serialization.Serializable
data class FoodChoice(val index: Int, val code: Int? = null)

/** Macros des repas depuis Ciqual (spec 010), prix depuis la table (spec 011). Portage de `NutritionResolver`. */
class NutritionResolver(
    val catalog: FoodCatalog = FoodCatalog.shared,
    val prices: PriceCatalog = PriceCatalog.shared,
    val cache: FoodMatchCache,
    val supplements: List<OwnedSupplement> = emptyList(),
) {
    fun questions(meals: List<MealDTO>): List<FoodQuestion> {
        val asked = HashSet<String>()
        val questions = mutableListOf<FoodQuestion>()
        for (ingredient in meals.flatMap { it.ingredients }) {
            if (supplement(ingredient.name) != null) continue
            val key = key(ingredient.name)
            if (cache.code(key) != null || key in asked) continue
            asked += key
            when (val outcome = FoodMatcher.match(ingredient.name, catalog)) {
                is FoodMatcher.Outcome.Confident -> cache.store(outcome.food.code, key)
                FoodMatcher.Outcome.NotFound -> cache.store(null, key)
                is FoodMatcher.Outcome.Ambiguous -> questions += FoodQuestion(
                    questions.size, ingredient.name, outcome.foods.map { FoodQuestion.Candidate(it.code, it.name) },
                )
            }
        }
        return questions
    }

    fun record(choices: List<FoodChoice>, questions: List<FoodQuestion>) {
        val answers = LinkedHashMap<Int, Int?>().apply { for (c in choices) if (!containsKey(c.index)) put(c.index, c.code) }
        for (question in questions) {
            if (!answers.containsKey(question.index)) continue
            val answer = answers[question.index]
            val allowed = question.candidates.map { it.code }.toSet()
            cache.store(answer?.takeIf { it in allowed }, key(question.name))
        }
    }

    /** Repas avec codes, macros et prix recalculés ; incomplet : macros de l'IA conservées, `verified` faux. */
    fun resolve(meal: MealDTO, keepCodes: Boolean = false): Pair<MealDTO, Boolean> {
        var total = MacroTotals.ZERO
        var verified = true
        val ingredients = meal.ingredients.map { original ->
            supplement(original.name)?.let { supplement ->
                // Doses écrites en g ou en pièces (« Whey | 1 g ») : ramenées en g (spec 007, FR-605).
                val normalized = supplement.normalized(original)
                val macros = supplement.macros(normalized.grams)
                if (macros != null) total += macros else verified = false
                return@map normalized
            }
            val key = key(original.name)
            val chosen = if (keepCodes) original.foodCode else null
            // Hors cache : rapprochement sûr, ou meilleur candidat si l'IA n'a pas tranché ; absent connu : aucun.
            val known = cache.code(key)
            val code = chosen ?: if (known != null) known.code else when (val outcome = FoodMatcher.match(original.name, catalog)) {
                is FoodMatcher.Outcome.Confident -> outcome.food.code
                is FoodMatcher.Outcome.Ambiguous -> outcome.foods.firstOrNull()?.code
                FoodMatcher.Outcome.NotFound -> null
            }
            val ingredient = priced(original.copy(foodCode = code))
            val food = code?.let(catalog::food)
            val grams = ingredient.grams
            if (food == null || grams == null) {
                verified = false
                return@map ingredient
            }
            total += food.macros(grams)
            ingredient
        }
        var result = meal.copy(ingredients = ingredients)
        if (verified) result = result.withMacros(total.rounded)
        result = result.copy(costEur = BudgetMath.cents(ingredients.fold(0.0) { acc, i -> acc + i.costEur }))
        return result to verified
    }

    /** Ingrédient au prix de la table, coût recalculé ; complément possédé inchangé. */
    fun priced(ingredient: IngredientDTO): IngredientDTO {
        if (supplement(ingredient.name) != null) return ingredient
        val group = ingredient.foodCode?.let { catalog.food(it)?.group }
        val price = prices.unitPrice(ingredient, group) ?: return ingredient
        return Pricing.withUnitPrice(ingredient.copy(unitPriceEur = price))
    }

    fun supplement(name: String): OwnedSupplement? {
        val haystack = key(name)
        return supplements.firstOrNull { val needle = key(it.name); needle.isNotEmpty() && haystack.contains(needle) }
    }

    /** Macros par g d'un ingrédient rapproché (complément compris) ; null si inconnu. */
    fun macrosPerGram(ingredient: IngredientDTO): MacroTotals? {
        supplement(ingredient.name)?.let { return it.macros(1.0) }
        val food = ingredient.foodCode?.let(catalog::food) ?: return null
        return food.macros(1.0)
    }

    companion object {
        fun key(name: String) = TextNormalizer.singular(name)
    }
}

/** Coût déterministe (spec 005) : quantité × prix unitaire. Portage de `AIOutputValidator.applyUnitPrice`. */
object Pricing {
    fun withUnitPrice(ingredient: IngredientDTO): IngredientDTO {
        val price = ingredient.unitPriceEur ?: return ingredient
        if (price < 0) return ingredient
        val unit = ingredient.measureUnit ?: return ingredient
        val divisor = if (unit == MeasureUnit.PIECE) 1.0 else 1000.0
        return ingredient.copy(costEur = BudgetMath.cents(ingredient.quantity * price / divisor))
    }
}
