package app.shreddish.core

/**
 * Repères de budget tirés du catalogue de prix (portage de `BudgetGuide.swift`, spec 027, FR-2707 à FR-2713) :
 * sources de protéines avec leur prix, produits courants les moins chers et produits chers (envoyés à l'IA), prix
 * plafond des protéines pour un budget, coût minimum estimé d'une période (montré avant de générer). Prix moyens
 * France, une portion.
 */
data class BudgetGuide(
    /** Toutes les sources, de la moins chère à la plus chère. */
    val proteins: List<Protein>,
    /** Produits courants les moins chers : féculents, huile, fruits et légumes. */
    val cheap: List<String>,
    /** Produits chers hors protéines (plus petit paquet ≥ 2,50 €). */
    val pricey: List<String>,
    /** Coût d'un jour au plus bas pour les cibles, hors paquets ; 0 si inconnu. */
    val floorPerDayEur: Double,
    internal val otherPerDayEur: Double,
    internal val cheapestEurPer100gProtein: Double,
    internal val leanProteinG: Double,
) {
    data class Protein(
        val name: String, val eurPer100gProtein: Double, val proteinG: Double, val lean: Boolean,
        /** Protéine principale qu'elle donne à un repas (`VarietyCheck.mainProtein`), FR-2719. */
        val word: String = "",
    )

    /** Marge du budget sur le minimum (FR-2713). */
    enum class Level(val raw: String) { TIGHT("tight"), NORMAL("normal"), COMFORTABLE("comfortable") }

    /** Coût minimum estimé de `days` jours pour `portions` portions, paquets compris selon la base du budget. */
    fun minimumEur(days: Int, portions: Double = 1.0, basis: BudgetBasis = BudgetBasis.CHECKOUT) =
        BudgetMath.cents(floorPerDayEur * days * portions * packagingMargin(basis))

    /** Prix le plus haut d'une source de protéines (€ pour 100 g de protéines) pour un budget d'un jour, une portion. */
    fun proteinCeiling(dailyBudgetEur: Double): Double {
        if (leanProteinG <= 0) return BudgetMath.cents(cheapestEurPer100gProtein * CEILING_HEADROOM)
        val allowance = (dailyBudgetEur / packagingMargin(BudgetBasis.CHECKOUT) - otherPerDayEur) / (leanProteinG / 100)
        return BudgetMath.cents(maxOf(allowance, cheapestEurPer100gProtein) * CEILING_HEADROOM)
    }

    /** Marge d'un budget d'un jour (une portion, sur le ticket) au-dessus du minimum ; null si minimum inconnu. */
    fun level(dailyBudgetEur: Double): Level? {
        if (floorPerDayEur <= 0) return null
        val ratio = dailyBudgetEur / (floorPerDayEur * packagingMargin(BudgetBasis.CHECKOUT))
        return if (ratio < TIGHT_RATIO) Level.TIGHT else if (ratio >= COMFORTABLE_RATIO) Level.COMFORTABLE else Level.NORMAL
    }

    /** Jour au plus bas (FR-2712) : protéines des féculents et légumes déduites, lipides manquants par l'huile. */
    internal class Floor(targets: MacroTotals, lean: List<Item>, starches: List<Item>, fat: Item?, produce: List<Item>) {
        val leanProteinG: Double
        val eurPer100gProtein: Double
        val proteinCost: Double
        val otherCost: Double

        init {
            fun mean(list: List<Item>, value: (Item) -> Double) = if (list.isEmpty()) 0.0 else list.fold(0.0) { acc, it -> acc + value(it) } / list.size
            eurPer100gProtein = mean(lean) { it.eurPer100gProtein }
            val leanKcal = mean(lean) { it.per100g.kcal / maxOf(it.per100g.proteinG, 1.0) }
            val leanFat = mean(lean) { it.per100g.fatG / maxOf(it.per100g.proteinG, 1.0) }
            val starchProtein = mean(starches) { it.per100g.proteinG / maxOf(it.per100g.kcal, 1.0) }
            val starchFat = mean(starches) { it.per100g.fatG / maxOf(it.per100g.kcal, 1.0) }
            val grams = if (produce.isEmpty()) 0.0 else PRODUCE_GRAMS_PER_DAY
            val produceKcal = mean(produce) { it.per100g.kcal } * grams / 100
            val produceProtein = mean(produce) { it.per100g.proteinG } * grams / 100
            val produceFat = mean(produce) { it.per100g.fatG } * grams / 100
            var leanG = 0.0; var starch = 0.0; var oil = 0.0
            repeat(20) {
                starch = maxOf(0.0, targets.kcal - leanG * leanKcal - oil - produceKcal)
                leanG = maxOf(0.0, targets.proteinG - starch * starchProtein - produceProtein)
                oil = if (fat == null) 0.0 else maxOf(0.0, targets.fatG - leanG * leanFat - starch * starchFat - produceFat) * 9
            }
            leanProteinG = leanG
            proteinCost = leanG / 100 * eurPer100gProtein
            val produceCost = if (produce.isEmpty()) 0.0 else produce[produce.size / 2].eurPerGram * grams
            otherCost = starch / 1000 * mean(starches) { it.eurPer1000Kcal } + oil / 1000 * (fat?.eurPer1000Kcal ?: 0.0) + produceCost
        }
    }

    internal class Item(
        val id: String, val name: String, val aisle: Aisle, val group: Int, val per100g: MacroTotals, val eurPerGram: Double,
        val smallestPackEur: Double?, val byPiece: Boolean, val word: String = "",
    ) {
        val proteinShare get() = if (per100g.kcal > 0) per100g.proteinG * 4 / per100g.kcal else 0.0
        val eurPer100gProtein get() = if (per100g.proteinG > 0) eurPerGram * 100 * 100 / per100g.proteinG else Double.POSITIVE_INFINITY
        val eurPer1000Kcal get() = if (per100g.kcal > 0) eurPerGram * 100 * 1000 / per100g.kcal else Double.POSITIVE_INFINITY
        val isProtein get() = per100g.proteinG >= MIN_PROTEIN && proteinShare >= MIN_PROTEIN_SHARE
        val isCondiment get() = group in IGNORED_GROUPS && per100g.proteinG < CULINARY_PROTEIN_G
        val isStarch get() = group == STARCH_GROUP && id !in RECIPE_ONLY && per100g.kcal > 0 && per100g.carbsG * 4 / per100g.kcal >= STARCH_CARB_SHARE
        val isProduce get() = (aisle == Aisle.FRUITS_LEGUMES || aisle == Aisle.SURGELES) && !isProtein && group != STARCH_GROUP
    }

    companion object {
        const val MIN_PROTEIN = 7.0
        val IGNORED_GROUPS = setOf(6, 10)
        /** Aides culinaires riches en protéines (seitan, soja texturé, tofu) gardées : au moins 12 g pour 100 g. */
        const val CULINARY_PROTEIN_G = 12.0
        /** Astuces (FR-2715) : produits proposés seulement une fois acceptés, sous le nom de ce qui est mangé. */
        val HACK_PRODUCTS = mapOf("gluten ble" to "Seitan maison", "soja texture" to "Protéines de soja texturées réhydratées")
        const val MIN_PROTEIN_SHARE = 0.25
        /** Source maigre : au moins 45 % des kcal en protéines. */
        const val LEAN_PROTEIN_SHARE = 0.45
        /** Minimum : protéines par les 3 sources maigres les moins chères, kcal par les 3 féculents les moins chers. */
        const val FLOOR_SOURCES = 3
        const val PRODUCE_GRAMS_PER_DAY = 400.0
        const val CEILING_HEADROOM = 1.5
        const val STARCH_GROUP = 3
        const val FAT_GROUP = 9
        const val STARCH_CARB_SHARE = 0.6
        val RECIPE_ONLY = setOf("farine")
        const val CHEAP_STARCHES = 4
        const val CHEAP_FATS = 1
        const val CHEAP_VEGETABLES = 6
        const val CHEAP_FRUITS = 3
        const val PRICEY_PACK_EUR = 2.5
        const val PRICEY_PRODUCE_FACTOR = 2.0
        const val TIGHT_RATIO = 1.15
        const val COMFORTABLE_RATIO = 1.6

        /** Ticket ≈ +10 à +22 % du mangé (mesuré le 2026-11-30, restes reportés compris). */
        fun packagingMargin(basis: BudgetBasis) = if (basis == BudgetBasis.CHECKOUT) 1.2 else 1.1

        fun make(
            targets: MacroTotals, excluded: List<String> = emptyList(), allergies: List<String> = emptyList(), diets: List<Diet> = emptyList(),
            accepted: Set<String> = emptySet(), variety: Variety = Variety.BALANCED, prices: PriceCatalog = PriceCatalog.shared,
            foods: FoodCatalog = FoodCatalog.shared,
        ): BudgetGuide {
            val labels = PurchaseLabels { prices.purchase(it)?.product?.label }
            val all = candidates(prices, foods, accepted).filter { item ->
                val probe = MealDTO(
                    MealType.LUNCH, "", listOf(IngredientDTO(item.name, 100.0, "g", item.aisle, 0.0)),
                    prepMinutes = 0, kcal = 0.0, proteinG = 0.0, carbsG = 0.0, fatG = 0.0,
                )
                AIOutputValidator.excludedFood(probe, excluded) == null && AllergyGuard.conflict(probe, allergies, labels) == null &&
                    Diets.violation(probe, diets) == null
            }
            val items = all.filter { !it.isCondiment }
            val proteins = items.filter { it.isProtein }.sortedWith(compareBy<Item> { it.eurPer100gProtein }.thenBy { it.name })
            // Sources maigres mêlées selon la façon de manger (FR-2719 : 2 en routine, 3 équilibré, 4 varié).
            val picks = proteins.filter { it.proteinShare >= LEAN_PROTEIN_SHARE }.take(variety.floorSources)
            if (picks.isEmpty() || targets.kcal <= 0) return BudgetGuide(emptyList(), emptyList(), emptyList(), 0.0, 0.0, 0.0, 0.0)
            val starches = items.filter { it.isStarch }.sortedWith(compareBy<Item> { it.eurPer1000Kcal }.thenBy { it.name })
            val fats = items.filter { it.group == FAT_GROUP }.sortedWith(compareBy<Item> { it.eurPer1000Kcal }.thenBy { it.name })
            val produce = items.filter { it.isProduce }.sortedWith(compareBy<Item> { it.eurPerGram }.thenBy { it.name })
            val floor = Floor(targets, picks, starches.take(FLOOR_SOURCES), fats.firstOrNull(), produce)
            val cheap = starches.take(CHEAP_STARCHES) + fats.take(CHEAP_FATS) +
                produce.filter { !it.byPiece }.take(CHEAP_VEGETABLES) + produce.filter { it.byPiece }.take(CHEAP_FRUITS)
            val cheapNames = cheap.map { it.name }.toSet()
            val produceMedian = if (produce.isEmpty()) 0.0 else produce[produce.size / 2].eurPerGram
            val pricey = all.filter { item ->
                !item.isStarch && (!item.isProtein || item.isCondiment) && item.name !in cheapNames &&
                    (item.smallestPackEur ?: 0.0) >= PRICEY_PACK_EUR &&
                    (item.group == FAT_GROUP || item.aisle != Aisle.VIANDE_POISSON && item.aisle != Aisle.CREMERIE) &&
                    (!item.isProduce || item.eurPerGram >= produceMedian * PRICEY_PRODUCE_FACTOR)
            }.sortedWith(compareByDescending<Item> { it.smallestPackEur ?: 0.0 }.thenByDescending { it.name })
            return BudgetGuide(
                proteins.map { Protein(it.name, BudgetMath.cents(it.eurPer100gProtein), it.per100g.proteinG, it.proteinShare >= LEAN_PROTEIN_SHARE, it.word) },
                cheap.map { it.name }, pricey.map { it.name },
                BudgetMath.cents(floor.proteinCost + floor.otherCost), floor.otherCost, floor.eurPer100gProtein, floor.leanProteinG,
            )
        }

        /** Produits chiffrés ; morceau à préparer écarté, achat malin appliqué au prix et nom de l'équivalent (FR-2718). */
        internal fun candidates(prices: PriceCatalog, foods: FoodCatalog, accepted: Set<String> = emptySet()): List<Item> =
            prices.productsById.values.sortedBy { it.id }.mapNotNull { product ->
                if (prices.cuts[product.id]?.prep?.isNotEmpty() == true) return@mapNotNull null
                if (product.id in HACK_PRODUCTS && product.id !in accepted) return@mapNotNull null
                val price = product.price?.takeIf { it > 0 } ?: return@mapNotNull null
                val (code, edibleYield) = prices.purchasedFood(product.id) ?: return@mapNotNull null
                if (edibleYield <= 0) return@mapNotNull null
                val food = foods.food(code) ?: return@mapNotNull null
                var perGramBought: Double
                val pack: Double?
                when (product.unit) {
                    MeasureUnit.PIECE -> {
                        perGramBought = price / (product.pieceG?.takeIf { it > 0 } ?: return@mapNotNull null)
                        pack = product.packs.minOrNull()?.let { it * price }
                    }
                    MeasureUnit.G, MeasureUnit.ML -> {
                        perGramBought = price / 1000
                        pack = product.packs.minOrNull()?.let { it * price / 1000 }
                    }
                }
                val smartBuy = prices.smartBuy(product.id)
                var name = HACK_PRODUCTS[product.id] ?: product.label
                if (product.id in accepted && smartBuy != null && smartBuy.originalPerKg > 0) {
                    perGramBought *= smartBuy.perKg / smartBuy.originalPerKg
                    name = BudgetHack.ingredientName(smartBuy)
                }
                Item(product.id, name, product.aisle, food.group, food.per100g, perGramBought / edibleYield, pack, product.unit == MeasureUnit.PIECE, FoodMatcher.tokens(food.name).firstOrNull() ?: "")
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

    /**
     * Repas que « Réduire le coût » peut remplacer : encore prévu, aujourd'hui ou après. Jours passés figés (journal),
     * statut relu juste avant chaque remplacement (coché pendant l'appel : gardé).
     */
    fun isReplaceable(status: MealStatus, day: java.time.LocalDate, today: java.time.LocalDate) =
        status == MealStatus.PLANNED && !day.isBefore(today)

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

/**
 * Astuce d'achat (portage de `BudgetHack.swift`, spec 027, FR-2715) : morceau à préparer soi-même ou produit fait
 * maison, proposée et jamais imposée ; réponse gardée avec les achats malins.
 */
data class BudgetHack(val id: String, val kind: Kind, val label: String, val prep: List<String>) {
    enum class Kind { CUT, HOMEMADE }

    companion object {
        fun available(prices: PriceCatalog = PriceCatalog.shared): List<BudgetHack> {
            val cuts = prices.allSmartBuys.values.filter { it.prep.isNotEmpty() }.sortedBy { it.original.id }
                .map { BudgetHack(it.original.id, Kind.CUT, it.product.label, it.prep) }
            val homemade = BudgetGuide.HACK_PRODUCTS.keys.sorted().mapNotNull { id ->
                prices.product(id)?.let { BudgetHack(id, Kind.HOMEMADE, it.label, emptyList()) }
            }
            return cuts + homemade
        }

        /** Produit acheté par un achat malin appliqué, tel que nommé dans les recettes (FR-2718). */
        val INGREDIENT_NAMES = mapOf("porc filet" to "Rôti de porc dégraissé", "poulet entier" to "Poulet entier découpé")

        fun ingredientName(smartBuy: SmartBuy) = INGREDIENT_NAMES[smartBuy.productId] ?: smartBuy.product.label

        /**
         * Repas aux achats malins appliqués d'office (FR-2718) : ingrédient du morceau d'origine ou de son équivalent
         * nommé comme le produit acheté, rattaché au morceau d'origine et chiffré au kg préparé.
         */
        fun applied(meal: MealDTO, hacks: Set<String>, prices: PriceCatalog = PriceCatalog.shared): MealDTO {
            val swaps = hacks.mapNotNull { prices.smartBuy(it) }
            if (swaps.isEmpty()) return meal
            var changed = false
            val ingredients = meal.ingredients.map { ingredient ->
                if (ingredient.measureUnit == MeasureUnit.PIECE) return@map ingredient
                val link = prices.purchase(ingredient) ?: return@map ingredient
                val swap = swaps.firstOrNull { link.product.id == it.original.id || link.product.id == it.productId } ?: return@map ingredient
                var code = ingredient.foodCode
                var edibleYield = link.edibleYield
                if (link.product.id != swap.original.id) {
                    // Équivalent nommé par l'IA : code du morceau d'origine de même part comestible (cuit ou cru).
                    val codes = prices.links(swap.original.id)
                    val target = codes.firstOrNull { it.second == link.edibleYield } ?: codes.firstOrNull() ?: return@map ingredient
                    code = target.first
                    edibleYield = target.second
                }
                changed = true
                Pricing.withUnitPrice(
                    ingredient.copy(name = ingredientName(swap), foodCode = code, unitPriceEur = BudgetMath.cents(swap.perKg / maxOf(edibleYield, 0.01))),
                )
            }
            if (!changed) return meal
            return meal.copy(ingredients = ingredients, costEur = BudgetMath.cents(ingredients.fold(0.0) { acc, i -> acc + i.costEur }))
        }
    }
}

/**
 * Astuces d'achat d'un planning (portage de `PlanHacks.swift`, FR-2718) : budget serré sans astuce, un « oui » déjà
 * donné s'applique d'office ; sinon, la carte des courses le propose pour ce planning seulement.
 */
object PlanHacks {
    enum class Use(val raw: String) {
        APPLIED("applied"), ACCEPTED("accepted"), DECLINED("declined");

        companion object { fun of(raw: String?) = entries.firstOrNull { it.raw == raw } }
    }

    /** Budget serré : plafond de la période sous 1,15 × le minimum estimé (le minimum est optimiste). */
    fun isTight(ceilingEur: Double, minimumEur: Double) = ceilingEur < minimumEur * BudgetGuide.TIGHT_RATIO

    fun atGeneration(choices: Map<String, Boolean>, tight: Boolean, prices: PriceCatalog = PriceCatalog.shared): Map<String, Use> =
        if (!tight) emptyMap()
        else choices.filterKeys { prices.smartBuy(it) != null }.mapValues { if (it.value) Use.APPLIED else Use.DECLINED }

    /** Astuces des repères de l'IA : faits maison acceptés, achats malins appliqués à ce planning. */
    fun guideAccepted(choices: Map<String, Boolean>, uses: Map<String, Use>, prices: PriceCatalog = PriceCatalog.shared): Set<String> =
        choices.filter { it.value && prices.smartBuy(it.key) == null }.keys + uses.filterValues { it == Use.APPLIED }.keys

    fun applied(uses: Map<String, Use>) = uses.filterValues { it == Use.APPLIED }.keys
    fun accepted(uses: Map<String, Use>) = uses.filterValues { it != Use.DECLINED }.keys
}
