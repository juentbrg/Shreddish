package app.shreddish.core

import kotlin.math.abs

/** Fruits et légumes par moitié de pièce au moins (portage de `WholeProduce.swift`). */
object WholeProduce {
    private data class Rule(val wholeG: Double? = null, val step: Double)

    private val RULES = mapOf(
        "avocat" to Rule(step = 0.5), "banane" to Rule(step = 0.5), "pomme" to Rule(step = 0.5), "poire" to Rule(step = 0.5),
        "orange" to Rule(step = 0.5), "kiwi" to Rule(step = 1.0), "citron" to Rule(step = 0.5),
        "courgette" to Rule(250.0, 0.5), "poivron" to Rule(150.0, 0.5), "oignon" to Rule(100.0, 0.5),
        "aubergine" to Rule(300.0, 0.5), "concombre" to Rule(300.0, 0.5),
    )
    private val PROCESSED = listOf(
        "seche", "deshydrate", "zeste", "vinaigre", "jus", "confit", "sirop", "poudre", "chips", "frit",
        "puree", "compote", "surgele", "congele", "conserve", "appertise",
    )

    private fun isProcessed(ingredient: IngredientDTO): Boolean {
        val names = listOfNotNull(ingredient.name, ingredient.foodCode?.let { FoodCatalog.shared.food(it)?.name })
        return names.any { name -> PROCESSED.any { TextNormalizer.containsWords(name, it) } }
    }

    private fun portion(ingredient: IngredientDTO, catalog: PriceCatalog = PriceCatalog.shared): Pair<Double, Double>? {
        if (isProcessed(ingredient)) return null
        val link = catalog.purchase(ingredient) ?: return null
        val rule = RULES[link.product.id] ?: return null
        val whole = rule.wholeG ?: link.product.pieceG ?: return null
        if (whole <= 0) return null
        val yield = if (ingredient.foodCode == null) catalog.purchasedFood(link.product.id)?.second ?: 1.0 else link.edibleYield
        return whole * minOf(yield, 1.0) to rule.step
    }

    fun isWhole(ingredient: IngredientDTO) = portion(ingredient) != null

    fun pieces(ingredient: IngredientDTO): Double? {
        val (edibleG, step) = portion(ingredient) ?: return null
        val count = when (ingredient.measureUnit) {
            MeasureUnit.PIECE -> ingredient.quantity
            MeasureUnit.G, MeasureUnit.ML -> ingredient.quantity / edibleG
            null -> 0.0
        }
        return maxOf(step, (count / step).roundedSwift() * step)
    }

    fun snapped(ingredient: IngredientDTO): IngredientDTO {
        val (edibleG, _) = portion(ingredient) ?: return ingredient
        val pieces = pieces(ingredient) ?: return ingredient
        val quantity = when (ingredient.measureUnit) {
            MeasureUnit.PIECE -> pieces
            MeasureUnit.G, MeasureUnit.ML -> (pieces * edibleG).roundedSwift()
            null -> return ingredient
        }
        return Pricing.withUnitPrice(ingredient.copy(quantity = quantity))
    }

    fun snap(meal: MealDTO) = meal.copy(ingredients = meal.ingredients.map(::snapped))
}

/** Totaux et écarts à la cible (portage de `Totals.swift`, partie planification). */
object Totals {
    const val OFF_TARGET_THRESHOLD = 0.10

    /** Jour réussi à 50 kcal près : portions et valeurs nutritionnelles ne sont pas exactes à l'unité (2026-12-29). */
    const val DAY_TOLERANCE_KCAL = 50

    fun planned(meals: List<MealDTO>) = meals.map { it.macros }.sum()

    fun deviation(totals: MacroTotals, targetKcal: Double) = if (targetKcal <= 0) 0.0 else (totals.kcal - targetKcal) / targetKcal

    fun isOffTarget(deviation: Double) = abs(deviation) > OFF_TARGET_THRESHOLD + 1e-9

    /** Kcal mangées à la tolérance près : ni reste, ni dépassement à afficher. Valeurs arrondies, comme à l'écran. */
    fun isOnTarget(eatenKcal: Double, targetKcal: Double) = targetKcal > 0 && abs(Math.round(eatenKcal) - Math.round(targetKcal)) <= DAY_TOLERANCE_KCAL

