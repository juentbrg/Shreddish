package app.shreddish.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Stock montré (spec 027, FR-2728), calcul de `ShoppingStore.shownStock` : stock entrant moins ce qu'ont pris les repas
 * mangés (part mangée d'un repas mangé en partie) ; rien pour un repas prévu ou sauté. Même contrôle que
 * `ManualStockTests.shownStockDropsWithEatenMealsOnly` en Swift.
 */
class ShownStockTest {
    private val stock = StockItem(IngredientDTO("Pâtes", 1000.0, "g", Aisle.EPICERIE), 0, "manuel")

    /** Stock restant après les repas mangés dont les ingrédients sont `eaten`. */
    private fun shown(eaten: List<IngredientDTO>): StockItem? {
        val lines = ShoppingListBuilder.build(eaten, pantry = listOf(stock.ingredient))
        return ShoppingListBuilder.left(lines, listOf(stock), emptyList()).single()
    }

    private fun pasta(grams: Double) = IngredientDTO("Pâtes", grams, "g", Aisle.EPICERIE)

    @Test fun eatenMealsLowerTheStockUncheckedOnesGiveItBack() {
        // Aucun repas mangé (repas prévus, sautés ou décochés) : stock entrant.
        assertEquals(1000.0, shown(emptyList())!!.ingredient.quantity)
        val eaten = shown(listOf(pasta(200.0)))!!.ingredient.quantity
        assertTrue(eaten < 1000.0)
        // Mangé à moitié : la moitié de sa part.
        val half = shown(listOf(pasta(100.0)))!!.ingredient.quantity
        assertTrue(half > eaten && half < 1000.0)
        // Tout mangé : produit épuisé, retiré.
        assertNull(shown(listOf(pasta(1000.0))))
    }
}
