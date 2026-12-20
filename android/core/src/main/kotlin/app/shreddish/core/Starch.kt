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

    internal fun name(ingredient: IngredientDTO) = ingredient.foodCode?.let { FoodCatalog.shared.food(it)?.name } ?: ingredient.name

    internal fun excluded(name: String, words: List<String>) = words.any { TextNormalizer.containsWords(name, it) }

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

    // Restes prévus dans la liste de courses et la session de batch cooking (FR-3312, FR-3313)

    /** Repas d'un planning : jour et position dans `meals`. */
    data class MealSlot(val day: Int, val index: Int)

    /**
     * Riz des repas liés à une session de batch cooking : cuit pendant la session pour les repas mangés au plus 24 h
     * après (`cooked`, `rawG` : une portion), le jour même pour les autres (`sameDay`).
     */
    data class SessionRice(val cooked: List<MealSlot>, val rawG: Double, val sameDay: List<MealSlot>)

    /** Ligne de courses d'un riz rigide : produit du catalogue, sinon nom de la ligne. */
    fun isRiceLine(key: String): Boolean {
        val head = key.substringBefore('|')
        return head in RICE_PRODUCTS || kind(IngredientDTO(head, 0.0, "g", Aisle.AUTRE)) == Kind.Rice
    }

    /** Paires de restes prévus (FR-3307) dont un repas contient du riz de cette ligne de courses (FR-3312). */
    fun leftovers(lineKey: String, days: List<DayPlanDTO>, accepted: Set<String> = emptySet()): List<RiceLeftover> {
        fun uses(day: Int, index: Int): Boolean {
            val meal = days.firstOrNull { it.dayOffset == day }?.meals?.getOrNull(index) ?: return false
            return meal.ingredients.any { kind(it) == Kind.Rice && ShoppingListBuilder.lineKey(it, accepted = accepted) == lineKey }
        }
        return leftovers(days).filter { uses(it.cookDay, it.cookIndex) || uses(it.reuseDay, it.reuseIndex) }
    }

    /**
     * Riz des repas liés à la session (FR-3313) ; null sans riz. La session est comptée à l'heure du premier repas lié du
     * jour de la session, sinon à l'heure habituelle du dîner ce jour-là.
     */
    fun sessionRice(days: List<DayPlanDTO>, session: PrepSessionDTO): SessionRice? {
        data class Linked(val slot: MealSlot, val minute: Int, val rawG: Double)
        val linked = days.flatMap { day ->
            day.meals.mapIndexedNotNull { index, meal ->
                if (meal.prepSessionRef != session.index) return@mapIndexedNotNull null
                Linked(
                    MealSlot(day.dayOffset, index), day.dayOffset * 24 * 60 + MealOrder.minutes(meal.time, meal.type),
                    meal.ingredients.mapNotNull(::rawRiceG).fold(0.0, Double::plus),
                )
            }
        }
        val start = linked.map { it.minute }.filter { it / (24 * 60) == session.dayOffset }.minOrNull()
            ?: (session.dayOffset * 24 * 60 + MealType.DINNER.typicalMinutes)
        val rice = linked.filter { it.rawG > 0 }.sortedWith(compareBy({ it.minute }, { it.slot.day }, { it.slot.index }))
        if (rice.isEmpty()) return null
        val cooked = rice.filter { it.minute - start <= LEFTOVER_WINDOW_MINUTES }
        return SessionRice(
            cooked.map { it.slot }, cooked.fold(0.0) { acc, it -> acc + it.rawG },
            rice.filter { it.minute - start > LEFTOVER_WINDOW_MINUTES }.map { it.slot },
        )
    }

    /** Repas lié à une session : ingrédients cuisinés pendant la session, riz cuit le jour même à part (`sameDayRice`). */
    data class SessionPrepMeal(val slot: MealSlot, val ingredients: List<IngredientDTO>, val sameDayRice: List<IngredientDTO>)

    /**
     * Repas liés à la session, par jour puis rang, avec ce qui se cuisine pendant la session : tout, sauf le riz des repas
     * mangés plus de 24 h après, cuit le jour même (FR-3313, note du 2026-12-20).
     */
    fun sessionPrep(days: List<DayPlanDTO>, session: PrepSessionDTO): List<SessionPrepMeal> {
        val sameDay = sessionRice(days, session)?.sameDay.orEmpty().toSet()
        return days.flatMap { day ->
            day.meals.mapIndexedNotNull { index, meal ->
                if (meal.prepSessionRef != session.index) return@mapIndexedNotNull null
                val slot = MealSlot(day.dayOffset, index)
                if (slot !in sameDay) return@mapIndexedNotNull SessionPrepMeal(slot, meal.ingredients, emptyList())
                val (rice, rest) = meal.ingredients.partition { rawRiceG(it) != null }
                SessionPrepMeal(slot, rest, rice)
            }
        }
    }
}
