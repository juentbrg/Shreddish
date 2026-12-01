package app.shreddish.core

/**
 * Ingrédient renvoyé par l'IA en une ligne (portage de `IngredientLine.swift`, spec 027) : « Riz basmati cru | 80 g »,
 * « Œuf | 2 piece (60 g) ». Rayon déduit par l'application.
 */
object IngredientLine {
    private val regex = Regex(
        """^\s*(.+?)\s*\|\s*([0-9]+(?:[.,][0-9]+)?)\s*(g|ml|pi[eè]ces?)\s*(?:\(\s*([0-9]+(?:[.,][0-9]+)?)\s*g\s*\))?\s*$""",
        RegexOption.IGNORE_CASE,
    )

    /** Ingrédient lu, coût 0 jusqu'au calcul par l'application ; null si la ligne ne suit pas le format. */
    fun parse(text: String, prices: PriceCatalog = PriceCatalog.shared): IngredientDTO? {
        val match = regex.find(text) ?: return null
        fun number(value: String?) = value?.takeIf { it.isNotEmpty() }?.replace(",", ".")?.toDoubleOrNull()
        val name = match.groupValues[1].trim().takeIf { it.isNotEmpty() } ?: return null
        val quantity = number(match.groupValues[2]) ?: return null
        val raw = match.groupValues[3].lowercase()
        val unit = if (raw.startsWith("pi")) MeasureUnit.PIECE.raw else raw
        val ingredient = IngredientDTO(name, quantity, unit, Aisle.AUTRE, 0.0, pieceG = if (unit == MeasureUnit.PIECE.raw) number(match.groupValues[4]) else null)
        return ingredient.copy(aisle = aisle(ingredient, prices))
    }

    /** Rayon : mot-clé certain, sinon produit du catalogue (par le nom, puis par l'aliment Ciqual reconnu), sinon « autre ». */
    private fun aisle(ingredient: IngredientDTO, prices: PriceCatalog): Aisle {
        (AisleClassifier.inferred(ingredient.name) ?: prices.purchase(ingredient)?.product?.aisle)?.let { return it }
        val food = (FoodMatcher.match(ingredient.name) as? FoodMatcher.Outcome.Confident)?.food ?: return Aisle.AUTRE
        return prices.purchase(ingredient.copy(foodCode = food.code))?.product?.aisle ?: Aisle.AUTRE
    }
}
