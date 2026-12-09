package app.shreddish.core

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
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

/** Rapprochement Ciqual, prix et chaîne nutritionnelle identiques à Swift (`shared/golden`). */
class PipelineGoldenTest {
    private fun JsonElement.str() = jsonPrimitive.content
    private fun JsonObject.d(k: String) = this[k]?.jsonPrimitive?.doubleOrNull

    private fun outcome(o: FoodMatcher.Outcome): Pair<String, List<Int>> = when (o) {
        is FoodMatcher.Outcome.Confident -> "confident" to listOf(o.food.code)
        is FoodMatcher.Outcome.Ambiguous -> "ambiguous" to o.foods.map { it.code }
        FoodMatcher.Outcome.NotFound -> "not_found" to emptyList()
    }

    private fun round6(v: Double) = (v * 1_000_000).roundedSwift() / 1_000_000

    @Test
    fun matching() {
        val failures = mutableListOf<String>()
        for (item in Shared.json("golden/matching.json")["cases"]!!.jsonArray) {
            val c = item.jsonObject
            val name = c["input"]!!.str()
            val tokens = c["tokens"]!!.jsonArray.map { it.str() }
            if (FoodMatcher.tokens(name) != tokens) failures += "tokens($name) ${FoodMatcher.tokens(name)} ≠ $tokens"
            val o = c["outcome"]!!.jsonObject
            val expected = o["kind"]!!.str() to o["codes"]!!.jsonArray.map { it.jsonPrimitive.int }
            val actual = outcome(FoodMatcher.match(name))
            if (actual != expected) failures += "match($name) $actual ≠ $expected"
            val rank = c["rank"]!!.jsonArray.map { it.jsonArray[0].jsonPrimitive.int to it.jsonArray[1].jsonPrimitive.double }
            val mine = FoodMatcher.rank(name).take(5).map { it.first.code to round6(it.second) }
            if (mine != rank) failures += "rank($name) $mine ≠ $rank"
        }
        assertEquals(emptyList(), failures.take(15), "${failures.size} écarts")
    }

    @Test
    fun pricing() {
        val prices = PriceCatalog.shared
        val file = Shared.json("golden/pricing.json")
        val failures = mutableListOf<String>()
        fun link(l: PurchaseLink?) = l?.let { listOf(it.product.id, it.edibleYield.toString()) }
        fun expectedLink(e: JsonElement?) = e?.jsonArray?.let { listOf(it[0].str(), it[1].jsonPrimitive.double.toString()) }
        for (item in file["cases"]!!.jsonArray) {
            val c = item.jsonObject
            val name = c["input"]!!.str()
            val plain = IngredientDTO(name, 100.0, "g", Aisle.EPICERIE, 0.0)
            if (link(prices.purchase(plain)) != expectedLink(c["purchase"])) failures += "purchase($name) ${link(prices.purchase(plain))} ≠ ${c["purchase"]}"
            if (prices.unitPrice(plain, null) != c.d("unit_price_fallback")) failures += "fallback($name)"
            val code = c["food_code"]?.jsonPrimitive?.intOrNull ?: continue
            val group = FoodCatalog.shared.food(code)?.group
            val coded = plain.copy(foodCode = code)
            if (link(prices.purchase(coded)) != expectedLink(c["purchase_coded"])) failures += "purchase_coded($name)"
            if (prices.unitPrice(coded, group) != c.d("unit_price_g")) failures += "unit_g($name) ${prices.unitPrice(coded, group)} ≠ ${c.d("unit_price_g")}"
            val piece = coded.copy(unit = "piece", pieceG = 120.0)
            if (prices.unitPrice(piece, group) != c.d("unit_price_piece")) failures += "unit_piece($name)"
        }
        for (item in file["products"]!!.jsonArray) {
            val c = item.jsonObject
            val id = c["id"]!!.str()
            val food = prices.purchasedFood(id)?.let { listOf(it.first.toString(), it.second.toString()) }
            val want = c["purchased_food"]?.jsonArray?.let { listOf(it[0].jsonPrimitive.int.toString(), it[1].jsonPrimitive.double.toString()) }
            if (food != want) failures += "purchasedFood($id) $food ≠ $want"
            val smart = prices.smartBuy(id)
            val s = c["smart_buy"]?.jsonObject
            if ((smart == null) != (s == null) || (s != null && smart != null &&
                    (smart.productId != s["product_id"]!!.str() || abs(smart.yield - s.d("yield")!!) > 1e-12 ||
                        smart.perKg != s.d("per_kg") || smart.originalPerKg != s.d("original_per_kg") || smart.product.label != s["label"]!!.str()))
            ) failures += "smartBuy($id) $smart ≠ $s"
        }
        assertEquals(emptyList(), failures.take(15), "${failures.size} écarts")
    }

