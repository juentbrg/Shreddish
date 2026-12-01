package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.boolean
import kotlin.test.Test
import kotlin.test.assertEquals

/** Aides de la génération identiques à Swift (`shared/golden/generation.json`). */
class GenerationGoldenTest {
    private val json = Json { ignoreUnknownKeys = true }
    private fun meal(e: JsonElement) = json.decodeFromJsonElement<MealDTO>(e)
    private fun strings(e: JsonElement) = e.jsonArray.map { it.jsonPrimitive.content }

    @Test
    fun generation() {
        val file = Shared.json("golden/generation.json")
        val failures = mutableListOf<String>()
        file["meals"]!!.jsonArray.forEachIndexed { index, e ->
            val o = e.jsonObject
            val meal = meal(o["meal"]!!)
            val signature = VarietyCheck.signature(meal)
            if (signature != strings(o["signature"]!!)) failures += "repas $index signature $signature ≠ ${o["signature"]}"
            val protein = VarietyCheck.mainProtein(meal) ?: ""
            if (protein != o["main_protein"]!!.jsonPrimitive.content) failures += "repas $index protéine $protein ≠ ${o["main_protein"]}"
            for (s in o["steps"]!!.jsonArray) {
                val steps = strings(s.jsonObject["steps"]!!)
                val match = RecipeConsistency.stepsMatch(meal.copy(steps = steps))
                if (match != s.jsonObject["match"]!!.jsonPrimitive.boolean) failures += "repas $index étapes $steps : $match"
            }
        }
        file["weeks"]!!.jsonArray.forEachIndexed { index, e ->
            val o = e.jsonObject
            val days = o["days"]!!.jsonArray.map { json.decodeFromJsonElement<DayPlanDTO>(it) }
            val got = VarietyCheck.repeatedDays(days).mapKeys { it.key.toString() }
            val expected = o["repeated"]!!.jsonObject.mapValues { (_, v) -> v.jsonArray.map(::strings) }
            if (got != expected) failures += "semaine $index : $got ≠ $expected"
            // Façon de manger (FR-2719) : repas à remplacer selon la variété.
            for (variety in Variety.entries) {
                val repeats = VarietyCheck.repeatedMeals(days, variety).map { listOf(it.dayOffset.toString(), it.index.toString(), it.signature.joinToString("+"), it.protein ?: "") }
                val wanted = o["repeats"]!!.jsonObject[variety.raw]!!.jsonArray.map { r ->
                    val x = r.jsonObject
                    listOf(x["day_offset"]!!.jsonPrimitive.content, x["index"]!!.jsonPrimitive.content, strings(x["signature"]!!).joinToString("+"), x["protein"]!!.jsonPrimitive.content)
                }
                if (repeats != wanted) failures += "semaine $index ${variety.raw} : $repeats ≠ $wanted"
            }
        }
        file["restores"]!!.jsonArray.forEachIndexed { index, e ->
            val o = e.jsonObject
            val restored = SavedRecipeMatcher.restoreSteps(
                listOf(DayPlanDTO(0, o["planned"]!!.jsonArray.map(::meal))), o["recipes"]!!.jsonArray.map(::meal),
            )
            val expected = o["steps"]!!.jsonArray.map(::strings)
            if (restored[0].meals.map { it.steps } != expected) failures += "recettes $index : ${restored[0].meals.map { it.steps }} ≠ $expected"
        }
        for (e in file["recipes_per_day"]!!.jsonArray) {
            val o = e.jsonObject
            val count = o["count"]!!.jsonPrimitive.int
            val dayCount = o["day_count"]!!.jsonPrimitive.int
            val recipes = (0 until count).map { MealDTO(MealType.LUNCH, "R$it", emptyList(), prepMinutes = 0, kcal = 0.0, proteinG = 0.0, carbsG = 0.0, fatG = 0.0) }
            val got = (0 until dayCount).map { d -> SavedRecipeMatcher.recipes(recipes, d, dayCount).map { it.name } }
            if (got != o["days"]!!.jsonArray.map(::strings)) failures += "recettes par jour $count/$dayCount : $got"
        }
        for (e in file["spellings"]!!.jsonArray) {
            val q = e.jsonObject["quantity"]!!.jsonPrimitive.double
            val got = RecipeConsistency.spellings(q)
            if (got != strings(e.jsonObject["spellings"]!!)) failures += "écriture $q : $got"
        }
        for (e in file["prompt_allergies"]!!.jsonArray) {
            val allergy = e.jsonObject["allergy"]!!.jsonPrimitive.content
            val got = AllergyGuard.promptAllergies(listOf(allergy))[0]
            if (got != e.jsonObject["prompt"]!!.jsonPrimitive.content) failures += "allergie « $allergy » : $got"
        }
        assertEquals(emptyList(), failures, failures.take(10).joinToString("\n"))
    }
}
