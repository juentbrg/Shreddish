package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlin.math.abs

/** Calculs d'argent (portage de `BudgetMath`). */
object BudgetMath {
    fun dayLimit(weeklyBudget: Double, tolerance: Double, otherDaysCost: Double) = maxOf(0.0, weeklyBudget * (1 + tolerance) - otherDaysCost)
    fun mealLimit(dayLimit: Double, otherMealsCost: Double) = maxOf(0.0, dayLimit - otherMealsCost)
    /** Arrondi au centime, pour les messages et les comparaisons. */
    fun cents(value: Double) = (value * 100).roundedSwift() / 100
}

/** Prix de référence d'un aliment Ciqual (spec 011). */
data class FoodPrice(val eurPerKg: Double, val edibleYield: Double = 1.0) {
    val eurPerEdibleKg get() = if (edibleYield > 0) eurPerKg / edibleYield else eurPerKg
}

/** Produit acheté en magasin (spec 012). */
data class PurchaseProduct(
    val id: String,
    val label: String,
    val unit: MeasureUnit = MeasureUnit.G,
    val pieceG: Double? = null,
    val aisle: Aisle = Aisle.AUTRE,
    val price: Double? = null,
    val packs: List<Double> = emptyList(),
    /** Jours où un paquet entamé reste bon (FR-2723, `ShelfLife`). */
    val keepsDays: Int = ShelfLife.PANTRY_DAYS,
    /** Vendu aussi en vrac, à la pièce (spec 027, FR-2724) : oignons, carottes, pommes de terre. */
    val loose: Loose? = null,
    /** Viande à la coupe (FR-2726) : achetée au poids, jamais en barquette ni surgelée sur la liste ; `packs` sert seulement à estimer le stock. */
    val weighed: Boolean = false,
) {
    /** Le reste d'un paquet entamé ne tient pas jusqu'à la semaine suivante : compté comme dépensé. */
    val perishable get() = keepsDays < ShelfLife.CARRY_DAYS

    fun cost(quantity: Double) = price?.let { if (unit == MeasureUnit.PIECE) it * quantity else it * quantity / 1000 }

    /** Coût de paquets entiers : prix au kg baissé en filet quand le produit se vend aussi en vrac (FR-2724). */
    fun packCost(quantity: Double) = cost(quantity)?.let { it * (1 - (loose?.packDiscount ?: 0.0)) }

    /**
     * Vente en vrac d'un produit aussi vendu en filet ou en sachet (FR-2724) : au prix du catalogue, pièces entières ; le
     * filet coûte `packDiscount` de moins au kg (hypothèse par produit, `tools/prices/foods.json`).
     */
    data class Loose(val pieceG: Double, val packDiscount: Double)

    companion object {
        fun of(id: String, label: String, unit: MeasureUnit, pieceG: Double?, aisle: Aisle, price: Double?, packs: List<Double>, keepsDays: Int, loose: Loose? = null, weighed: Boolean = false) =
            PurchaseProduct(id, label, unit, pieceG, aisle, price, packs.filter { it > 0 }.sorted(), keepsDays, loose, weighed)

        /** Colonne vrac : `[poids d'une pièce, baisse du filet]`, vide sinon (FR-2724). */
        fun loose(cells: List<Double>) = cells.takeIf { it.size == 2 && it[0] > 0 && it[1] >= 0 && it[1] < 1 }?.let { Loose(it[0], it[1]) }
    }
}

/** Aliment rattaché à son produit : `edibleYield` g mangés par g acheté. */
data class PurchaseLink(val product: PurchaseProduct, val edibleYield: Double)

/** Morceau de viande d'un produit (spec 027). */
data class Cut(val animal: String, val form: String, val yield: Double, val prep: List<String>, val proteinG: Double, val fatG: Double)

/** Achat malin (spec 027). */
data class SmartBuy(
    val original: PurchaseProduct,
    val product: PurchaseProduct,
    val productId: String,
    val yield: Double,
    val prep: List<String>,
    val freeze: Boolean,
    /** Jours où l'équivalent se garde frais une fois entamé, avant congélation (FR-2723). */
    val freshDays: Int,
    val originalPerKg: Double,
    val perKg: Double,
) {
    companion object {
        const val PROTEIN_TOLERANCE = 0.15
        const val EXTRA_FAT_G = 5.0
        const val MIN_SAVING = 0.3
    }
}

