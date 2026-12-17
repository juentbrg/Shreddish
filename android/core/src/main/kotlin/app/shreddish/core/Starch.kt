package app.shreddish.core

/**
 * Féculents rigides (spec 033, portage de `RigidStarch.swift`) : riz (au moins 40 g cru, par pas de 10 g) et pain
 * (tranches ou morceaux entiers). Quantités pratiques posées avant l'ajustement des portions, puis fixes.
 */
object RigidStarch {
    sealed interface Kind {
        data object Rice : Kind
        /** Pain : poids d'une tranche ou d'un morceau en g. */
        data class Bread(val unitG: Double) : Kind
    }

    const val RICE_MINIMUM_G = 40.0
    const val RICE_STEP_G = 10.0
    private const val COOKED_RICE_YIELD = 2.5
    const val SLICE_BREAD_G = 25.0
    const val BAGUETTE_PIECE_G = 50.0
    const val OTHER_BREAD_SLICE_G = 40.0
    const val LEFTOVER_WINDOW_MINUTES = 24 * 60

    private val RICE_PRODUCTS = setOf("riz blanc", "riz complet")
    private val BREAD_PRODUCTS = setOf("pain de mie", "pain complet", "baguette")
    private val RICE_EXCLUDED = listOf("souffle", "lait", "cantonais", "galette", "farine", "nouille", "vermicelle", "vinaigre", "creme", "boisson")
    private val BREAD_EXCLUDED = listOf(
        "epice", "grille", "azyme", "lait", "chocolat", "raisin", "perdu", "brioche", "bagel", "pita", "panini", "burger", "hot dog", "bun",
        "sandwich", "croque",
    )

    private fun name(ingredient: IngredientDTO) = ingredient.foodCode?.let { FoodCatalog.shared.food(it)?.name } ?: ingredient.name

    private fun excluded(name: String, words: List<String>) = words.any { TextNormalizer.containsWords(name, it) }

    /** Produit acheté rattaché au code Ciqual, sans repli par nom. */
    private fun link(ingredient: IngredientDTO, catalog: PriceCatalog) = ingredient.foodCode?.let { catalog.link(it) }

    fun kind(ingredient: IngredientDTO, catalog: PriceCatalog = PriceCatalog.shared): Kind? {
        val name = name(ingredient)
        val first = TextNormalizer.words(name).firstOrNull()
        val product = link(ingredient, catalog)?.product?.id
        if (product in RICE_PRODUCTS || (first == "riz" && !excluded(name, RICE_EXCLUDED))) return Kind.Rice
        val breadName = (first == "pain" || first == "baguette" || TextNormalizer.containsWords(name, "pain de mie")) && !excluded(name, BREAD_EXCLUDED)
        if (product !in BREAD_PRODUCTS && !breadName) return null
        if (TextNormalizer.containsWords(name, "mie")) return Kind.Bread(SLICE_BREAD_G)
        val baguette = product == "baguette" || listOf("baguette", "pain blanc", "tradition").any { TextNormalizer.containsWords(name, it) }
        return Kind.Bread(if (baguette) BAGUETTE_PIECE_G else OTHER_BREAD_SLICE_G)
    }

    fun isRigid(ingredient: IngredientDTO) = kind(ingredient) != null

    private fun riceYield(ingredient: IngredientDTO, catalog: PriceCatalog = PriceCatalog.shared): Double {
        val link = link(ingredient, catalog)
        if (link != null && link.product.id in RICE_PRODUCTS && link.edibleYield > 0) return link.edibleYield
        return if (TextNormalizer.containsWords(name(ingredient), "cuit")) COOKED_RICE_YIELD else 1.0
    }

    fun rawRiceG(ingredient: IngredientDTO): Double? {
        if (kind(ingredient) != Kind.Rice) return null
        val grams = ingredient.grams ?: return null
        return grams / riceYield(ingredient)
    }

    fun breadUnits(ingredient: IngredientDTO): Double? {
        val kind = kind(ingredient) as? Kind.Bread ?: return null
        return when (ingredient.measureUnit) {
            MeasureUnit.PIECE -> maxOf(1.0, ((ingredient.grams ?: (ingredient.quantity * kind.unitG)) / kind.unitG).roundedSwift())
            MeasureUnit.G, MeasureUnit.ML -> maxOf(1.0, (ingredient.quantity / kind.unitG).roundedSwift())
            null -> null
        }
    }

