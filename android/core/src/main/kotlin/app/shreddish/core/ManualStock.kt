package app.shreddish.core

import kotlinx.serialization.Serializable

/**
 * Article ajouté à la main dans « Gérer mon stock » (spec 027, FR-2725, portage de `ManualStock.swift`) : produit du
 * catalogue, quantité achetée (g, ml ou pièces) exacte ou estimée, jour d'ajout (numéro de jour). Réglage de l'appareil.
 */
@Serializable
data class ManualStockItem(
    val id: String, val productId: String, val quantity: Double, val addedDay: Int, val estimated: Boolean,
    /** Version surgelée d'un produit frais : rayon surgelés, 8 mois de conservation ; absent (avant l'option) : frais. */
    val frozen: Boolean = false,
)

/** Stock tenu à la main (FR-2725) : articles ajoutés, stock calculé déclaré épuisé. Règles pures, stockage dans l'app. */
object ManualStock {
    /** Produit frais vendu aussi surgelé (légumes, viande, poisson…) : ni produit déjà surgelé, ni produit à la pièce. */
    fun canFreeze(product: PurchaseProduct): Boolean = product.aisle != Aisle.SURGELES && product.unit != MeasureUnit.PIECE

    /** Nom d'un article surgelé : le mot « surgelé » le range sur la ligne surgelée des courses (`AisleClassifier`). */
    fun frozenName(label: String) = "$label · surgelé"

    /** Viande à la coupe congelée à la maison (FR-2726) : « congelé » dit à l'IA de la décongeler, la ligne de courses reste celle du frais. */
    fun homeFrozenName(label: String) = "$label · congelé"

    /** Nom montré dans « Gérer mon stock » : sous la carte Surgelés, sans le mot « surgelé » (déjà dit par le rayon). */
    fun shelfName(name: String, aisle: Aisle): String {
        if (aisle != Aisle.SURGELES) return name
        val trimmed = FROZEN_WORD.replace(name, "").trim()
        if (trimmed.isEmpty()) return name
        return trimmed.substring(0, 1).uppercase() + trimmed.substring(1)
    }

    private val FROZEN_WORD = Regex("""\s*(·\s*)?(?<!\p{L})(surgel|congel)(é|e)e?s?(?!\p{L})""", RegexOption.IGNORE_CASE)

    /** Article en stock reporté : quantité mangeable et code Ciqual comme les restes, pour retomber sur la même ligne. */
    fun stockItem(item: ManualStockItem, prices: PriceCatalog = PriceCatalog.shared): StockItem? {
        val product = prices.product(item.productId) ?: return null
        if (item.quantity <= 0) return null
        val (code, edibleYield) = prices.purchasedFood(product.id) ?: return null
        val quantity = if (product.unit == MeasureUnit.PIECE) item.quantity else (item.quantity * edibleYield).roundedSwift()
        val frozen = item.frozen && canFreeze(product)
        val name = if (!frozen) product.label else if (product.weighed) homeFrozenName(product.label) else frozenName(product.label)
        val ingredient = IngredientDTO(
            name, quantity, product.unit.raw,
            if (frozen && !product.weighed) Aisle.SURGELES else product.aisle, 0.0, pieceG = product.pieceG, foodCode = code,
        )
        return StockItem(ingredient, item.addedDay, item.id, frozen = frozen && product.weighed)
    }

    /**
     * Jour d'entrée d'un article saisi dans la page du stock d'un planning commençant `planStart` (null : semaine qui
     * commence aujourd'hui). Ajout : aujourd'hui. Correction : la quantité saisie est celle montrée, au début de ce planning ;
     * l'article y entre (au plus tôt aujourd'hui), sans repasser par les repas d'avant, qui retireraient une seconde fois ce
     * qui a déjà été mangé.
     */
    fun entryDay(today: Int, planStart: Int?, correcting: Boolean): Int = if (correcting) maxOf(today, planStart ?: today) else today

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
