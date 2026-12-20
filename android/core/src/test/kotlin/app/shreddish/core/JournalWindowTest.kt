package app.shreddish.core

import kotlin.test.Test
import kotlin.test.assertTrue

/** Journal après coup (2026-12-20) : ligne achetée pour des repas sautés depuis, sa part reste en stock (comme iOS). */
class JournalWindowTest {
    private fun pasta(grams: Double) = IngredientDTO("Pâtes", grams, "g", Aisle.EPICERIE)

    @Test fun skippedMealsLeaveTheirPurchaseInStock() {
        val bought = ShoppingListBuilder.build(listOf(pasta(300.0))).first()
        fun stock(lines: List<ShoppingLine>) =
            ShoppingListBuilder.stockAfter(lines, listOf(bought), emptyList(), emptyList(), 0).sumOf { it.ingredient.quantity }
        val eaten = stock(listOf(bought))
        val half = stock(ShoppingListBuilder.build(listOf(pasta(150.0))))
        val skipped = stock(emptyList())
        assertTrue(eaten < half && half < skipped, "$eaten < $half < $skipped")
        assertTrue(skipped - eaten >= 290, "$skipped - $eaten")
    }
}
