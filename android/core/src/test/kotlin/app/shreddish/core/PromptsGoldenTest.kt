package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals

/** Messages envoyés à l'IA identiques à Swift (`shared/golden/prompts.json`), JSON comparé après lecture. */
class PromptsGoldenTest {
    private fun JsonElement.str() = jsonPrimitive.content
    private fun JsonObject.d(k: String) = this[k]?.jsonPrimitive?.doubleOrNull

    /** Différence entre deux JSON (nombres à 1e-9 près), null si identiques. */
    private fun diff(a: JsonElement, b: JsonElement, path: String = ""): String? = when {
        a is JsonObject && b is JsonObject -> if (a.keys != b.keys) "$path clés ${a.keys} ≠ ${b.keys}"
        else a.keys.firstNotNullOfOrNull { diff(a[it]!!, b[it]!!, "$path.$it") }
        a is JsonArray && b is JsonArray -> if (a.size != b.size) "$path taille ${a.size} ≠ ${b.size}"
        else a.indices.firstNotNullOfOrNull { diff(a[it], b[it], "$path[$it]") }
        a is JsonPrimitive && b is JsonPrimitive -> {
            val x = a.doubleOrNull; val y = b.doubleOrNull
            if (!a.isString && !b.isString && x != null && y != null) { if (abs(x - y) < 1e-9) null else "$path $x ≠ $y" }
            else if (a.isString == b.isString && a.content == b.content) null else "$path « ${a.content} » ≠ « ${b.content} »"
        }
        a is JsonNull && b is JsonNull -> null
        else -> "$path $a ≠ $b"
    }

    private fun ingredient(o: JsonObject) = IngredientDTO(
        o["name"]!!.str(), o.d("quantity")!!, o["unit"]!!.str(), Aisle.of(o["aisle"]!!.str())!!, o.d("cost_eur")!!,
        o.d("unit_price_eur"), o.d("piece_g"), o["food_code"]?.jsonPrimitive?.intOrNull,
    )

    private fun meal(o: JsonObject) = MealDTO(
        MealType.of(o["type"]!!.str())!!, o["name"]!!.str(), o["ingredients"]!!.jsonArray.map { ingredient(it.jsonObject) },
        prepMinutes = o["prep_minutes"]!!.jsonPrimitive.int, costEur = o.d("cost_eur")!!, kcal = o.d("kcal")!!,
        proteinG = o.d("protein_g")!!, carbsG = o.d("carbs_g")!!, fatG = o.d("fat_g")!!, time = o["time"]?.str(),
    )

    @Test
    fun prompts() {
        val failures = mutableListOf<String>()
        val file = Shared.json("golden/prompts.json")
        file["cases"]!!.jsonArray.forEachIndexed { index, item ->
            val c = item.jsonObject
            val preferences = PromptBuilder.json.decodeFromJsonElement(PromptPreferences.serializer(), c["preferences"]!!)
            diff(PromptBuilder.json.encodeToJsonElement(PromptPreferences.serializer(), preferences), c["preferences"]!!)?.let { failures += "cas $index préférences $it" }
            val t = c["targets"]!!.jsonObject
            val targets = MacroTotals(t.d("kcal")!!, t.d("protein_g")!!, t.d("carbs_g")!!, t.d("fat_g")!!)
            val goal = Goal.of(c["goal"]!!.str())!!
            val meals = c["meals"]!!.jsonArray.map { meal(it.jsonObject) }
            val feedback = PromptBuilder.overBudgetFeedback(71.4 + index, 61.6, meals.flatMap { it.ingredients }.sortedByDescending { it.costEur }.take(3))
            fun check(key: String, text: String) {
                diff(Json.parseToJsonElement(text), c[key]!!)?.let { failures += "cas $index $key $it" }
            }
            val pantry = meals.first().ingredients.take(2)
            check("week", PromptBuilder.weekInput(targets, goal, preferences, if (index % 2 == 0) feedback else null, pantry, meals.take(index % 3), 1 + index % 7))
            check("day", PromptBuilder.dayInput(targets, goal, preferences, index % 7, meals.map { it.name }, 9.004 + index,
                PromptBuilder.budgetRefusalFeedback("Budget serré"), pantry, meals.take(1)))
            check("replace", PromptBuilder.replaceMealInput(targets, goal, preferences, 2, meals, MealType.LUNCH, listOf("Riz au thon"), 3.333, feedback,
                if (index % 2 == 0) listOf(Craving.SPICY, Craving.NO_COOKING) else emptyList()))
            check("recipe", PromptBuilder.recipeInput(meals[index % meals.size], listOf("Créatine : 5 g"), preferences))
            val session = PrepSessionDTO(0, 1, "Session", 90, listOf("Cuire", "Refroidir"))
            check("prep_session", PromptBuilder.prepSessionInput(session,
                meals.take(2).mapIndexed { i, m -> PromptBuilder.PrepSessionMeal(1 + i, "jour $i", m, riceSameDay = i == 1) }, 1.75, preferences))
            fun text(key: String, value: String) { if (value != c[key]!!.str()) failures += "cas $index $key :\n$value\n≠ ${c[key]!!.str()}" }
            text("off_target_feedback", PromptBuilder.offTargetFeedback(Totals.planned(meals), targets))
            text("over_budget_feedback", feedback)
            text("variety_feedback", PromptBuilder.varietyFeedback(listOf(listOf("poulet", "riz"), listOf("thon", "pâtes"))))
            text("week_over_budget_feedback", PromptBuilder.weekOverBudgetFeedback(88.456, 60.0, 7.1,
                meals.flatMap { it.ingredients }.take(2).map { it.name }, meals.flatMap { it.ingredients }.map { it.name }))
        }
        val fm = file["food_match"]!!.jsonObject
        val questions = listOf(FoodQuestion(0, "Riz basmati", listOf(FoodQuestion.Candidate(9100, "Riz basmati, cru"))))
        diff(Json.parseToJsonElement(PromptBuilder.foodMatchInput(questions)), fm["input"]!!)?.let { failures += "food_match $it" }
        // Consignes et schémas lus dans les fichiers partagés.
        if (!PromptBuilder.systemInstructions.contains("max_prep_minutes")) failures += "consignes système absentes"
        if (PromptBuilder.schema("WeekPlanResponse")["\$defs"] == null) failures += "schéma semaine incomplet"
        assertEquals(emptyList(), failures.take(8), "${failures.size} écarts")
    }
}