/** Prix France par code Ciqual (portage de `PriceCatalog.swift`), lus dans `prices.json`. */
class PriceCatalog(
    private val prices: Map<Int, FoodPrice>,
    private val groupMedians: Map<Int, Double> = emptyMap(),
    private val links: Map<Int, PurchaseLink> = emptyMap(),
    val cuts: Map<String, Cut> = emptyMap(),
) {
    private val aisleMedians: Map<Aisle, Double>
    private val productsByName: Map<String, PurchaseProduct>
    val productsById: Map<String, PurchaseProduct>
    private val productWords: List<Pair<List<String>, PurchaseProduct>>
    private val smartBuys: Map<String, SmartBuy>

    init {
        val unique = LinkedHashMap<String, PurchaseProduct>()
        // Produits toujours préparés avant d'être mangés (gluten → seitan) : prix au kg acheté, pas au kg mangé.
        for (link in links.values) if (link.edibleYield <= 1) unique.putIfAbsent(link.product.id, link.product)
        val byAisle = HashMap<Aisle, MutableList<Double>>()
        for (product in unique.values) if (product.unit != MeasureUnit.PIECE) product.price?.let { byAisle.getOrPut(product.aisle) { mutableListOf() } += it }
        aisleMedians = byAisle.mapValues { (_, list) -> list.sorted()[list.size / 2] }
        val byName = HashMap<String, PurchaseProduct>()
        val byId = HashMap<String, PurchaseProduct>()
        for ((_, link) in links.toSortedMap()) {
            val product = link.product
            byName[TextNormalizer.singular(product.label)] = product
            byName[TextNormalizer.singular(product.id)] = product
            byId[product.id] = product
        }
        productsByName = byName
        productsById = byId
        productWords = byId.values.map { TextNormalizer.words(it.id) to it }.sortedBy { it.second.id }
        smartBuys = computeSmartBuys(byId, cuts)
    }

    fun product(id: String) = productsById[id]

    /** Produit rattaché à un code Ciqual, sans repli par nom (spec 033, `RigidStarch`). */
    internal fun link(code: Int): PurchaseLink? = links[code]

    /** Codes Ciqual rattachés à un produit et leur part comestible, par code croissant. */
    internal fun links(productId: String): List<Pair<Int, Double>> =
        links.filterValues { it.product.id == productId }.toSortedMap().map { (code, link) -> code to link.edibleYield }
    fun smartBuy(productId: String) = smartBuys[productId]

    /** Tous les achats malins possibles, par identifiant du produit d'origine. */
    val allSmartBuys: Map<String, SmartBuy> get() = smartBuys
    fun price(code: Int) = prices[code]

    private fun computeSmartBuys(products: Map<String, PurchaseProduct>, cuts: Map<String, Cut>): Map<String, SmartBuy> {
        val result = HashMap<String, SmartBuy>()
        for ((id, cut) in cuts) {
            val original = products[id] ?: continue
            val price = original.price ?: continue
            if (original.unit != MeasureUnit.G) continue
            val originalPerKg = price / cut.yield
            val best = cuts.mapNotNull { (otherId, other) ->
                if (otherId == id || other.animal != cut.animal || other.form != cut.form) return@mapNotNull null
                val product = products[otherId] ?: return@mapNotNull null
                val otherPrice = product.price ?: return@mapNotNull null
                if (product.unit != MeasureUnit.G || abs(other.proteinG - cut.proteinG) > cut.proteinG * SmartBuy.PROTEIN_TOLERANCE ||
                    other.fatG > cut.fatG + SmartBuy.EXTRA_FAT_G
                ) return@mapNotNull null
                val perKg = otherPrice / other.yield
                if (perKg <= originalPerKg * (1 - SmartBuy.MIN_SAVING)) otherId to perKg else null
            }.minWithOrNull(compareBy<Pair<String, Double>> { it.second }.thenBy { it.first }) ?: continue
            val target = products[best.first] ?: continue
            val bestCut = cuts[best.first] ?: continue
            result[id] = SmartBuy(
                original = original,
                product = PurchaseProduct(id, target.label, target.unit, target.pieceG, target.aisle, target.price, target.packs,
                    if (target.perishable) ShelfLife.FROZEN_DAYS else target.keepsDays, weighed = target.weighed),
                productId = best.first, yield = bestCut.yield / cut.yield, prep = bestCut.prep, freeze = target.perishable, freshDays = target.keepsDays,
                originalPerKg = BudgetMath.cents(originalPerKg), perKg = BudgetMath.cents(best.second),
            )
        }
        return result
    }

    /** Aliment Ciqual « tel qu'acheté » d'un produit (part mangée ≤ 1 la plus haute). */
    /** Produit toujours préparé avant d'être mangé (gluten → seitan maison, spec 027) : l'aliment préparé. */
    fun purchasedFood(productId: String): Pair<Int, Double>? {
        val all = links.entries.filter { it.value.product.id == productId }
        val raw = all.filter { it.value.edibleYield <= 1 }
            .maxWithOrNull(compareBy<Map.Entry<Int, PurchaseLink>> { it.value.edibleYield }.thenBy { -it.key })
        return (raw ?: all.minWithOrNull(compareBy<Map.Entry<Int, PurchaseLink>> { it.value.edibleYield }.thenBy { it.key }))
            ?.let { it.key to it.value.edibleYield }
    }

    /** Produit acheté : par code Ciqual, sinon par nom exact, sinon par mots (spec 020). */
    fun purchase(ingredient: IngredientDTO): PurchaseLink? {
        ingredient.foodCode?.let { links[it] }?.let { return it }
        val product = productsByName[TextNormalizer.singular(ingredient.name)] ?: productMatching(ingredient.name)
        return product?.let { PurchaseLink(it, 1.0) }
    }

    /** Produit dont tous les mots de l'identifiant figurent dans le nom : le plus précis, puis le premier nommé. */
    internal fun productMatching(name: String): PurchaseProduct? {
        val words = TextNormalizer.words(name)
        if (words.isEmpty() || words.any { it in COOKED_WORDS }) return null
        var best: Pair<Int, PurchaseProduct>? = null
        for ((entryWords, product) in productWords) {
            if (entryWords.isEmpty() || !entryWords.all(words::contains)) continue
            val position = words.indexOf(entryWords[0])
            if (position < 0) continue
            val score = entryWords.size * 100 - position
            if (best == null || score > best.first) best = score to product
        }
        return best?.second
    }

    /** Prix unitaire dans l'unité de l'ingrédient (€/kg, €/L ou €/pièce), sinon médiane du groupe ou du rayon. */
    fun unitPrice(ingredient: IngredientDTO, group: Int?): Double? {
        val unit = ingredient.measureUnit ?: return ingredient.unitPriceEur
        val perKg = ingredient.foodCode?.let { prices[it] }?.let { it.eurPerKg to it.eurPerEdibleKg }
            ?: fallbackPerKg(group, ingredient.aisle)?.let { it to it }
            ?: return ingredient.unitPriceEur
        return when (unit) {
            MeasureUnit.G, MeasureUnit.ML -> BudgetMath.cents(perKg.second)
            MeasureUnit.PIECE -> {
                val pieceG = ingredient.pieceG
                if (pieceG == null || pieceG <= 0) ingredient.unitPriceEur else BudgetMath.cents(perKg.first * pieceG / 1000)
            }
        }
    }

    internal fun fallbackPerKg(group: Int?, aisle: Aisle) = group?.let { groupMedians[it] } ?: aisleMedians[aisle]

    companion object {
        val COOKED_WORDS = setOf("cuit", "cuite", "bouilli", "bouillie", "vapeur", "roti", "rotie", "grille", "grillee", "frit", "poche", "pochee")

        val shared: PriceCatalog by lazy {
            PriceCatalog::class.java.getResourceAsStream("/prices.json")?.bufferedReader()?.readText()?.let(::parse) ?: PriceCatalog(emptyMap())
        }

        private fun JsonElement.number() = (this as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull
        private fun JsonElement.text() = (this as? JsonPrimitive)?.takeIf { it.isString }?.content
        private fun JsonElement.numbers() = (this as? JsonArray)?.mapNotNull { it.number() } ?: emptyList()

        fun parse(json: String): PriceCatalog {
            val file = Json.parseToJsonElement(json).jsonObject
            val products = HashMap<String, PurchaseProduct>()
            file["products"]?.jsonObject?.forEach { (id, value) ->
                val row = value.jsonArray
                if (row.size < 4) return@forEach
                val label = row[0].text() ?: return@forEach
                val unit = row[1].text()?.let(MeasureUnit::of) ?: return@forEach
                val pieceG = row[2].number()?.takeIf { it > 0 }
                if (unit == MeasureUnit.PIECE && pieceG == null) return@forEach
                val aisle = row[3].text()?.let(Aisle::of) ?: Aisle.AUTRE
                fun cell(i: Int) = row.getOrNull(i) ?: JsonNull
                products[id] = PurchaseProduct.of(id, label, unit, pieceG, aisle, cell(4).number(), cell(5).numbers(),
                    cell(6).number()?.toInt() ?: ShelfLife.PANTRY_DAYS, PurchaseProduct.loose(cell(7).numbers()), cell(8).number() == 1.0)
            }
            val prices = HashMap<Int, FoodPrice>()
            val links = HashMap<Int, PurchaseLink>()
            file["foods"]?.jsonObject?.forEach { (key, value) ->
                val code = key.toIntOrNull() ?: return@forEach
                val row = value.jsonArray
                val yield = if (row.size > 1) row[1].number() ?: 1.0 else 1.0
                row.firstOrNull()?.number()?.let { prices[code] = FoodPrice(it, yield) }
                if (row.size > 2) row[2].text()?.let(products::get)?.let { if (yield > 0) links[code] = PurchaseLink(it, yield) }
            }
            val medians = HashMap<Int, Double>()
            file["groups"]?.jsonObject?.forEach { (key, value) ->
                val group = key.toIntOrNull() ?: return@forEach
                val row = value.numbers()
                if (row.size < 2 || row.first() > row.last()) return@forEach
                medians[group] = if (row.size >= 3) row[1] else (row.first() + row.last()) / 2
            }
            val cuts = HashMap<String, Cut>()
            file["cuts"]?.jsonObject?.forEach { (id, value) ->
                val row = value.jsonArray
                if (row.size < 6) return@forEach
                val animal = row[0].text() ?: return@forEach
                val form = row[1].text() ?: return@forEach
                val yield = row[2].number() ?: return@forEach
                if (yield <= 0 || yield > 1) return@forEach
                val protein = row[4].number() ?: return@forEach
                val fat = row[5].number() ?: return@forEach
                val prep = (row[3].text() ?: "").split(',').filter { it.isNotEmpty() }
                cuts[id] = Cut(animal, form, yield, prep, protein, fat)
            }
            return PriceCatalog(prices, medians, links, cuts)
        }
    }
}
