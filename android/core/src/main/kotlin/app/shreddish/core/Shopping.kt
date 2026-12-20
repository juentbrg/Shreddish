package app.shreddish.core

import java.text.Collator
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil

/** Ligne agrégée de la liste de courses (FR-015). */
data class ShoppingLine(
    val key: String,
    val name: String,
    val totalQuantity: Double,
    val unit: MeasureUnit,
    val aisle: Aisle,
    val costEur: Double,
    val fromPantry: Double = 0.0,
)

data class PackCount(val size: Double, val count: Int)

/** Achat d'une ligne : paquets entiers et reste (spec 013), formats mélangés (spec 020). */
data class Packing(
    val packs: List<PackCount> = emptyList(),
    val bought: Double,
    val leftover: Double,
    val perishable: Boolean,
    val leftoverValue: Double,
    /** Jours où le paquet entamé reste bon. */
    val keepsDays: Int = ShelfLife.PANTRY_DAYS,
    /** Pièces achetées en vrac (FR-2724) ; null en paquets ou au détail. */
    val loosePieces: Int? = null,
    /** Prix payé ; null si prix inconnu. */
    val costEur: Double? = null,
) {
    val packSize get() = packs.firstOrNull()?.size
    val packCount get() = packs.sumOf { it.count }
}

/** Ticket estimé de la semaine (spec 013). */
data class ShoppingSummary(val checkoutEur: Double, val keptEur: Double, val wastedEur: Double) {
    val weekCostEur get() = maxOf(0.0, checkoutEur - keptEur)
}

/**
 * Base d'une estimation de coût (spec 027) : le ticket, ou ce que l'on mange (ticket moins le stock gardé). Le budget se
 * compare toujours au ticket ; la semaine qui achète du stock reste « dans le plafond » si ce qui est mangé y tient (FR-2723).
 */
enum class BudgetBasis { CHECKOUT, EATEN }

/** Liste de courses (portage de `ShoppingListBuilder.swift`). `accepted` : achats malins du planning (spec 027, FR-2718). */
object ShoppingListBuilder {
    val FROZEN_PACKS = listOf(750.0, 1000.0)
    private const val FROZEN_SUFFIX = " surgele"

    /** Produit d'une clé de ligne, et s'il s'agit de sa version surgelée (« haricots verts surgele|g »). */
    fun productOfKey(key: String): Pair<String, Boolean> {
        val id = key.substringBefore("|")
        return if (id.endsWith(FROZEN_SUFFIX)) id.dropLast(FROZEN_SUFFIX.length) to true else id to false
    }
    private const val FROZEN_VEGETABLES_ID = "legumes surgeles"

    fun normalize(name: String) = TextNormalizer.singular(name)
    fun key(name: String, unit: MeasureUnit) = "${normalize(name)}|${unit.raw}"

    /** Tri des noms comme `localizedStandardCompare` : sans casse ni accents, nombres dans l'ordre naturel. */
    val nameOrder: Comparator<String> = run {
        val collator = Collator.getInstance(Locale.FRENCH).apply { strength = Collator.SECONDARY }
        val chunk = Regex("""\d+|\D+""")
        Comparator { a, b ->
            val x = chunk.findAll(a).map { it.value }.toList()
            val y = chunk.findAll(b).map { it.value }.toList()
            for (i in 0 until minOf(x.size, y.size)) {
                val p = x[i]; val q = y[i]
                val c = if (p[0].isDigit() && q[0].isDigit()) p.toBigInteger().compareTo(q.toBigInteger()) else collator.compare(p, q)
                if (c != 0) return@Comparator c
            }
            x.size.compareTo(y.size)
        }
    }

    fun buildFromDays(days: List<DayPlanDTO>, owned: List<String> = emptyList(), pantry: List<IngredientDTO> = emptyList(),
              prices: PriceCatalog = PriceCatalog.shared, accepted: Set<String> = emptySet()) =
        build(days.flatMap { d -> d.meals.flatMap { it.ingredients } }, owned, pantry, prices, accepted)

