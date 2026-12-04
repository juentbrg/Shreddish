package app.shreddish.core

import kotlinx.serialization.Serializable

/**
 * Article ajouté à la main dans « Gérer mon stock » (spec 027, FR-2725, portage de `ManualStock.swift`) : produit du
 * catalogue, quantité achetée (g, ml ou pièces) exacte ou estimée, jour d'ajout (numéro de jour). Réglage de l'appareil.
 */
@Serializable
data class ManualStockItem(val id: String, val productId: String, val quantity: Double, val addedDay: Int, val estimated: Boolean)

/** Stock tenu à la main (FR-2725) : articles ajoutés, stock calculé déclaré épuisé. Règles pures, stockage dans l'app. */
object ManualStock {
    /** Article en stock reporté : quantité mangeable et code Ciqual comme les restes, pour retomber sur la même ligne. */
    fun stockItem(item: ManualStockItem, prices: PriceCatalog = PriceCatalog.shared): StockItem? {
        val product = prices.product(item.productId) ?: return null
        if (item.quantity <= 0) return null
        val (code, edibleYield) = prices.purchasedFood(product.id) ?: return null
        val quantity = if (product.unit == MeasureUnit.PIECE) item.quantity else (item.quantity * edibleYield).roundedSwift()
        val ingredient = IngredientDTO(product.label, quantity, product.unit.raw, product.aisle, 0.0, pieceG = product.pieceG, foodCode = code)
        return StockItem(ingredient, item.addedDay, item.id)
    }

    /**
     * Planning où entre un article ajouté le jour `addedDay` : `chainEndDays` = derniers jours des plannings suivis, du
     * planning visé (0) au plus ancien. Au plus ancien qui finit ce jour-là ou après ; null s'il est ajouté après le visé.
     */
    fun entryIndex(addedDay: Int, chainEndDays: List<Int>): Int? = chainEndDays.indices.lastOrNull { chainEndDays[it] >= addedDay }

    /** Articles ajoutés regroupés par planning d'entrée (indices de `chainEndDays`). */
    fun entries(items: List<ManualStockItem>, chainEndDays: List<Int>, prices: PriceCatalog = PriceCatalog.shared): Map<Int, List<StockItem>> {
        val result = mutableMapOf<Int, MutableList<StockItem>>()
        for (item in items) {
            val index = entryIndex(item.addedDay, chainEndDays) ?: continue
            val stock = stockItem(item, prices) ?: continue
            result.getOrPut(index) { mutableListOf() } += stock
        }
        return result
    }

    /** Stock calculé encore présent : hors produits déclarés épuisés après leur achat. Articles ajoutés gardés. */
    fun withoutRemoved(stock: List<StockItem>, removals: Map<String, Int>, prices: PriceCatalog = PriceCatalog.shared, accepted: Set<String> = emptySet()): List<StockItem> {
        if (removals.isEmpty()) return stock
        return stock.filter { item ->
            if (item.manualId != null) return@filter true
            val day = ShoppingListBuilder.lineKey(item.ingredient, prices, accepted)?.let(removals::get) ?: return@filter true
            item.boughtDay > day
        }
    }
}