    /** Quantité pratique (FR-3302) ; prix recalculé. */
    fun practical(ingredient: IngredientDTO): IngredientDTO {
        val kind = kind(ingredient) ?: return ingredient
        val unit = ingredient.measureUnit ?: return ingredient
        val result = when (kind) {
            Kind.Rice -> {
                if (unit == MeasureUnit.PIECE) return ingredient
                val yield = riceYield(ingredient)
                val raw = maxOf(RICE_MINIMUM_G, (ingredient.quantity / yield / RICE_STEP_G).roundedSwift() * RICE_STEP_G)
                ingredient.copy(quantity = (raw * yield).roundedSwift())
            }
            is Kind.Bread -> if (unit == MeasureUnit.PIECE) {
                // Pièce de poids libre : ramenée en g, tranches du poids repère ; sans poids, une pièce = une tranche.
                val grams = ingredient.pieceG?.let { ingredient.quantity * it } ?: (ingredient.quantity.roundedSwift() * kind.unitG)
                ingredient.copy(quantity = maxOf(1.0, (grams / kind.unitG).roundedSwift()) * kind.unitG, unit = MeasureUnit.G.raw, pieceG = null)
            } else {
                ingredient.copy(quantity = maxOf(1.0, (ingredient.quantity / kind.unitG).roundedSwift()) * kind.unitG)
            }
        }
        if (result == ingredient) return ingredient
        return Pricing.withUnitPrice(result)
    }

    /** Repas aux féculents rigides posés à leur quantité pratique (macros comme `RigidStarch.snap`). */
    fun snap(meal: MealDTO, resolver: NutritionResolver): MealDTO {
        var delta = MacroTotals.ZERO
        var changed = false
        val ingredients = meal.ingredients.map { ingredient ->
            val snapped = practical(ingredient)
            if (snapped == ingredient) return@map ingredient
            changed = true
            val perGram = resolver.macrosPerGram(ingredient)
            val before = ingredient.grams
            if (perGram != null && before != null) delta += perGram * ((snapped.grams ?: 0.0) - before)
            snapped
        }
        if (!changed) return meal
        var total = MacroTotals.ZERO
        var complete = true
        for (ingredient in ingredients) {
            val perGram = resolver.macrosPerGram(ingredient)
            val grams = ingredient.grams
            if (perGram == null || grams == null) { complete = false; break }
            total += perGram * grams
        }
        return meal.copy(ingredients = ingredients).withMacros((if (complete) total else meal.macros + delta).rounded)
            .copy(costEur = BudgetMath.cents(ingredients.fold(0.0) { acc, i -> acc + i.costEur }))
    }

    // Pain à la semaine (FR-3308)

    enum class BreadTip(val raw: String) { SLICES("slices"), BAGUETTE("baguette") }

    fun isBreadLine(key: String): Boolean {
        val head = key.substringBefore('|')
        if (head in BREAD_PRODUCTS) return true
        return kind(IngredientDTO(head, 0.0, "g", Aisle.AUTRE)) is Kind.Bread
    }

    fun freezeTip(lineKey: String, leftover: Double, keepsDays: Int, days: List<DayPlanDTO>, accepted: Set<String> = emptySet()): BreadTip? {
        if (!isBreadLine(lineKey)) return null
        var unitG: Double? = null
        val uses = mutableListOf<Int>()
        for (day in days) for (ingredient in day.meals.flatMap { it.ingredients }) {
            if (ShoppingListBuilder.lineKey(ingredient, accepted = accepted) != lineKey) continue
            val kind = kind(ingredient) as? Kind.Bread ?: continue
            unitG = kind.unitG
            uses += day.dayOffset
        }
        val unit = unitG ?: return null
        val first = uses.minOrNull() ?: return null
        val last = uses.max()
        if (leftover < unit && last - first <= keepsDays) return null
        return if (unit == BAGUETTE_PIECE_G) BreadTip.BAGUETTE else BreadTip.SLICES
    }

    // Restes prévus (FR-3307)

    data class RiceLeftover(val cookDay: Int, val cookIndex: Int, val reuseDay: Int, val reuseIndex: Int, val cookRawG: Double, val reuseRawG: Double)

    fun leftovers(days: List<DayPlanDTO>): List<RiceLeftover> {
        data class Slot(val day: Int, val index: Int, val minute: Int, val rawG: Double)
        val slots = days.flatMap { day ->
            day.meals.mapIndexedNotNull { index, meal ->
                if (meal.prepSessionRef != null) return@mapIndexedNotNull null
                val raw = meal.ingredients.mapNotNull(::rawRiceG).fold(0.0, Double::plus)
                if (raw <= 0) null else Slot(day.dayOffset, index, day.dayOffset * 24 * 60 + MealOrder.minutes(meal.time, meal.type), raw)
            }
        }.sortedWith(compareBy({ it.minute }, { it.day }, { it.index }))
        val result = mutableListOf<RiceLeftover>()
        var position = 0
        while (position + 1 < slots.size) {
            val cook = slots[position]
            val reuse = slots[position + 1]
            val gap = reuse.minute - cook.minute
            if (gap in 1..LEFTOVER_WINDOW_MINUTES) {
                result += RiceLeftover(cook.day, cook.index, reuse.day, reuse.index, cook.rawG, reuse.rawG)
                position += 2
            } else {
                position += 1
            }
        }
        return result
    }
}