    fun build(
        ingredients: List<IngredientDTO>, owned: List<String> = emptyList(), pantry: List<IngredientDTO> = emptyList(),
        prices: PriceCatalog = PriceCatalog.shared, accepted: Set<String> = emptySet(),
    ): List<ShoppingLine> {
        val lines = HashMap<String, ShoppingLine>()
        val order = mutableListOf<String>()
        for (ingredient in ingredients) {
            if (AIOutputValidator.isOwnedSupplement(ingredient.name, owned)) continue
            val purchase = purchase(ingredient, prices, accepted) ?: continue
            val line = lines[purchase.key]
            if (line != null) {
                lines[purchase.key] = line.copy(
                    totalQuantity = line.totalQuantity + purchase.totalQuantity, costEur = line.costEur + purchase.costEur,
                    unit = if (purchase.unit == MeasureUnit.ML) MeasureUnit.ML else line.unit,
                )
            } else {
                order += purchase.key
                lines[purchase.key] = purchase
            }
        }
        for (item in pantry) {
            val stock = purchase(item, prices, accepted) ?: continue
            val line = lines[stock.key] ?: continue
            val used = minOf(line.totalQuantity, stock.totalQuantity)
            lines[stock.key] = line.copy(fromPantry = line.fromPantry + used, totalQuantity = line.totalQuantity - used)
        }
        return order.mapNotNull { lines[it] }.map { priced(it, prices, accepted) }
            .sortedWith(compareBy<ShoppingLine> { it.aisle.sortIndex }.thenComparator { a, b -> nameOrder.compare(a.name, b.name) })
    }

    /** Clé de la ligne de courses où tombe un ingrédient (stock déclaré épuisé, FR-2725) ; null pour une unité invalide. */
    fun lineKey(ingredient: IngredientDTO, prices: PriceCatalog = PriceCatalog.shared, accepted: Set<String> = emptySet()) = purchase(ingredient, prices, accepted)?.key

    internal fun purchase(ingredient: IngredientDTO, prices: PriceCatalog, accepted: Set<String> = emptySet()): ShoppingLine? {
        val unit = ingredient.measureUnit ?: return null
        val link = prices.purchase(ingredient)?.let { smartBought(it, prices, accepted) }
        val quantity = link?.let { purchasedQuantity(ingredient, it) }
        if (link != null && quantity != null) {
            val product = link.product
            val unitKey = if (product.unit == MeasureUnit.ML) MeasureUnit.G else product.unit
            // Viande à la coupe (FR-2726) : achetée fraîche au poids, même congelée en stock.
            if (product.aisle != Aisle.SURGELES && product.unit != MeasureUnit.PIECE && !product.weighed && AisleClassifier.inferred(ingredient.name) == Aisle.SURGELES) {
                return ShoppingLine("${product.id}$FROZEN_SUFFIX|${unitKey.raw}", displayName(ingredient.name), quantity, product.unit, Aisle.SURGELES, ingredient.costEur)
            }
            return ShoppingLine("${product.id}|${unitKey.raw}", product.label, quantity, product.unit, product.aisle, ingredient.costEur)
        }
        return ShoppingLine(
            key(ingredient.name, if (unit == MeasureUnit.ML) MeasureUnit.G else unit), displayName(ingredient.name), ingredient.quantity, unit,
            AisleClassifier.corrected(ingredient.name, ingredient.aisle), ingredient.costEur,
        )
    }

    private fun smartBought(link: PurchaseLink, prices: PriceCatalog, accepted: Set<String>): PurchaseLink {
        if (link.product.id !in accepted) return link
        val swap = prices.smartBuy(link.product.id) ?: return link
        return PurchaseLink(swap.product, link.edibleYield * swap.yield)
    }

    fun currentKey(name: String, unit: MeasureUnit, aisle: Aisle, prices: PriceCatalog = PriceCatalog.shared) =
        purchase(IngredientDTO(name, 100.0, unit.raw, aisle, 0.0), prices)?.key

    private fun purchasedQuantity(ingredient: IngredientDTO, link: PurchaseLink): Double? {
        val product = link.product
        if (product.unit == MeasureUnit.PIECE && ingredient.measureUnit == MeasureUnit.PIECE) return ingredient.quantity
        val grams = ingredient.grams ?: return null
        val bought = grams / link.edibleYield
        if (product.unit != MeasureUnit.PIECE) return bought
        return product.pieceG?.let { bought / it }
    }

    private fun priced(line: ShoppingLine, prices: PriceCatalog, accepted: Set<String>): ShoppingLine {
        val eaten = line.costEur
        val needed = line.totalQuantity + line.fromPantry
        val total = rounded(line.totalQuantity, line.unit)
        val packing = packing(line.key, total, line.unit, prices, accepted)
        val cost = packing.costEur
        val costEur = when {
            cost != null -> BudgetMath.cents(cost)
            needed > 0 -> BudgetMath.cents(eaten * packing.bought / needed)
            else -> 0.0
        }
        return line.copy(totalQuantity = total, fromPantry = rounded(line.fromPantry, line.unit), costEur = costEur)
    }

