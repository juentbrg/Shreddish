package app.shreddish.core

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/**
 * Jour aux protéines en trop (spec 033, notes du 2026-12-16) : régénéré au-delà de 120 % de la cible, retour chiffré et
 * rappel de la variété. Mêmes cas que `ProteinExcessTests` (iOS), `shared/fixtures/protein_excess_cases.json`.
 */
class ProteinExcessCasesTest {
    private val file = Shared.json("fixtures/protein_excess_cases.json")

    private fun totals(element: JsonElement?): MacroTotals {
        val item = element!!.jsonObject
        fun d(key: String) = item[key]!!.jsonPrimitive.double
        return MacroTotals(d("kcal"), d("protein_g"), d("carbs_g"), d("fat_g"))
    }

    private fun meals(element: JsonElement?): List<MealDTO> = element!!.jsonArray.mapIndexed { index, raw ->
        val item = raw.jsonObject
        val ingredients = item["ingredients"]!!.jsonArray.map { it.jsonObject }.map { line ->
            IngredientDTO(
                name = line["name"]!!.jsonPrimitive.content, quantity = line["quantity"]!!.jsonPrimitive.double,
                unit = line["unit"]!!.jsonPrimitive.content, aisle = Aisle.AUTRE, pieceG = line["piece_g"]?.jsonPrimitive?.doubleOrNull,
                foodCode = line["food_code"]?.jsonPrimitive?.intOrNull,
            )
        }
        MealDTO(
            type = MealType.of(item["type"]!!.jsonPrimitive.content)!!, name = "Repas $index", ingredients = ingredients, prepMinutes = 10,
            kcal = 0.0, proteinG = 0.0, carbsG = 0.0, fatG = 0.0,
        )
    }

    private fun resolver(): NutritionResolver {
        val item = file["supplement"]!!.jsonObject
        fun d(key: String) = item[key]!!.jsonPrimitive.double
        val whey = OwnedSupplement.of(
            item["name"]!!.jsonPrimitive.content,
            SupplementInfo(servingG = d("serving_g"), kcalPerServing = d("kcal"), proteinPerServingG = d("protein_g"), carbsPerServingG = d("carbs_g"), fatPerServingG = d("fat_g")),
        )
        return NutritionResolver(cache = InMemoryFoodMatchCache(), supplements = listOf(whey))
    }

    @Test
    fun regenerationThreshold() {
        val targets = totals(file["targets"])
        for (item in file["regeneration"]!!.jsonArray.map { it.jsonObject }) {
            assertEquals(item["expected"]!!.jsonPrimitive.boolean, Totals.needsRegeneration(totals(item["totals"]), targets), item["label"]!!.jsonPrimitive.content)
        }
    }

    @Test
    fun proteinLoadAndFeedback() {
        val targets = totals(file["targets"])
        val day = file["day"]!!.jsonObject
        val load = ProteinLoad.of(meals(day["meals"]), resolver())
        val expected = day["expected_load"]!!.jsonObject
        assertEquals(expected["starch_protein_g"]!!.jsonPrimitive.int, load.starchProteinG.roundedSwift().toInt())
        val dense = expected["dense"]!!.jsonArray.map { it.jsonObject }
        assertEquals(dense.map { it["name"]!!.jsonPrimitive.content }, load.dense.map { it.name })
        assertEquals(dense.map { it["meals"]!!.jsonPrimitive.int }, load.dense.map { it.meals })
        assertEquals(dense.map { it["protein_g"]!!.jsonPrimitive.int }, load.dense.map { it.proteinG.roundedSwift().toInt() })
        assertEquals(expected["protein_rich_starches"]!!.jsonArray.map { it.jsonPrimitive.content }, load.proteinRichStarches)
        assertEquals(day["expected_feedback"]!!.jsonPrimitive.content, PromptBuilder.proteinExcessFeedback(load, totals(day["totals"]), targets))
        val inTarget = file["day_in_target"]!!.jsonObject
        assertNull(PromptBuilder.proteinExcessFeedback(load, totals(inTarget["totals"]), targets))
    }

    @Test
    fun dayVariety() {
        val item = file["variety"]!!.jsonObject
        val days = item["days"]!!.jsonArray.map { it.jsonObject }.map { DayPlanDTO(it["day_offset"]!!.jsonPrimitive.int, meals(it["meals"])) }
        val variety = Variety.entries.first { it.raw == item["variety"]!!.jsonPrimitive.content }
        assertEquals(item["expected"]!!.jsonPrimitive.content, PromptBuilder.dayVarietyFeedback(days, item["day_offset"]!!.jsonPrimitive.int, variety))
        // Variété « routine » : rien au maximum sur les autres jours, pas de rappel.
        assertNull(PromptBuilder.dayVarietyFeedback(days, 6, Variety.ROUTINE))
    }
}