    private fun ingredient(o: JsonObject) = IngredientDTO(
        name = o["name"]!!.str(), quantity = o.d("quantity")!!, unit = o["unit"]!!.str(), aisle = Aisle.of(o["aisle"]!!.str())!!,
        costEur = o.d("cost_eur")!!, unitPriceEur = o.d("unit_price_eur"), pieceG = o.d("piece_g"),
        foodCode = o["food_code"]?.jsonPrimitive?.intOrNull,
    )

    private fun meal(o: JsonObject) = MealDTO(
        type = MealType.of(o["type"]!!.str())!!, name = o["name"]!!.str(), ingredients = o["ingredients"]!!.jsonArray.map { ingredient(it.jsonObject) },
        prepMinutes = o["prep_minutes"]!!.jsonPrimitive.int, costEur = o.d("cost_eur")!!, kcal = o.d("kcal")!!,
        proteinG = o.d("protein_g")!!, carbsG = o.d("carbs_g")!!, fatG = o.d("fat_g")!!, time = o["time"]?.str(),
    )

    private fun same(a: MealDTO, b: MealDTO): Boolean {
        fun close(x: Double?, y: Double?) = if (x == null || y == null) x == y else abs(x - y) < 1e-9
        if (a.name != b.name || a.ingredients.size != b.ingredients.size) return false
        if (!close(a.kcal, b.kcal) || !close(a.proteinG, b.proteinG) || !close(a.carbsG, b.carbsG) || !close(a.fatG, b.fatG) ||
            !close(a.costEur, b.costEur)
        ) return false
        return a.ingredients.zip(b.ingredients).all { (x, y) ->
            x.name == y.name && x.unit == y.unit && x.foodCode == y.foodCode && close(x.quantity, y.quantity) &&
                close(x.costEur, y.costEur) && close(x.unitPriceEur, y.unitPriceEur) && close(x.pieceG, y.pieceG)
        }
    }

    @Test
    fun pipeline() {
        val failures = mutableListOf<String>()
        Shared.json("golden/pipeline.json")["days"]!!.jsonArray.forEachIndexed { index, item ->
            val d = item.jsonObject
            val t = d["targets"]!!.jsonObject
            val targets = MacroTotals(t.d("kcal")!!, t.d("protein_g")!!, t.d("carbs_g")!!, t.d("fat_g")!!)
            val input = d["input"]!!.jsonArray.map { meal(it.jsonObject) }
            val resolver = NutritionResolver(cache = InMemoryFoodMatchCache())
            val verified = mutableListOf<Boolean>()
            val resolved = input.map { m ->
                val first = resolver.resolve(m)
                val snapped = WholeProduce.snap(first.first)
                val result = if (snapped.ingredients == first.first.ingredients) first else resolver.resolve(snapped, keepCodes = true)
                verified += result.second
                result.first
            }
            val expectedResolved = d["resolved"]!!.jsonArray.map { meal(it.jsonObject) }
            if (resolved.size != expectedResolved.size) failures += "jour $index : ${resolved.size} repas résolus ≠ ${expectedResolved.size}"
            resolved.zip(expectedResolved).forEachIndexed { i, (a, b) -> if (!same(a, b)) failures += "jour $index repas $i résolu :\n$a\n≠ $b" }
            if (verified != d["verified"]!!.jsonArray.map { it.jsonPrimitive.boolean }) failures += "jour $index vérifiés"
            val adjusted = PortionAdjuster.adjust(resolved, targets, resolver)
            val expectedAdjusted = d["adjusted"]!!.jsonArray.map { meal(it.jsonObject) }
            if (adjusted.size != expectedAdjusted.size) failures += "jour $index : ${adjusted.size} repas ajustés ≠ ${expectedAdjusted.size}"
            expectedAdjusted.zip(adjusted).forEachIndexed { i, (b, a) ->
                if (!same(a, b)) failures += "jour $index repas $i ajusté :\n$a\n≠ $b"
            }
            val withoutOil = PortionAdjuster.adjust(resolved, targets, resolver, oil = null)
            val expectedWithoutOil = d["adjusted_without_oil"]!!.jsonArray.map { meal(it.jsonObject) }
            if (withoutOil.size != expectedWithoutOil.size) failures += "jour $index : ${withoutOil.size} repas sans huile ≠ ${expectedWithoutOil.size}"
            expectedWithoutOil.zip(withoutOil).forEachIndexed { i, (b, a) ->
                if (!same(a, b)) failures += "jour $index repas $i sans huile"
            }
            if (Totals.needsRegeneration(Totals.planned(adjusted), targets) != d["needs_regeneration"]!!.jsonPrimitive.boolean) {
                failures += "jour $index régénération"
            }
        }
        assertEquals(emptyList(), failures.take(6), "${failures.size} écarts")
    }
}