    /** Protéines au-delà de cette part de la cible après ajustement : jour régénéré (spec 033, notes du 2026-12-16). */
    const val PROTEIN_EXCESS_RATIO = 1.2

    /**
     * Jour à régénérer après ajustement (spec 010) : kcal à plus de 10 %, protéines sous 90 % ou au-dessus de 120 %
     * (spec 033 : excès porté par la composition), ou glucides ou lipides à plus de 25 %.
     */
    fun needsRegeneration(totals: MacroTotals, targets: MacroTotals): Boolean {
        fun far(value: Double, target: Double) = target > 0 && abs(value - target) / target > 0.25
        return isOffTarget(deviation(totals, targets.kcal)) || totals.proteinG < 0.9 * targets.proteinG ||
            (targets.proteinG > 0 && totals.proteinG > PROTEIN_EXCESS_RATIO * targets.proteinG) ||
            far(totals.carbsG, targets.carbsG) || far(totals.fatG, targets.fatG)
    }

    fun targetDistance(totals: MacroTotals, targets: MacroTotals): Double = listOf(
        totals.kcal to targets.kcal, totals.proteinG to targets.proteinG, totals.carbsG to targets.carbsG, totals.fatG to targets.fatG,
    ).fold(0.0) { acc, (v, t) -> acc + if (t > 0) abs(v - t) / t else 0.0 }
}

/**
 * Portions ajustées pour atteindre les cibles (portage de `PortionAdjuster.swift`). Féculents rigides (`RigidStarch`,
 * spec 033), compléments à macros (spec 007, FR-606 : par demi-dose) et œufs entiers (`WholeEgg`, spec 033, FR-3311 : à
 * l'œuf près) posés d'abord à leur quantité pratique, puis fixes.
 */
object PortionAdjuster {
    val FACTOR = 0.6..1.6
    val FAT_FACTOR = 0.5..3.0
    private const val LOW_ENERGY_KCAL = 60.0
    /** Laitage maigre ou blanc d'œuf : au moins ces g de protéines pour 100 g, levier protéines malgré moins de 60 kcal. */
    private const val LEAN_PROTEIN_G = 6.0
    /** Groupes Ciqual des sources de protéines maigres : viandes, œufs, poissons (4) ; produits laitiers (5). */
    private val LEAN_PROTEIN_GROUPS = setOf(4, 5)
    /** Poids des protéines au-dessus de la cible (6 en dessous) : un excès gêne moins qu'un manque (spec 033). */
    private const val PROTEIN_OVER_WEIGHT = 3.0
    /** Levier qui porte les œufs entiers (FR-3311) ; facteur borné à `FACTOR` avant l'arrondi à l'œuf. */
    private val EGG_LEVER = Lever.FAT
    private const val MAX_OIL_PER_MEAL_ML = 20.0
    private const val FAT_GAP_TOLERANCE = 5.0

    internal enum class Lever { PROTEIN, CARBS, FAT }

    /** Huile ajoutée quand aucun ingrédient ne permet d'atteindre les lipides (Ciqual 17130, colza). */
    val COOKING_OIL = IngredientDTO("Huile de colza", 0.0, "ml", Aisle.EPICERIE, 0.0, unitPriceEur = 3.5, foodCode = 17130)

    fun adjust(meals: List<MealDTO>, targets: MacroTotals, resolver: NutritionResolver, oil: IngredientDTO? = COOKING_OIL): List<MealDTO> {
        val scaled = scale(meals.map { RigidStarch.snap(it, resolver) }, targets, resolver)
        return if (oil == null) scaled else topUpFat(scaled, targets, oil, resolver)
    }