    private fun rounded(quantity: Double, unit: MeasureUnit): Double {
        if (quantity <= 0.005) return 0.0
        return if (unit == MeasureUnit.PIECE) maxOf(1.0, ceil(quantity - 0.15)) else quantity.roundedSwift()
    }

    /** Produit d'une ligne d'après sa clé, même unité d'achat ; surgelé : prix plafonné aux légumes surgelés. */
    fun product(key: String, prices: PriceCatalog, accepted: Set<String> = emptySet()): PurchaseProduct? {
        val parts = key.split("|")
        val id = parts.firstOrNull() ?: return null
        val frozen = id.endsWith(FROZEN_SUFFIX)
        val baseId = if (frozen) id.dropLast(FROZEN_SUFFIX.length) else id
        val swap = if (baseId in accepted) prices.smartBuy(baseId) else null
        val product = swap?.product ?: prices.product(baseId) ?: return null
        val unitKey = if (product.unit == MeasureUnit.ML) MeasureUnit.G else product.unit
        if (parts.size >= 2 && parts[1] != unitKey.raw) return null
        if (!frozen) return product
        var price = product.price
        val bag = prices.product(FROZEN_VEGETABLES_ID)?.price
        if (product.aisle == Aisle.FRUITS_LEGUMES && price != null && bag != null) price = minOf(price, bag)
        return PurchaseProduct(product.id, product.label, product.unit, product.pieceG, Aisle.SURGELES, price, product.packs, product.keepsDays, weighed = product.weighed)
    }

    fun packing(key: String, quantity: Double, unit: MeasureUnit, prices: PriceCatalog = PriceCatalog.shared, accepted: Set<String> = emptySet()): Packing {
        val product = product(key, prices, accepted)
        val frozen = key.split("|").firstOrNull()?.endsWith(FROZEN_SUFFIX) ?: false
        // Viande à la coupe (FR-2726) : au poids, sans reste.
        val sizes = if (frozen) FROZEN_PACKS else if (product?.weighed == true) emptyList() else product?.packs ?: emptyList()
        val keepsDays = if (frozen) ShelfLife.FROZEN_DAYS else product?.keepsDays ?: ShelfLife.PANTRY_DAYS
        val perishable = keepsDays < ShelfLife.CARRY_DAYS
        if (quantity <= 0 || sizes.isEmpty()) {
            return Packing(bought = quantity, leftover = 0.0, perishable = perishable, leftoverValue = 0.0, keepsDays = keepsDays, costEur = product?.cost(quantity))
        }
        val packs = combination(sizes, quantity)
        val bought = packs.fold(0.0) { acc, p -> acc + p.count.toDouble() * p.size }
        val packCost = product?.packCost(bought)
        val loose = product?.loose
        if (!frozen && loose != null) {
            // Vendu aussi en vrac (FR-2724) : pièces entières avec une marge si elles ne coûtent pas plus que le filet ;
            // le reste d'une pièce entamée se cuisine avec, ni stock ni perte.
            val pieces = maxOf(1, ceil(quantity / loose.pieceG - 0.15).toInt())
            val looseBought = pieces * loose.pieceG
            val looseCost = product.cost(looseBought)
            if (looseCost != null && looseCost <= (packCost ?: Double.POSITIVE_INFINITY) + 1e-9) {
                return Packing(bought = looseBought, leftover = 0.0, perishable = perishable, leftoverValue = 0.0, keepsDays = keepsDays, loosePieces = pieces, costEur = looseCost)
            }
        }
        val leftover = bought - quantity
        return Packing(packs, bought, leftover, perishable, product?.packCost(leftover) ?: 0.0, keepsDays, costEur = packCost)
    }

