package app.shreddish.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Reconstruction des courses avec des lignes cochées (spec 027, FR-2727), mêmes contrôles que
 * `ShoppingListBuilderTests.remainingKeepsOnlyWhatBoughtPacksDoNotCover` et
 * `ShoppingCarryOverTests.checkedLinesSurviveEatenMealsUntilAutoValidation` en Swift.
 */
class ShoppingRebuildTest {
    private fun line(key: String, quantity: Double, cost: Double = 0.0) =
        ShoppingLine(key, key.substringBefore('|'), quantity, MeasureUnit.G, Aisle.EPICERIE, cost)

    @Test fun remainingKeepsOnlyWhatBoughtPacksDoNotCover() {
        val rice = line("riz blanc|g", 300.0, 1.89)
        // 450 g cochés : un paquet de 500 g, qui couvre encore 480 g.
        assertEquals(listOf(rice), ShoppingListBuilder.remaining(listOf(line("pates|g", 480.0), rice), listOf(line("pates|g", 450.0))))
        // Besoin passé à 700 g : 200 g de plus, un paquet de 500 g à acheter.
        val rest = ShoppingListBuilder.remaining(listOf(line("pates|g", 700.0)), listOf(line("pates|g", 450.0)))
        assertEquals(listOf(200.0), rest.map { it.totalQuantity })
        assertEquals(BudgetMath.cents(2.58 * 0.5), rest.first().costEur)
        // Repas mangés : plus rien à acheter, sans toucher aux achats.
        assertTrue(ShoppingListBuilder.remaining(emptyList(), listOf(line("pates|g", 450.0))).isEmpty())
        // Rien de coché : lignes telles quelles.
        assertEquals(listOf(line("pates|g", 700.0), rice), ShoppingListBuilder.remaining(listOf(line("pates|g", 700.0), rice), emptyList()))
        // « Déjà chez toi » coché : couvre la ligne à 0, pas un besoin apparu ensuite.
        assertTrue(ShoppingListBuilder.remaining(listOf(line("pates|g", 0.0)), listOf(line("pates|g", 0.0))).isEmpty())
        assertEquals(listOf(200.0), ShoppingListBuilder.remaining(listOf(line("pates|g", 200.0)), listOf(line("pates|g", 0.0))).map { it.totalQuantity })
    }

    /** Liste cochée sans être validée, tous les repas mangés : 5 restes reportés avant, 0 avec l'ancienne reconstruction. */
    @Test fun checkedLinesSurviveEatenMeals() {
        val checked = listOf("pates|g", "riz blanc|g", "semoule|g", "flocons avoine|g", "lentilles|g").map { line(it, 300.0) }
        fun carried(bought: List<ShoppingLine>) = ShoppingListBuilder.stockAfter(emptyList(), bought, emptyList(), emptyList(), 0).size
        assertEquals(5, carried(checked))
        // Repas tous mangés : plus aucune ligne recalculée.
        val fresh = emptyList<ShoppingLine>()
        // Ancienne reconstruction : coches gardées par clé sur les seules lignes recalculées, restes perdus.
        assertEquals(0, carried(fresh.filter { f -> checked.any { it.key == f.key } }))
        // FR-2727 : lignes cochées gardées telles qu'achetées, rien de plus à acheter, restes toujours reportés.
        assertTrue(ShoppingListBuilder.remaining(fresh, checked).isEmpty())
        assertEquals(5, carried(checked))
    }

    /** Correction depuis la page d'un planning : entre à son début (au plus tôt aujourd'hui) ; ajout : aujourd'hui. */
    @Test fun correctedStockEntersAtTheShownPlan() {
        assertEquals(17, ManualStock.entryDay(today = 10, planStart = 17, correcting = true))
        assertEquals(10, ManualStock.entryDay(today = 10, planStart = 7, correcting = true))
        assertEquals(10, ManualStock.entryDay(today = 10, planStart = null, correcting = true))
        assertEquals(10, ManualStock.entryDay(today = 10, planStart = 17, correcting = false))
        // Planning suivant visé (fin 23), en cours fini le 16 : la correction entre dans le visé, pas dans l'en-cours.
        assertEquals(0, ManualStock.entryIndex(ManualStock.entryDay(10, 17, true), listOf(23, 16, 9)))
    }
}
