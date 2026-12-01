package app.shreddish.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.double
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlin.test.Test
import kotlin.test.assertTrue

/** Repères de budget et choix des repas à remplacer identiques à Swift (`shared/golden/budget.json`, spec 027). */
class BudgetGoldenTest {
    private val json = Json { ignoreUnknownKeys = true }

    private fun strings(e: kotlinx.serialization.json.JsonElement) = e.jsonArray.map { it.jsonPrimitive.content }

    @Test
    fun guides() {
        val failures = mutableListOf<String>()
        for ((i, e) in Shared.json("golden/budget.json")["guides"]!!.jsonArray.withIndex()) {
            val c = e.jsonObject
            val t = c["targets"]!!.jsonArray.map { it.jsonPrimitive.double }
            val guide = BudgetGuide.make(
                MacroTotals(t[0], t[1], t[2], t[3]), strings(c["excluded"]!!), strings(c["allergies"]!!),
                strings(c["diets"]!!).map { Diets.of(it)!! }, strings(c["accepted"]!!).toSet(),
            )
            val actual = buildJsonObject {
                put("proteins", JsonArray(guide.proteins.map { JsonArray(listOf(JsonPrimitive(it.name), JsonPrimitive(it.eurPer100gProtein), JsonPrimitive(it.proteinG), JsonPrimitive(it.lean))) }))
                put("floor_per_day_eur", guide.floorPerDayEur)
                put("minimum", JsonArray(listOf(guide.minimumEur(7), guide.minimumEur(3, 1.75, BudgetBasis.EATEN)).map(::JsonPrimitive)))
                put("ceilings", JsonArray(listOf(30.0, 55.0, 80.0, 150.0).map { JsonPrimitive(guide.proteinCeiling(it / 7)) }))
                put("cheap", JsonArray(guide.cheap.map(::JsonPrimitive)))
                put("pricey", JsonArray(guide.pricey.map(::JsonPrimitive)))
                put("levels", JsonArray(listOf(30.0, 55.0, 80.0, 150.0).map { JsonPrimitive(guide.level(it / 7)?.raw ?: "") }))
            }
            val expected = buildJsonObject { for (k in actual.keys) put(k, c[k]!!) }
            jsonDiff(actual, expected)?.let { failures += "guide $i $it" }
        }
        assertTrue(failures.isEmpty(), failures.take(5).joinToString("\n"))
    }

    @Test
    fun proteins() {
        val profiles = listOf(
            ProfileInput(Sex.MALE, 30, 188.0, 86.8, ActivityLevel.MODERATE, Goal.CUT),
            ProfileInput(Sex.FEMALE, 27, 165.0, 60.0, ActivityLevel.LIGHT, Goal.BULK),
        )
        val failures = mutableListOf<String>()
        for ((i, e) in Shared.json("golden/budget.json")["proteins"]!!.jsonArray.withIndex()) {
            val c = e.jsonObject
            val budget = BudgetProtein.Budget(c["ceiling"]!!.jsonPrimitive.double, accepted = strings(c["accepted"]!!).toSet())
            val actual = BudgetProtein.perKg(profiles[c["profile"]!!.jsonPrimitive.content.toInt()], budget) ?: 0.0
            if (kotlin.math.abs(actual - c["per_kg"]!!.jsonPrimitive.double) > 1e-9) failures += "protéines $i : $actual ≠ ${c["per_kg"]}"
        }
        assertTrue(failures.isEmpty(), failures.take(5).joinToString("\n"))
    }

    @Test
    fun reductions() {
        val failures = mutableListOf<String>()
        for ((i, e) in Shared.json("golden/budget.json")["reductions"]!!.jsonArray.withIndex()) {
            val c = e.jsonObject
            val days = c["days"]!!.jsonArray.map { json.decodeFromJsonElement<DayPlanDTO>(it) }
            val targets = BudgetReduction.targets(
                days, c["excess"]!!.jsonPrimitive.double, strings(c["locked"]!!).toSet(), strings(c["recipes"]!!).toSet(),
            )
            val actual = JsonArray(targets.map {
                buildJsonObject {
                    put("offset", it.offset); put("index", it.index); put("cost", it.cost); put("line", it.line)
                    put("drop", JsonArray(it.drop.map(::JsonPrimitive)))
                }
            })
            jsonDiff(actual, c["targets"]!!)?.let { failures += "réduction $i $it" }
        }
        assertTrue(failures.isEmpty(), failures.take(5).joinToString("\n"))
    }

    @Test
    fun muscleLossWarning() {
        assertTrue(BudgetProtein.risksMuscleLoss(Goal.CUT, 1.2))
        assertTrue(!BudgetProtein.risksMuscleLoss(Goal.CUT, 1.6))
        assertTrue(!BudgetProtein.risksMuscleLoss(Goal.CUT, null))
        assertTrue(!BudgetProtein.risksMuscleLoss(Goal.BULK, 1.2))
    }
}
