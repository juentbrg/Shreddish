package app.shreddish.core

/**
 * Œufs entiers (spec 033, FR-3311 ; portage de `WholeEgg.swift`) : ajustés à l'œuf près, un au moins. Blanc d'œuf
 * (levier protéines), jaune, œuf en poudre, œufs au lait, œufs de caille et de poisson : hors champ.
 */
object WholeEgg {
    /** Poids d'un œuf écrit en g (produit `oeuf` : pièce de 60 g). */
    const val EGG_G = 60.0
    private const val PRODUCT = "oeuf"
    private val EXCLUDED = listOf("blanc", "jaune", "poudre", "lait", "caille", "lompe", "lump", "cabillaud", "truite", "saumon")

    /** Œuf entier : produit `oeuf` par le code Ciqual, sinon nom (Ciqual, à défaut celui de l'IA) commençant par « œuf ». */
    fun isWholeEgg(ingredient: IngredientDTO, catalog: PriceCatalog = PriceCatalog.shared): Boolean {
        if (ingredient.foodCode?.let { catalog.link(it) }?.product?.id == PRODUCT) return true
        val name = RigidStarch.name(ingredient)
        if (TextNormalizer.words(name).firstOrNull() != "oeuf") return false
        return !RigidStarch.excluded(name, EXCLUDED)
    }

    /** Nombre d'œufs de la ligne (pièces, ou g divisés par `EGG_G`) ; null si ce n'est pas un œuf entier. */
    fun count(ingredient: IngredientDTO): Double? {
        if (!isWholeEgg(ingredient)) return null
        val unit = ingredient.measureUnit ?: return null
        return if (unit == MeasureUnit.PIECE) ingredient.quantity else ingredient.quantity / EGG_G
    }

    /** Œufs multipliés par `factor`, ramenés à l'œuf entier le plus proche (un au moins) ; prix recalculé. */
    fun placed(ingredient: IngredientDTO, factor: Double): IngredientDTO {
        val count = count(ingredient) ?: return ingredient
        val eggs = maxOf(1.0, (count * factor).roundedSwift())
        val quantity = if (ingredient.measureUnit == MeasureUnit.PIECE) eggs else eggs * EGG_G
        return Pricing.withUnitPrice(ingredient.copy(quantity = quantity))
    }
}