    /** Meilleure combinaison de formats couvrant `quantity` : moins acheté, puis moins de paquets, puis grands formats. */
    internal fun combination(sizes: List<Double>, quantity: Double): List<PackCount> {
        val s = sizes.filter { it > 0 }.toSet().sortedDescending()
        val smallest = s.lastOrNull() ?: return emptyList()
        var best: Pair<Double, List<Int>>? = null
        fun better(bought: Double, counts: List<Int>): Boolean {
            val b = best ?: return true
            if (abs(bought - b.first) > 1e-6) return bought < b.first
            val count = counts.sum(); val bestCount = b.second.sum()
            if (count != bestCount) return count < bestCount
            for (i in counts.indices) if (b.second[i] != counts[i]) return b.second[i] < counts[i]
            return false
        }
        fun search(index: Int, counts: List<Int>, total: Double) {
            if (total >= quantity - 1e-6) {
                val filled = counts + List(s.size - counts.size) { 0 }
                if (better(total, filled)) best = total to filled
                return
            }
            if (index >= s.size) return
            val maxCount = ceil((quantity - total) / s[index] - 1e-6).toInt()
            for (count in maxCount downTo 0) search(index + 1, counts + count, total + count.toDouble() * s[index])
        }
        search(0, emptyList(), 0.0)
        val counts = best?.second ?: listOf(ceil(quantity / smallest - 1e-6).toInt())
        return s.zip(counts).filter { it.second > 0 }.map { PackCount(it.first, it.second) }
    }

    /**
     * Lignes encore à acheter à côté des lignes cochées (spec 027, FR-2727). Une ligne cochée est un achat réel, gardé
     * tel quel ; une ligne recalculée de même clé ne garde que ce que ses paquets ne couvrent pas (repas ajouté ou
     * agrandi après l'achat), quantité arrondie et prix des paquets de ce complément.
     */
    fun remaining(lines: List<ShoppingLine>, bought: List<ShoppingLine>, prices: PriceCatalog = PriceCatalog.shared, accepted: Set<String> = emptySet()): List<ShoppingLine> {
        val covered = HashMap<String, Double>()
        for (line in bought) covered[line.key] = (covered[line.key] ?: 0.0) + packing(line.key, line.totalQuantity, line.unit, prices, accepted).bought
        return lines.mapNotNull { line ->
            // Ligne « Déjà chez toi » cochée (0) : couvre une ligne à 0, pas un besoin apparu ensuite.
            val cover = covered[line.key] ?: return@mapNotNull line
            val total = rounded(line.totalQuantity - cover, line.unit)
            if (total <= 0) return@mapNotNull null
            val cost = packing(line.key, total, line.unit, prices, accepted).costEur
            line.copy(totalQuantity = total, costEur = cost?.let(BudgetMath::cents) ?: BudgetMath.cents(line.costEur * total / line.totalQuantity))
        }
    }

    fun summary(lines: List<ShoppingLine>, prices: PriceCatalog = PriceCatalog.shared, accepted: Set<String> = emptySet()): ShoppingSummary {
        var checkout = 0.0; var kept = 0.0; var wasted = 0.0
        for (line in lines) {
            checkout += line.costEur
            val packing = packing(line.key, line.totalQuantity, line.unit, prices, accepted)
            if (packing.perishable) wasted += packing.leftoverValue else kept += packing.leftoverValue
        }
        return ShoppingSummary(checkout, kept, wasted)
    }

    /**
     * Repas sautés après l'achat (2026-12-20) : `used`, quantité de chaque article (clé d'achat) que demandent encore les
     * repas non sautés, `skipped`, celle que demandaient les repas sautés ; ce que la ligne prévoyait en plus des repas non
     * sautés reste aussi, au plus la part des repas sautés (article changé depuis l'achat, ex. achat malin : pas de stock
     * fantôme).
     */
    fun leftovers(
        lines: List<ShoppingLine>, prices: PriceCatalog = PriceCatalog.shared, accepted: Set<String> = emptySet(),
        used: Map<String, Double> = emptyMap(), skipped: Map<String, Double> = emptyMap(),
    ): List<IngredientDTO> = lines.mapNotNull { line ->
        val packing = packing(line.key, line.totalQuantity, line.unit, prices, accepted)
        val spared = minOf(maxOf(0.0, line.totalQuantity - (used[line.key] ?: 0.0)), skipped[line.key] ?: 0.0)
        val leftover = packing.leftover + spared
        if (leftover < (if (line.unit == MeasureUnit.PIECE) 1.0 else 10.0)) return@mapNotNull null
        val product = product(line.key, prices, accepted) ?: return@mapNotNull null
        val food = prices.purchasedFood(product.id) ?: return@mapNotNull null
        val quantity = if (line.unit == MeasureUnit.PIECE) leftover else (leftover * food.second).roundedSwift()
        IngredientDTO(line.name, quantity, line.unit.raw, product.aisle, 0.0, pieceG = product.pieceG, foodCode = food.first)
    }