    /**
     * Rigides d'abord (FR-3303) : facteur des féculents riz et pain compris, rigides posés, puis élastiques recalculés.
     * Compléments à macros de même, dans le levier protéines, par demi-dose.
     */
    private fun scale(input: List<MealDTO>, targets: MacroTotals, resolver: NutritionResolver): List<MealDTO> {
        var meals = input
        val first = split(meals, resolver)
        if (first.rigid.kcal > 0 || first.dosed.kcal > 0 || first.eggs.kcal > 0) {
            val levers = first.levers.toMutableList()
            levers[Lever.CARBS.ordinal] = levers[Lever.CARBS.ordinal] + first.rigid
            levers[Lever.PROTEIN.ordinal] = levers[Lever.PROTEIN.ordinal] + first.dosed
            levers[EGG_LEVER.ordinal] = levers[EGG_LEVER.ordinal] + first.eggs
            val factors = solve(first.fixed, levers, targets)
            val eggFactor = factors[EGG_LEVER.ordinal].coerceIn(FACTOR.start, FACTOR.endInclusive)
            meals = meals.map {
                placeEggs(eggFactor, placeDoses(factors[Lever.PROTEIN.ordinal], placeRigid(factors[Lever.CARBS.ordinal], it, resolver), resolver), resolver)
            }
        }
        val second = split(meals, resolver)
        val factors = solve(second.fixed + second.rigid + second.dosed + second.eggs, second.levers, targets)
        if (factors.none { abs(it - 1) > 0.02 }) return meals
        return meals.map { apply(factors, it, resolver) }
    }

    private class Split(val fixed: MacroTotals, val levers: List<MacroTotals>, val rigid: MacroTotals, val dosed: MacroTotals, val eggs: MacroTotals)

    private fun split(meals: List<MealDTO>, resolver: NutritionResolver): Split {
        var fixed = MacroTotals.ZERO
        var rigid = MacroTotals.ZERO
        var dosed = MacroTotals.ZERO
        var eggs = MacroTotals.ZERO
        val levers = MutableList(Lever.entries.size) { MacroTotals.ZERO }
        for (meal in meals) {
            val parts = parts(meal, resolver)
            if (parts == null) { fixed += meal.macros; continue }
            for (part in parts) {
                when {
                    part.rigid -> rigid += part.macros
                    part.dosed -> dosed += part.macros
                    part.egg -> eggs += part.macros
                    part.lever != null -> levers[part.lever.ordinal] = levers[part.lever.ordinal] + part.macros
                    else -> fixed += part.macros
                }
            }
        }
        return Split(fixed, levers, rigid, dosed, eggs)
    }

    /** Rigide posé par le solveur : riz et pain en g (pièces déjà ramenées en g par `RigidStarch.snap`). */
    internal fun isPlaced(ingredient: IngredientDTO) = ingredient.measureUnit != MeasureUnit.PIECE && RigidStarch.isRigid(ingredient)

    private fun placeRigid(factor: Double, meal: MealDTO, resolver: NutritionResolver): MealDTO {
        if (parts(meal, resolver) == null || meal.ingredients.none(::isPlaced)) return meal
        var total = MacroTotals.ZERO
        val ingredients = meal.ingredients.map { original ->
            var ingredient = original
            if (isPlaced(ingredient)) ingredient = Pricing.withUnitPrice(RigidStarch.practical(ingredient.copy(quantity = ingredient.quantity * factor)))
            total += (resolver.macrosPerGram(ingredient) ?: MacroTotals.ZERO) * (ingredient.grams ?: 0.0)
            ingredient
        }
        return meal.copy(ingredients = ingredients).withMacros(total.rounded)
            .copy(costEur = BudgetMath.cents(ingredients.fold(0.0) { acc, i -> acc + i.costEur }))
    }

    /** Compléments à macros multipliés par `factor`, à la demi-dose la plus proche (une au moins) (spec 007, FR-606). */
    internal fun placeDoses(factor: Double, meal: MealDTO, resolver: NutritionResolver): MealDTO {
        if (parts(meal, resolver) == null || meal.ingredients.none { servingG(it, resolver) != null }) return meal
        var total = MacroTotals.ZERO
        val ingredients = meal.ingredients.map { original ->
            var ingredient = original
            servingG(ingredient, resolver)?.let { serving ->
                val half = serving / 2
                ingredient = ingredient.copy(quantity = (maxOf(1.0, (ingredient.quantity * factor / half).roundedSwift()) * half).roundedSwift())
            }
            total += (resolver.macrosPerGram(ingredient) ?: MacroTotals.ZERO) * (ingredient.grams ?: 0.0)
            ingredient
        }
        return meal.copy(ingredients = ingredients).withMacros(total.rounded)
    }

