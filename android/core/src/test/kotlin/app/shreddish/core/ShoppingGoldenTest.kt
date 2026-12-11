package app.shreddish.core

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals

/** Liste de courses identique à Swift (`shared/golden/shopping.json`). */
class ShoppingGoldenTest {
    private fun JsonElement.str() = jsonPrimitive.content
    private fun JsonObject.d(k: String) = this[k]?.jsonPrimitive?.doubleOrNull

    private fun ingredient(o: JsonObject) = IngredientDTO(
        o["name"]!!.str(), o.d("quantity")!!, o["unit"]!!.str(), Aisle.of(o["aisle"]!!.str())!!, o.d("cost_eur")!!,
        o.d("unit_price_eur"), o.d("piece_g"), o["food_code"]?.jsonPrimitive?.intOrNull,
    )

    private fun c(a: Double, b: Double) = abs(a - b) < 1e-9

    private fun lines(actual: List<ShoppingLine>, expected: List<JsonElement>, label: String): List<String> {
        val failures = mutableListOf<String>()
        if (actual.map { it.key } != expected.map { it.jsonObject["key"]!!.str() }) {
            failures += "$label ordre :\n${actual.map { it.key }}\n≠ ${expected.map { it.jsonObject["key"]!!.str() }}"
        }
        val byKey = actual.associateBy { it.key }
        for (e in expected) {
            val o = e.jsonObject
            val a = byKey[o["key"]!!.str()]
            if (a == null) { failures += "$label absent ${o["key"]}"; continue }
            if (a.name != o["name"]!!.str() || a.unit.raw != o["unit"]!!.str() || a.aisle.raw != o["aisle"]!!.str() ||
                !c(a.totalQuantity, o.d("total")!!) || !c(a.costEur, o.d("cost_eur")!!) || !c(a.fromPantry, o.d("from_pantry")!!)
            ) failures += "$label ligne $a ≠ $o"
        }
        return failures
    }

    @Test
    fun shopping() {
        val failures = mutableListOf<String>()
        Shared.json("golden/shopping.json")["weeks"]!!.jsonArray.forEachIndexed { index, item ->
            val w = item.jsonObject
            val ingredients = w["ingredients"]!!.jsonArray.map { ingredient(it.jsonObject) }
            val owned = w["owned"]!!.jsonArray.map { it.str() }
            val first = ShoppingListBuilder.build(ingredients, owned)
            failures += lines(first, w["first"]!!.jsonArray, "semaine $index première liste")
            val pantry = ShoppingListBuilder.leftovers(first).take(4)
            val expectedPantry = w["pantry"]!!.jsonArray.map { ingredient(it.jsonObject) }
            if (pantry.size != expectedPantry.size || pantry.zip(expectedPantry).any { (a, b) ->
                    a.name != b.name || !c(a.quantity, b.quantity) || a.unit != b.unit || a.foodCode != b.foodCode || a.pieceG != b.pieceG
                }) failures += "semaine $index restes $pantry ≠ $expectedPantry"
            val accepted = w["accepted"]!!.jsonArray.map { it.str() }.toSet()
            val built = ShoppingListBuilder.build(ingredients, owned, expectedPantry, accepted = accepted)
            failures += lines(built, w["lines"]!!.jsonArray, "semaine $index")
            val packings = w["packings"]!!.jsonArray
            if (built.size != packings.size) failures += "semaine $index : ${built.size} lignes ≠ ${packings.size} paquets attendus"
            built.zip(packings).forEach { (line, e) ->
                val o = e.jsonObject
                val p = ShoppingListBuilder.packing(line.key, line.totalQuantity, line.unit, accepted = accepted)
                val packs = o["packs"]!!.jsonArray.map { it.jsonArray[0].jsonPrimitive.double to it.jsonArray[1].jsonPrimitive.int }
                if (p.packs.map { it.size to it.count } != packs || !c(p.bought, o.d("bought")!!) || !c(p.leftover, o.d("leftover")!!) ||
                    p.perishable != o["perishable"]!!.jsonPrimitive.boolean || !c(p.leftoverValue, o.d("leftover_value")!!) ||
                    p.loosePieces != o["loose_pieces"]?.jsonPrimitive?.intOrNull ||
                    (p.costEur == null) != (o.d("cost") == null) || (p.costEur != null && !c(p.costEur!!, o.d("cost")!!))
                ) failures += "semaine $index paquets ${line.key} : $p ≠ $o"
            }
            val stock = ShoppingListBuilder.stockAfter(
                built, built.filterIndexed { i, _ -> i % 2 == 0 }, expectedPantry.map { StockItem(it, 93) }, expectedPantry.take(1), 100, accepted = accepted,
            )
            val expectedStock = w["stock_after"]!!.jsonArray.map { it.jsonObject }
            if (stock.size != expectedStock.size || stock.zip(expectedStock).any { (a, o) ->
                    val b = ingredient(o["ingredient"]!!.jsonObject)
                    a.ingredient.name != b.name || !c(a.ingredient.quantity, b.quantity) || a.ingredient.unit != b.unit ||
                        a.ingredient.foodCode != b.foodCode || a.boughtDay != o["bought_day"]!!.jsonPrimitive.int
                }) failures += "semaine $index stock suivant $stock ≠ $expectedStock"
            val usable = listOf(106, 113, 130).map { last -> ShoppingListBuilder.usable(stock, last, accepted = accepted).map { it.ingredient.name } }
            val expectedUsable = w["usable"]!!.jsonArray.map { l -> l.jsonArray.map { it.str() } }
            if (usable != expectedUsable) failures += "semaine $index stock bon $usable ≠ $expectedUsable"
            val keeps = built.map { ShoppingListBuilder.packing(it.key, it.totalQuantity, it.unit, accepted = accepted).keepsDays }
            if (keeps != w["keeps"]!!.jsonArray.map { it.jsonPrimitive.int }) failures += "semaine $index conservation $keeps"
            val s = ShoppingListBuilder.summary(built)
            val e = w["summary"]!!.jsonObject
            if (!c(s.checkoutEur, e.d("checkout")!!) || !c(s.keptEur, e.d("kept")!!) || !c(s.wastedEur, e.d("wasted")!!)) {
                failures += "semaine $index ticket $s ≠ $e"
            }
        }
        assertEquals(emptyList(), failures.take(6), "${failures.size} écarts")
    }
}
