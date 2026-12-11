package app.shreddish.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Conservation par produit (spec 027, FR-2723), mêmes contrôles que `ShoppingCarryOverTests.catalogKeepDays` en Swift. */
class ShelfLifeTest {
    @Test fun catalogKeepDays() {
        val prices = PriceCatalog.shared
        assertEquals(1, prices.product("poulet filet")?.keepsDays)
        assertEquals(2, prices.product("porc filet")?.keepsDays)
        assertEquals(365, prices.product("riz blanc")?.keepsDays)
        assertEquals(240, prices.product("legumes surgeles")?.keepsDays)
        val chicken = prices.smartBuy("poulet filet")!!
        assertEquals(1, chicken.freshDays)
        assertEquals(ShelfLife.FROZEN_DAYS, chicken.product.keepsDays)
    }

    /** FR-2724 : un oignon en vrac, pas un filet de 1 kg ; une grosse quantité revient moins cher en filet (comme en Swift). */
    @Test fun onionsAreBoughtLooseUnlessTheNetIsCheaper() {
        val onion = PriceCatalog.shared.product("oignon")!!
        val loose = onion.loose!!
        val price = onion.price!!
        val one = ShoppingListBuilder.packing("oignon|g", 120.0, MeasureUnit.G)
        assertEquals(1, one.loosePieces)
        assertTrue(one.packs.isEmpty())
        assertEquals(0.0, one.leftover)
        assertEquals(price * loose.pieceG / 1000, one.costEur!!, 1e-9)
        val many = ShoppingListBuilder.packing("oignon|g", 900.0, MeasureUnit.G)
        assertEquals(null, many.loosePieces)
        assertEquals(listOf(PackCount(1000.0, 1)), many.packs)
        assertEquals(price * (1 - loose.packDiscount), many.costEur!!, 1e-9)
    }

    /** FR-2725 : article ajouté entré une fois, au plus ancien planning qui finit après son ajout (comme en Swift). */
    @Test fun manualStockEntersOnce() {
        val ends = listOf(20, 13, 6)
        assertEquals(2, ManualStock.entryIndex(1, ends))
        assertEquals(2, ManualStock.entryIndex(6, ends))
        assertEquals(1, ManualStock.entryIndex(10, ends))
        assertEquals(0, ManualStock.entryIndex(15, ends))
        assertEquals(null, ManualStock.entryIndex(25, ends))
        val rice = ManualStock.stockItem(ManualStockItem("a", "riz blanc", 500.0, 100, false))!!
        assertEquals("riz blanc|g", ShoppingListBuilder.lineKey(rice.ingredient))
        assertEquals("a", rice.manualId)
        val removed = ManualStock.withoutRemoved(listOf(rice, rice.copy(manualId = null), rice.copy(manualId = null, boughtDay = 120)), mapOf("riz blanc|g" to 110))
        assertEquals(listOf("a", null), removed.map { it.manualId })
        assertEquals(120, removed.last().boughtDay)
    }

    /** Haricots verts ajoutés surgelés : ligne surgelée, 8 mois ; frais : vie courte ; enregistré avant l'option : frais. */
    @Test fun frozenManualStockLandsOnTheFrozenLine() {
        val frozen = ManualStock.stockItem(ManualStockItem("f", "haricots verts", 750.0, 0, false, frozen = true))!!
        assertEquals("haricots verts" to true, ShoppingListBuilder.productOfKey(ShoppingListBuilder.lineKey(frozen.ingredient)!!))
        assertEquals(ShelfLife.FROZEN_DAYS, ShoppingListBuilder.keepsDays(frozen))
        assertEquals("Haricots verts", ManualStock.shelfName(frozen.ingredient.name, frozen.ingredient.aisle))
        assertEquals("Épinards hachés", ManualStock.shelfName("Épinards surgelés hachés", Aisle.SURGELES))
        assertEquals("Mélange de légumes", ManualStock.shelfName("Mélange de légumes surgelés", Aisle.SURGELES))
        assertEquals("Surgelé", ManualStock.shelfName("Surgelé", Aisle.SURGELES))
        assertEquals("Haricots verts · surgelé", ManualStock.shelfName("Haricots verts · surgelé", Aisle.FRUITS_LEGUMES))
        val fresh = ManualStock.stockItem(ManualStockItem("g", "haricots verts", 750.0, 0, false))!!
        assertEquals("haricots verts" to false, ShoppingListBuilder.productOfKey(ShoppingListBuilder.lineKey(fresh.ingredient)!!))
        assertTrue(ShoppingListBuilder.keepsDays(fresh)!! < ShelfLife.CARRY_DAYS)
        val legacy = kotlinx.serialization.json.Json.decodeFromString<List<ManualStockItem>>("""[{"id":"x","productId":"riz","quantity":500,"addedDay":3,"estimated":true}]""")
        assertFalse(legacy.first().frozen)
    }

    /** Viande à la coupe congelée à la maison (FR-2726) : ligne du frais, stock déduit, reste acheté au poids, 8 mois. */
    @Test fun homeFrozenMeatStaysOnTheFreshLineBoughtByWeight() {
        val stock = ManualStock.stockItem(ManualStockItem("p", "poulet filet", 400.0, 0, false, frozen = true))!!
        assertTrue(stock.frozen)
        assertEquals("Filet de poulet · congelé", stock.ingredient.name)
        assertEquals(Aisle.VIANDE_POISSON, stock.ingredient.aisle)
        assertEquals(ShelfLife.FROZEN_DAYS, ShoppingListBuilder.keepsDays(stock))
        fun chicken(name: String, grams: Double) = IngredientDTO(name, grams, "g", Aisle.VIANDE_POISSON, 0.0)
        val lines = ShoppingListBuilder.build(
            listOf(chicken("Filet de poulet · surgelé", 300.0), chicken("Filet de poulet · congelé", 200.0), chicken("Filet de poulet", 350.0)),
            pantry = listOf(stock.ingredient),
        )
        val meat = lines.filter { it.key.startsWith("poulet filet") }
        assertEquals(1, meat.size)
        val line = meat.first()
        assertEquals("poulet filet|g", line.key)
        assertEquals(Aisle.VIANDE_POISSON, line.aisle)
        assertTrue(line.fromPantry > 0)
        val packing = ShoppingListBuilder.packing(line.key, line.totalQuantity, line.unit)
        assertTrue(packing.packs.isEmpty())
        assertEquals(line.totalQuantity, packing.bought)
        assertTrue(lines.none { it.aisle == Aisle.SURGELES })
        listOf("poulet entier", "boeuf hache 5").forEach { assertTrue(ShoppingListBuilder.packing("$it|g", 300.0, MeasureUnit.G).packs.isNotEmpty(), it) }
        assertFalse(ManualStock.stockItem(ManualStockItem("h", "haricots verts", 750.0, 0, false, frozen = true))!!.frozen)
    }

    @Test fun usableUntilLastDay() {
        assertTrue(ShelfLife.usable(13, 100, 113))
        assertFalse(ShelfLife.usable(12, 100, 113))
    }
}