    /** Œufs entiers multipliés par `factor`, à l'œuf entier le plus proche (un au moins) ; macros et coût recalculés (FR-3311). */
    private fun placeEggs(factor: Double, meal: MealDTO, resolver: NutritionResolver): MealDTO {
        if (parts(meal, resolver) == null || meal.ingredients.none { WholeEgg.isWholeEgg(it) }) return meal
        var total = MacroTotals.ZERO
        val ingredients = meal.ingredients.map { original ->
            val ingredient = WholeEgg.placed(original, factor)
            total += (resolver.macrosPerGram(ingredient) ?: MacroTotals.ZERO) * (ingredient.grams ?: 0.0)
            ingredient
        }
        return meal.copy(ingredients = ingredients).withMacros(total.rounded)
            .copy(costEur = BudgetMath.cents(ingredients.fold(0.0) { acc, i -> acc + i.costEur }))
    }

    /** Taille de dose d'un complément à macros posé par demi-dose ; null pour tout autre ingrédient. */
    internal fun servingG(ingredient: IngredientDTO, resolver: NutritionResolver): Double? {
        if (ingredient.measureUnit != MeasureUnit.G) return null
        val supplement = resolver.supplement(ingredient.name) ?: return null
        val serving = supplement.servingG ?: return null
        if (supplement.kind != SupplementKind.MACRO || serving <= 0 || supplement.macros(1.0) == null) return null
        return serving
    }

    private fun topUpFat(meals: List<MealDTO>, targets: MacroTotals, oil: IngredientDTO, resolver: NutritionResolver): List<MealDTO> {
        val gap = targets.fatG - Totals.planned(meals).fatG
        val perMl = resolver.macrosPerGram(oil)
        if (gap <= FAT_GAP_TOLERANCE || perMl == null || perMl.fatG <= 0) return meals
        var hosts = meals.indices.filter { meals[it].type == MealType.LUNCH || meals[it].type == MealType.DINNER }
        if (hosts.isEmpty()) hosts = meals.indices.filter { meals[it].type != MealType.SNACK }
        if (hosts.isEmpty()) return meals
        val share = minOf(MAX_OIL_PER_MEAL_ML, gap / perMl.fatG / hosts.size.toDouble())
        val quantity = maxOf(5.0, (share / 5).roundedSwift() * 5)
        val result = meals.toMutableList()
        for (index in hosts) {
            val meal = result[index]
            val existing = meal.ingredients.indexOfFirst { NutritionResolver.key(it.name).startsWith("huile") }
            val ingredients = meal.ingredients.toMutableList()
            if (existing >= 0) {
                ingredients[existing] = Pricing.withUnitPrice(ingredients[existing].let { it.copy(quantity = it.quantity + quantity) })
            } else {
                ingredients += resolver.priced(oil.copy(quantity = quantity))
            }
            val added = perMl * quantity
            result[index] = meal.copy(ingredients = ingredients).withMacros((meal.macros + added).rounded)
                .copy(costEur = BudgetMath.cents(ingredients.fold(0.0) { acc, i -> acc + i.costEur }))
        }
        return result
    }

    /** Élastique : ni pièce, ni complément, ni fruit ou légume par moitié, ni féculent rigide, ni œuf entier. */
    internal fun adjustable(ingredient: IngredientDTO, resolver: NutritionResolver) =
        ingredient.measureUnit != MeasureUnit.PIECE && resolver.supplement(ingredient.name) == null && !WholeProduce.isWhole(ingredient) &&
            !RigidStarch.isRigid(ingredient) && !WholeEgg.isWholeEgg(ingredient)

    /** Au moins un féculent élastique dans ces repas (FR-3304). */
    fun hasElasticStarch(meals: List<MealDTO>, resolver: NutritionResolver) = meals.any { meal ->
        meal.ingredients.any { ingredient ->
            val perGram = resolver.macrosPerGram(ingredient)
            adjustable(ingredient, resolver) && perGram != null && lever(perGram) == Lever.CARBS
        }
    }

    private class Part(val macros: MacroTotals, val lever: Lever?, val rigid: Boolean, val dosed: Boolean, val egg: Boolean)

    private fun parts(meal: MealDTO, resolver: NutritionResolver): List<Part>? = meal.ingredients.map { ingredient ->
        val perGram = resolver.macrosPerGram(ingredient) ?: return null
        val grams = ingredient.grams ?: return null
        Part(
            perGram * grams, if (adjustable(ingredient, resolver)) lever(ingredient, perGram, resolver) else null, isPlaced(ingredient),
            servingG(ingredient, resolver) != null, WholeEgg.isWholeEgg(ingredient),
        )
    }

