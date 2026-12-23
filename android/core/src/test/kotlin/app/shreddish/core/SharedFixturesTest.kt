package app.shreddish.core

import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals

/** Cas partagés avec l'app iOS (`shared/fixtures/`) : allergies, produits emballés, régimes, normalisation. */
class SharedFixturesTest {
    private fun meal(dish: String, ingredients: List<String>, steps: List<String> = emptyList()) = MealDTO(
        type = MealType.LUNCH, name = dish, ingredients = ingredients.map { IngredientDTO(it, 100.0, "g", Aisle.EPICERIE, 0.5) },
        steps = steps, prepMinutes = 15, costEur = 2.0, kcal = 500.0, proteinG = 40.0, carbsG = 50.0, fatG = 15.5,
    )

    private fun strings(value: kotlinx.serialization.json.JsonElement?) = value?.jsonArray?.map { it.jsonPrimitive.content } ?: emptyList()

    private fun expected(value: kotlinx.serialization.json.JsonElement?) = if (value == null || value is JsonNull) null else value.jsonPrimitive.content

    @Test
    fun allergyCases() {
        val file = Shared.json("fixtures/allergy_cases.json")
        val failures = mutableListOf<String>()
        for (item in file["meal_cases"]!!.jsonArray) {
            val c = item.jsonObject
            val found = AllergyGuard.conflict(
                meal(c["dish"]!!.jsonPrimitive.content, strings(c["ingredients"]), strings(c["steps"])), strings(c["allergies"]),
            )?.food
            if (found != expected(c["expected"])) failures += "$c → $found"
        }
        for (item in file["catalog_cases"]!!.jsonArray) {
            val c = item.jsonObject
            val ingredients = c["ingredients"]!!.jsonArray.map {
                val e = it.jsonObject
                IngredientDTO(e["name"]!!.jsonPrimitive.content, 100.0, "g", Aisle.EPICERIE, 0.5, foodCode = e["food_code"]!!.jsonPrimitive.content.toInt())
            }
            val dish = meal(c["dish"]!!.jsonPrimitive.content, emptyList()).copy(ingredients = ingredients)
            val found = AllergyGuard.conflict(dish, strings(c["allergies"]))?.food
            if (found != expected(c["expected"])) failures += "$c → $found"
        }
        for (item in file["family_cases"]!!.jsonArray) {
            val c = item.jsonObject
            val families = Allergens.families(c["input"]!!.jsonPrimitive.content).map { it.id }.sorted()
            if (families != strings(c["families"]).sorted()) failures += "$c → $families"
        }
        for (item in file["product_cases"]!!.jsonArray) {
            val c = item.jsonObject
            val conflict = AllergyGuard.conflict(
                c["name"]!!.jsonPrimitive.content,
                strings(c["allergen_tags"]).mapNotNull(Allergens::openFoodFacts).toSet(),
                strings(c["trace_tags"]).mapNotNull(Allergens::openFoodFacts).toSet(),
                strings(c["allergies"]),
            )
            if (conflict?.food != expected(c["expected"]) || (conflict?.isTrace ?: false) != c["trace"]!!.jsonPrimitive.boolean) {
                failures += "$c → $conflict"
            }
        }
        assertEquals(emptyList(), failures)
    }

    @Test
    fun dietCases() {
        val file = Shared.json("fixtures/diet_cases.json")
        val failures = mutableListOf<String>()
        for (item in file["cases"]!!.jsonArray) {
            val c = item.jsonObject
            val diets = strings(c["diets"]).mapNotNull(Diets::of)
            val found = Diets.violation(meal(c["dish"]!!.jsonPrimitive.content, strings(c["ingredients"])), diets)?.food
            if (found != expected(c["expected"])) failures += "$c → $found"
        }
        for (item in file["normalization_cases"]!!.jsonArray) {
            val c = item.jsonObject
            val words = TextNormalizer.words(c["input"]!!.jsonPrimitive.content)
            if (words != strings(c["words"])) failures += "$c → $words"
        }
        assertEquals(emptyList(), failures)
    }

    @Test
    fun mealOrderCases() {
        val failures = mutableListOf<String>()
        for (item in Shared.json("fixtures/meal_order.json")["cases"]!!.jsonArray) {
            val c = item.jsonObject
            val meals = c["meals"]!!.jsonArray.map { it.jsonObject }
            val sorted = MealOrder.sorted(
                meals, { expected(it["time"]) }, { MealType.of(it["type"]!!.jsonPrimitive.content)!! }, { it["order"]!!.jsonPrimitive.content.toInt() },
            ).map { it["order"]!!.jsonPrimitive.content.toInt() }
            if (sorted != c["expected"]!!.jsonArray.map { it.jsonPrimitive.content.toInt() }) failures += "${c["label"]} → $sorted"
        }
        assertEquals(emptyList(), failures)
    }

    /** Jours atteignables depuis le journal (2026-12-20), joué aussi côté iOS. */
    @Test
    fun journalDaysCases() {
        val failures = mutableListOf<String>()
        fun date(key: Int) = java.time.LocalDate.of(key / 10_000, key / 100 % 100, key % 100)
        for (item in Shared.json("fixtures/journal_days.json")["cases"]!!.jsonArray) {
            val c = item.jsonObject
            data class Day(val id: String, val day: java.time.LocalDate, val current: Boolean, val created: Long)
            val days = c["days"]!!.jsonArray.map { it.jsonObject }.map {
                Day(it["id"]!!.jsonPrimitive.content, date(it["day"]!!.jsonPrimitive.content.toInt()), it["current"]!!.jsonPrimitive.boolean, it["created"]!!.jsonPrimitive.content.toLong())
            }
            val focus = c["focus"]!!.jsonArray.map { date(it.jsonPrimitive.content.toInt()) }.toSet()
            val resolved = JournalWindow.days(days, focus, date(c["today"]!!.jsonPrimitive.content.toInt()), { it.day }, { it.current }, { it.created }).map { it.id }
            if (resolved != strings(c["expected"])) failures += "${c["label"]} → $resolved"
        }
        for (item in Shared.json("fixtures/journal_days.json")["freeCases"]!!.jsonArray) {
            val c = item.jsonObject
            fun dates(key: String) = c[key]!!.jsonArray.map { date(it.jsonPrimitive.content.toInt()) }
            val free = JournalWindow.freeDays(dates("covered").toSet(), dates("logged").toSet(), c["hasPlans"]!!.jsonPrimitive.boolean, date(c["today"]!!.jsonPrimitive.content.toInt()))
            if (free != dates("expected")) failures += "${c["label"]} → $free"
        }
        assertEquals(emptyList(), failures)
    }
}
