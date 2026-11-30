package app.shreddish.core

/**
 * Repères de budget tirés du catalogue de prix (portage de `BudgetGuide.swift`, spec 027, FR-2707 à FR-2709) :
 * sources de protéines avec leur prix (envoyées à l'IA), prix plafond des protéines pour un budget, coût minimum
 * estimé d'une période (montré avant de générer). Prix moyens France, une portion.
 */
data class BudgetGuide(
    /** Toutes les sources, de la moins chère à la plus chère. */
    val proteins: List<Protein>,
    /** Coût d'un jour au plus bas pour les cibles, hors paquets ; 0 si inconnu. */
    val floorPerDayEur: Double,
    internal val otherPerDayEur: Double,
    internal val cheapestEurPer100gProtein: Double,
    internal val proteinTargetG: Double,
) {
    data class Protein(val name: String, val eurPer100gProtein: Double, val proteinG: Double, val lean: Boolean)

    /** Coût minimum estimé de `days` jours pour `portions` portions, paquets compris selon la base du budget. */
    fun minimumEur(days: Int, portions: Double = 1.0, basis: BudgetBasis = BudgetBasis.CHECKOUT) =
        BudgetMath.cents(floorPerDayEur * days * portions * packagingMargin(basis))

    /** Prix le plus haut d'une source de protéines (€ pour 100 g de protéines) pour un budget d'un jour, une portion. */
    fun proteinCeiling(dailyBudgetEur: Double): Double {
        if (proteinTargetG <= 0) return 0.0
        val allowance = (dailyBudgetEur / packagingMargin(BudgetBasis.CHECKOUT) - otherPerDayEur) / (proteinTargetG / 100)
        return BudgetMath.cents(maxOf(allowance, cheapestEurPer100gProtein) * CEILING_HEADROOM)
    }

    internal class Item(val name: String, val aisle: Aisle, val per100g: MacroTotals, val eurPerGram: Double) {
        val proteinShare get() = if (per100g.kcal > 0) per100g.proteinG * 4 / per100g.kcal else 0.0
        val eurPer100gProtein get() = if (per100g.proteinG > 0) eurPerGram * 100 * 100 / per100g.proteinG else Double.POSITIVE_INFINITY
        val eurPer1000Kcal get() = if (per100g.kcal > 0) eurPerGram * 100 * 1000 / per100g.kcal else Double.POSITIVE_INFINITY
    }

    companion object {
        const val MIN_PROTEIN = 7.0
        val IGNORED_GROUPS = setOf(6, 10)
        const val MIN_PROTEIN_SHARE = 0.25
        /** Source maigre : au moins 45 % des kcal en protéines. */
        const val LEAN_PROTEIN_SHARE = 0.45
        /** Minimum : protéines par les 3 sources maigres les moins chères. */
        const val FLOOR_SOURCES = 3
        const val PRODUCE_GRAMS_PER_DAY = 400.0
        const val CEILING_HEADROOM = 1.5

        fun packagingMargin(basis: BudgetBasis) = if (basis == BudgetBasis.CHECKOUT) 1.3 else 1.1

        fun make(
            targets: MacroTotals, excluded: List<String> = emptyList(), allergies: List<String> = emptyList(), diets: List<Diet> = emptyList(),
            prices: PriceCatalog = PriceCatalog.shared, foods: FoodCatalog = FoodCatalog.shared,
        ): BudgetGuide {
            val labels = PurchaseLabels { prices.purchase(it)?.product?.label }
            val items = candidates(prices, foods).filter { item ->
                val probe = MealDTO(
                    MealType.LUNCH, "", listOf(IngredientDTO(item.name, 100.0, "g", item.aisle, 0.0)),
                    prepMinutes = 0, kcal = 0.0, proteinG = 0.0, carbsG = 0.0, fatG = 0.0,
                )
                AIOutputValidator.excludedFood(probe, excluded) == null && AllergyGuard.conflict(probe, allergies, labels) == null &&
                    Diets.violation(probe, diets) == null
            }
            val proteins = items.filter { it.per100g.proteinG >= MIN_PROTEIN && it.proteinShare >= MIN_PROTEIN_SHARE }
                .sortedWith(compareBy<Item> { it.eurPer100gProtein }.thenBy { it.name })
            val picks = proteins.filter { it.proteinShare >= LEAN_PROTEIN_SHARE }.take(FLOOR_SOURCES)
            if (picks.isEmpty() || targets.kcal <= 0) return BudgetGuide(emptyList(), 0.0, 0.0, 0.0, 0.0)
            val eurPer100gProtein = picks.sumOf { it.eurPer100gProtein } / picks.size
            val kcalPerGramProtein = picks.sumOf { it.per100g.kcal / maxOf(it.per100g.proteinG, 1.0) } / picks.size
            val proteinCost = targets.proteinG / 100 * eurPer100gProtein
            val remainingKcal = maxOf(0.0, targets.kcal - targets.proteinG * kcalPerGramProtein)
            val energy = items.filter { it.per100g.kcal >= 300 }.sortedBy { it.eurPer1000Kcal }.take(3)
            val energyCost = if (energy.isEmpty()) 0.0 else remainingKcal / 1000 * energy.sumOf { it.eurPer1000Kcal } / energy.size
            val produce = items.filter { it.aisle == Aisle.FRUITS_LEGUMES }.map { it.eurPerGram }.sorted()
            val produceCost = if (produce.isEmpty()) 0.0 else produce[produce.size / 2] * PRODUCE_GRAMS_PER_DAY
            return BudgetGuide(
                proteins.map { Protein(it.name, BudgetMath.cents(it.eurPer100gProtein), it.per100g.proteinG, it.proteinShare >= LEAN_PROTEIN_SHARE) },
                BudgetMath.cents(proteinCost + energyCost + produceCost), energyCost + produceCost, eurPer100gProtein, targets.proteinG,
            )
        }

        internal fun candidates(prices: PriceCatalog, foods: FoodCatalog): List<Item> =
            prices.productsById.values.sortedBy { it.id }.mapNotNull { product ->
                val price = product.price?.takeIf { it > 0 } ?: return@mapNotNull null
                val (code, edibleYield) = prices.purchasedFood(product.id) ?: return@mapNotNull null
                if (edibleYield <= 0) return@mapNotNull null
                val food = foods.food(code) ?: return@mapNotNull null
                if (food.group in IGNORED_GROUPS) return@mapNotNull null
                val perGramBought = when (product.unit) {
                    MeasureUnit.PIECE -> price / (product.pieceG?.takeIf { it > 0 } ?: return@mapNotNull null)
                    MeasureUnit.G, MeasureUnit.ML -> price / 1000
                }
                Item(product.label, product.aisle, food.per100g, perGramBought / edibleYield)
            }
    }
}