    /**
     * Levier d'un ingrédient rapproché : levier dominant, ou protéines pour un laitage maigre ou un blanc d'œuf (moins de
     * 60 kcal, au moins 6 g de protéines pour 100 g ; groupes viandes-œufs-poissons et produits laitiers).
     */
    internal fun lever(ingredient: IngredientDTO, perGram: MacroTotals, resolver: NutritionResolver): Lever? {
        lever(perGram)?.let { return it }
        val group = ingredient.foodCode?.let { resolver.catalog.food(it)?.group } ?: return null
        if (group !in LEAN_PROTEIN_GROUPS) return null
        val kcal = perGram.kcal * 100
        val lean = kcal > 0 && perGram.proteinG * 100 >= LEAN_PROTEIN_G && 4 * perGram.proteinG * 100 / kcal >= 0.4
        return if (lean) Lever.PROTEIN else null
    }

    private fun lever(perGram: MacroTotals): Lever? {
        val kcal = perGram.kcal * 100
        if (kcal < LOW_ENERGY_KCAL) return null
        val protein = 4 * perGram.proteinG * 100 / kcal
        val carbs = 4 * perGram.carbsG * 100 / kcal
        val fat = 9 * perGram.fatG * 100 / kcal
        if (protein >= 0.4) return Lever.PROTEIN
        return if (carbs >= fat) Lever.CARBS else Lever.FAT
    }

    private fun solve(fixed: MacroTotals, levers: List<MacroTotals>, targets: MacroTotals): List<Double> {
        val goals = listOf(targets.proteinG, targets.carbsG, targets.fatG, targets.kcal)
        // Protéines puis kcal avant glucides et lipides : les kcal Ciqual comptent aussi les fibres (≈ 2 kcal/g).
        val weights = listOf(6.0, 1.0, 1.0, 10.0)
        fun vector(m: MacroTotals) = listOf(m.proteinG, m.carbsG, m.fatG, m.kcal)
        val base = vector(fixed)
        val columns = levers.map(::vector)
        val factors = MutableList(levers.size) { 1.0 }
        repeat(60) {
            for (lever in factors.indices) {
                var numerator = 0.0
                var denominator = 0.0
                for (index in goals.indices) {
                    if (goals[index] <= 0) continue
                    val others = base[index] + factors.indices.filter { it != lever }.fold(0.0) { acc, other -> acc + factors[other] * columns[other][index] }
                    // Protéines au-dessus de la cible : poids réduit (un excès gêne moins qu'un manque).
                    val over = index == 0 && others + factors[lever] * columns[lever][index] > goals[index]
                    val scale = (if (over) PROTEIN_OVER_WEIGHT else weights[index]) / (goals[index] * goals[index])
                    numerator += scale * (goals[index] - others) * columns[lever][index]
                    denominator += scale * columns[lever][index] * columns[lever][index]
                }
                if (denominator <= 0) continue
                val range = if (lever == Lever.FAT.ordinal) FAT_FACTOR else FACTOR
                factors[lever] = (numerator / denominator).coerceIn(range.start, range.endInclusive)
            }
        }
        return factors
    }

    private fun apply(factors: List<Double>, meal: MealDTO, resolver: NutritionResolver): MealDTO {
        if (parts(meal, resolver) == null) return meal
        var total = MacroTotals.ZERO
        val ingredients = meal.ingredients.map { original ->
            val perGram = resolver.macrosPerGram(original) ?: return@map original
            var ingredient = original
            val lever = if (adjustable(ingredient, resolver)) lever(ingredient, perGram, resolver) else null
            if (lever != null) {
                ingredient = Pricing.withUnitPrice(ingredient.copy(quantity = roundedQuantity(ingredient.quantity * factors[lever.ordinal])))
            }
            total += perGram * (ingredient.grams ?: 0.0)
            ingredient
        }
        return meal.copy(ingredients = ingredients).withMacros(total.rounded)
            .copy(costEur = BudgetMath.cents(ingredients.fold(0.0) { acc, i -> acc + i.costEur }))
    }

    /** Au gramme sous 20 g, aux 5 g au-delà. */
    internal fun roundedQuantity(quantity: Double) = if (quantity < 20) maxOf(1.0, quantity.roundedSwift()) else (quantity / 5).roundedSwift() * 5
}
