package app.shreddish.core

import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Compléments à macros en g, posés par demi-dose (spec 007, FR-605, FR-606) ; laitages maigres dans le levier protéines
 * (spec 033). Mêmes cas que `SupplementDoseTests` (iOS), `shared/fixtures/supplement_cases.json`.
 */
class SupplementCasesTest {
    private val file = Shared.json("fixtures/supplement_cases.json")

    private fun JsonObject.d(k: String) = this[k]?.jsonPrimitive?.doubleOrNull
    private fun JsonObject.s(k: String) = this[k]?.takeIf { it !is JsonNull }?.jsonPrimitive?.content

    private fun whey(serving: Boolean = true): OwnedSupplement {
        val item = file["supplement"]!!.jsonObject
        val info = if (serving) {
            SupplementInfo(
                servingG = item.d("serving_g"), kcalPerServing = item.d("kcal"), proteinPerServingG = item.d("protein_g"),
                carbsPerServingG = item.d("carbs_g"), fatPerServingG = item.d("fat_g"),
            )
        } else {
            SupplementInfo()
        }
        return OwnedSupplement.of(item.s("name")!!, info)
    }

    private fun resolver(serving: Boolean = true) = NutritionResolver(cache = InMemoryFoodMatchCache(), supplements = listOf(whey(serving)))

    private fun meal(ingredients: List<IngredientDTO>, type: MealType = MealType.SNACK) = MealDTO(
        type = type, name = "Collation", ingredients = ingredients, prepMinutes = 5, kcal = 0.0, proteinG = 0.0, carbsG = 0.0, fatG = 0.0,
    )

    @Test
    fun normalization() {
        for ((key, serving) in listOf("normalize" to true, "normalize_without_serving" to false)) {
            val resolver = resolver(serving)
            for (item in file[key]!!.jsonArray.map { it.jsonObject }) {
                val line = IngredientLine.parse(item.s("line")!!)!!
                val result = resolver.resolve(meal(listOf(line))).first.ingredients[0]
                val expected = item["expected"]!!.jsonObject
                assertEquals(expected.d("quantity"), result.quantity, item.s("label"))
                assertEquals(expected.s("unit"), result.unit, item.s("label"))
            }
        }
    }

    @Test
    fun halfDoses() {
        val resolver = resolver()
        for (item in file["doses"]!!.jsonArray.map { it.jsonObject }) {
            val whey = IngredientDTO("Whey", item.d("quantity")!!, "g", Aisle.AUTRE)
            val placed = PortionAdjuster.placeDoses(item.d("factor")!!, meal(listOf(whey)), resolver)
            assertEquals(item.d("expected"), placed.ingredients[0].quantity, item.s("label"))
        }
    }

    @Test
    fun leanProteinLever() {
        val resolver = NutritionResolver(cache = InMemoryFoodMatchCache())
        for (item in file["lever"]!!.jsonArray.map { it.jsonObject }) {
            val ingredient = IngredientDTO("Aliment", 100.0, "g", Aisle.AUTRE, foodCode = item["food_code"]!!.jsonPrimitive.int)
            val lever = PortionAdjuster.lever(ingredient, resolver.macrosPerGram(ingredient)!!, resolver)
            assertEquals(item.s("expected"), if (lever == PortionAdjuster.Lever.PROTEIN) "protein" else null, item.s("label"))
        }
    }

    /** Whey écrite en doses (« 1 g ») : ramenée en g, macros comptées, puis posée par demi-dose par le solveur. */
    @Test
    fun adjustCountsAndPlacesWhey() {
        val resolver = resolver()
        val lines = listOf("Whey | 1 g", "Flocons d'avoine | 60 g", "Lait demi-écrémé | 200 ml")
        val (resolved, verified) = resolver.resolve(meal(lines.mapNotNull { IngredientLine.parse(it) }, MealType.BREAKFAST))
        assertTrue(verified)
        assertEquals(30.0, resolved.ingredients[0].quantity)
        assertTrue(resolved.proteinG >= 24)
        for (protein in listOf(20.0, 60.0)) {
            val targets = MacroTotals(500.0, protein, 55.0, 10.0)
            val adjusted = PortionAdjuster.adjust(listOf(resolved), targets, resolver, oil = null)[0]
            val whey = adjusted.ingredients[0].quantity
            assertTrue(whey >= 15 && whey % 15 == 0.0, "$whey")
            val recomputed = adjusted.ingredients.fold(MacroTotals.ZERO) { total, ingredient ->
                total + (resolver.macrosPerGram(ingredient) ?: MacroTotals.ZERO) * (ingredient.grams ?: 0.0)
            }
            assertTrue(abs(recomputed.proteinG - adjusted.proteinG) < 0.6)
        }
    }

    /** Prise de masse : le solveur ne sacrifie plus les féculents pour les protéines qu'ils portent (spec 033). */
    @Test
    fun highCarbTargetKeepsStarches() {
        val resolver = NutritionResolver(cache = InMemoryFoodMatchCache())
        val lines = listOf("Filet de poulet | 120 g", "Pâtes sèches | 120 g", "Fromage blanc 0 % | 250 g", "Huile de colza | 10 ml")
        val meal = resolver.resolve(meal(lines.mapNotNull { IngredientLine.parse(it) }, MealType.LUNCH)).first
        val targets = MacroTotals(meal.kcal * 1.15, meal.proteinG * 0.8, meal.carbsG * 1.35, meal.fatG)
        val adjusted = PortionAdjuster.adjust(listOf(meal), targets, resolver, oil = null)[0]
        val pasta = adjusted.ingredients.first { it.name.startsWith("Pâtes") }.quantity
        assertTrue(pasta > 120, "$pasta")
        val cheese = adjusted.ingredients.first { it.name.startsWith("Fromage") }.quantity
        assertTrue(cheese < 250, "$cheese")
    }
}