/**
 * Choix des repas à remplacer quand les courses dépassent le plafond (portage de `BudgetReduction.swift`, spec 027,
 * FR-2703) : lignes de courses par coût par repas qui l'utilise, puis leurs repas du plus cher au moins cher.
 */
object BudgetReduction {
    const val MAX_ROUNDS = 3
    const val MAX_MEALS_PER_ROUND = 6
    const val MIN_ROUND_GAIN_EUR = 1.0
    /** Protéines perdues au plus sur un jour changé (g), sous la cible ou sous l'ancien jour. */
    const val PROTEIN_SLACK_G = 5.0

    /** Repas à remplacer, ligne qui l'a fait choisir et produits à retirer (noms des lignes de courses). */
    data class Target(val offset: Int, val index: Int, val cost: Double, val line: String, val drop: List<String>)

    private class Slot(val offset: Int, val index: Int, val cost: Double, val keys: Set<String>)

    fun targets(
        days: List<DayPlanDTO>, excess: Double, locked: Set<String> = emptySet(), recipeNames: Set<String> = emptySet(),
        owned: List<String> = emptyList(), pantry: List<IngredientDTO> = emptyList(), maxMeals: Int = MAX_MEALS_PER_ROUND,
        prices: PriceCatalog = PriceCatalog.shared,
    ): List<Target> {
        if (excess <= 0) return emptyList()
        val slots = days.flatMap { day ->
            day.meals.mapIndexedNotNull { index, meal ->
                if ("${day.dayOffset}-$index" in locked || meal.name in recipeNames || meal.prepSessionRef != null) null
                else Slot(day.dayOffset, index, meal.costEur, meal.ingredients.mapNotNull { ShoppingListBuilder.purchase(it, prices)?.key }.toSet())
            }
        }
        val all = ShoppingListBuilder.build(days.flatMap { d -> d.meals.flatMap { it.ingredients } }, owned, pantry, prices, emptySet())
        val lines = all.mapNotNull { line ->
            val users = slots.count { line.key in it.keys }
            if (line.costEur > 0 && users > 0) line to line.costEur / users else null
        }.sortedWith(compareByDescending<Pair<ShoppingLine, Double>> { it.second }.thenBy { it.first.key }).map { it.first }
        val picked = mutableListOf<Target>()
        var covered = 0.0
        for (line in lines) {
            if (picked.size >= maxMeals || covered >= excess) break
            val users = slots.filter { line.key in it.keys }
            for (i in picked.indices) {
                if (users.any { it.offset == picked[i].offset && it.index == picked[i].index }) picked[i] = picked[i].copy(drop = picked[i].drop + line.name)
            }
            val fresh = users.filter { slot -> picked.none { it.offset == slot.offset && it.index == slot.index } }
                .sortedWith(compareByDescending<Slot> { it.cost }.thenBy { it.offset }.thenBy { it.index })
            val taken = fresh.take(maxMeals - picked.size)
            val already = users.size - fresh.size
            covered += line.costEur * (taken.size + already) / users.size
            picked += taken.map { Target(it.offset, it.index, it.cost, line.name, listOf(line.name)) }
        }
        return picked
    }
}