    /**
     * Stock après un planning (spec 017 FR-1706, spec 027 FR-2722) : stock reporté pas encore utilisé, plus restes des
     * paquets achetés le jour `boughtDay` (`bought` : lignes cochées). `lines` : courses construites avec `declared + carried`
     * comme ingrédients à écouler ; les ingrédients déclarés sont utilisés en premier. Le tri selon la conservation se
     * fait à l'usage (`usable`). `lines` ne comptent que les repas non sautés ; `skipped` : courses des repas sautés. Ce
     * qu'une ligne achetée prévoyait pour des repas sautés reste en stock (2026-12-20, FR-2725).
     */
    fun stockAfter(
        lines: List<ShoppingLine>, bought: List<ShoppingLine>, carried: List<StockItem>, declared: List<IngredientDTO>, boughtDay: Int,
        prices: PriceCatalog = PriceCatalog.shared, accepted: Set<String> = emptySet(), skipped: List<ShoppingLine> = emptyList(),
    ): List<StockItem> {
        fun totals(lines: List<ShoppingLine>) = lines.groupingBy { it.key }.fold(0.0) { sum, line -> sum + line.totalQuantity }
        return left(lines, carried, declared, prices, accepted).filterNotNull() +
            leftovers(bought, prices, accepted, totals(lines), totals(skipped)).map { StockItem(it, boughtDay) }
    }

    /**
     * Stock reporté encore là après des repas, article par article dans l'ordre de `carried` (null : épuisé, moins de 10 g
     * ou d'une pièce). `lines` : courses de ces repas construites avec `declared + carried` comme ingrédients à écouler ; les
     * ingrédients déclarés sont utilisés en premier, le reste pris à chaque article au prorata.
     */
    fun left(
        lines: List<ShoppingLine>, carried: List<StockItem>, declared: List<IngredientDTO>,
        prices: PriceCatalog = PriceCatalog.shared, accepted: Set<String> = emptySet(),
    ): List<StockItem?> {
        fun totals(items: List<IngredientDTO>) = HashMap<String, Double>().also { sums ->
            for (item in items) purchase(item, prices, accepted)?.let { sums.merge(it.key, it.totalQuantity, Double::plus) }
        }
        val declaredTotals = totals(declared)
        val carriedTotals = totals(carried.map { it.ingredient })
        val used = HashMap<String, Double>().also { m -> lines.forEach { m.merge(it.key, it.fromPantry, Double::plus) } }
        return carried.map { stock ->
            val item = stock.ingredient
            val key = purchase(item, prices, accepted)?.key ?: return@map null
            val total = carriedTotals[key]?.takeIf { it > 0 } ?: return@map null
            val carriedUsed = minOf(total, maxOf(0.0, (used[key] ?: 0.0) - (declaredTotals[key] ?: 0.0)))
            val share = item.quantity * (total - carriedUsed) / total
            val piece = item.measureUnit == MeasureUnit.PIECE
            val left = stock.copy(ingredient = item.copy(quantity = if (piece) kotlin.math.floor(share) else share.roundedSwift()))
            if (left.ingredient.quantity >= (if (piece) 1.0 else 10.0)) left else null
        }
    }

    /** Stock encore bon jusqu'au jour `last` inclus, selon la conservation de son produit (FR-2723). */
    fun usable(stock: List<StockItem>, last: Int, prices: PriceCatalog = PriceCatalog.shared, accepted: Set<String> = emptySet()) =
        stock.filter { item -> keepsDays(item, prices, accepted)?.let { ShelfLife.usable(it, item.boughtDay, last) } ?: false }

    /** Jours où l'article du stock reste bon après son achat (FR-2723) ; null hors catalogue. */
    fun keepsDays(item: StockItem, prices: PriceCatalog = PriceCatalog.shared, accepted: Set<String> = emptySet()): Int? {
        if (item.frozen) return ShelfLife.FROZEN_DAYS
        val key = purchase(item.ingredient, prices, accepted)?.key ?: return null
        return packing(key, 0.0, item.ingredient.measureUnit ?: MeasureUnit.G, prices, accepted).keepsDays
    }

    private fun displayName(name: String): String {
        val trimmed = name.split(' ', '\t', '\n', ' ').filter { it.isNotEmpty() }.joinToString(" ")
        return trimmed.replaceFirstChar { it.uppercase() }
    }
}
