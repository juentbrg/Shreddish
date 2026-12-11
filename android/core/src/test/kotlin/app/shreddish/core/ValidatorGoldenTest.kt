package app.shreddish.core

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals

/** Validation des réponses de l'IA identique à Swift (`shared/golden/validation.json`). */
class ValidatorGoldenTest {
    private fun JsonElement.str() = jsonPrimitive.content
    private fun JsonObject.d(k: String) = this[k]?.jsonPrimitive?.doubleOrNull
    private fun strings(e: JsonElement?) = e?.jsonArray?.map { it.str() } ?: emptyList()

    private fun ingredient(o: JsonObject) = IngredientDTO(
        o["name"]!!.str(), o.d("quantity")!!, o["unit"]!!.str(), Aisle.of(o["aisle"]!!.str())!!, o.d("cost_eur")!!,
        o.d("unit_price_eur"), o.d("piece_g"), o["food_code"]?.jsonPrimitive?.intOrNull,
    )

    private fun meal(o: JsonObject) = MealDTO(
        MealType.of(o["type"]!!.str())!!, o["name"]!!.str(), o["ingredients"]!!.jsonArray.map { ingredient(it.jsonObject) },
        prepMinutes = o["prep_minutes"]!!.jsonPrimitive.int, costEur = o.d("cost_eur")!!, kcal = o.d("kcal")!!,
        proteinG = o.d("protein_g")!!, carbsG = o.d("carbs_g")!!, fatG = o.d("fat_g")!!,
        prepSessionRef = o["prep_session_ref"]?.jsonPrimitive?.intOrNull, time = o["time"]?.str(),
    )

    private fun day(o: JsonObject) = DayPlanDTO(o["day_offset"]!!.jsonPrimitive.int, o["meals"]!!.jsonArray.map { meal(it.jsonObject) })

    private fun constraints(c: JsonObject): GenerationConstraints {
        val t = c["targets"]!!.jsonObject
        return GenerationConstraints(
            targets = MacroTotals(t.d("kcal")!!, t.d("protein_g")!!, t.d("carbs_g")!!, t.d("fat_g")!!),
            mealsPerDay = c["meals_per_day"]!!.jsonPrimitive.int, maxPrepMinutes = c["max_prep_minutes"]!!.jsonPrimitive.int,
            weeklyBudgetEur = c.d("weekly_budget_eur")!!, budgetTolerance = c.d("budget_tolerance")!!,
            batchCooking = c["batch_cooking"]!!.jsonPrimitive.boolean, allergies = strings(c["allergies"]),
            excludedFoods = strings(c["excluded_foods"]), costLimitEur = c.d("cost_limit_eur"),
            ownedSupplements = strings(c["owned_supplements"]), enforceVariety = c["enforce_variety"]!!.jsonPrimitive.boolean,
            eatingWindow = c["eating_window"]?.jsonArray?.let { EatingWindow(it[0].jsonPrimitive.int, it[1].jsonPrimitive.int) },
            diets = strings(c["diets"]).map { Diets.of(it)!! }, dayCount = c["day_count"]!!.jsonPrimitive.int,
            dayStructure = c["day_structure"]?.jsonArray?.map { DaySlot(MealType.of(it.jsonArray[0].str())!!, it.jsonArray[1].jsonPrimitive.int) },
        )
    }

    private fun close(a: Any?, e: JsonElement): Boolean {
        val p = e as? JsonPrimitive ?: return false
        return when (a) {
            is String -> p.isString && p.content == a
            is Int -> p.intOrNull == a
            is Double -> p.doubleOrNull?.let { abs(it - a) < 1e-9 } ?: false
            else -> false
        }
    }

    private fun issues(actual: List<ValidationIssue>, expected: JsonArray): String? {
        if (actual.size != expected.size) return "${actual.map { it.case }} ≠ ${expected.map { it.jsonObject["case"]!!.str() }}"
        actual.zip(expected).forEach { (a, e) ->
            val o = e.jsonObject
            val args = o["args"]!!.jsonArray
            if (a.case != o["case"]!!.str() || a.args.size != args.size || a.args.values.zip(args).any { (v, w) -> !close(v, w) }) {
                return "${a.case}${a.args} ≠ $o"
            }
        }
        return null
    }

    private fun sameMeal(a: MealDTO, b: MealDTO): Boolean {
        fun c(x: Double?, y: Double?) = if (x == null || y == null) x == y else abs(x - y) < 1e-9
        // Étapes non comparées : jamais dans les réponses du jeu (vides), ni dans le fichier.
        return a.name == b.name && a.type == b.type && a.time == b.time && a.prepSessionRef == b.prepSessionRef &&
            a.prepMinutes == b.prepMinutes && c(a.kcal, b.kcal) && c(a.proteinG, b.proteinG) && c(a.carbsG, b.carbsG) &&
            c(a.fatG, b.fatG) && c(a.costEur, b.costEur) && a.ingredients.size == b.ingredients.size &&
            a.ingredients.zip(b.ingredients).all { (x, y) ->
                x.name == y.name && x.unit == y.unit && x.aisle == y.aisle && c(x.quantity, y.quantity) && c(x.costEur, y.costEur) &&
                    c(x.unitPriceEur, y.unitPriceEur) && c(x.pieceG, y.pieceG)
            }
    }

    private fun sameDay(a: DayPlanDTO, b: DayPlanDTO) =
        a.dayOffset == b.dayOffset && a.meals.size == b.meals.size && a.meals.zip(b.meals).all { (x, y) -> sameMeal(x, y) }

    private fun <T> check(label: String, result: ValidationResult<T>, expected: JsonObject, sanitized: (T, JsonElement) -> Boolean): List<String> {
        val failures = mutableListOf<String>()
        for (kind in listOf("fatal", "corrected", "warnings")) {
            val list = when (kind) { "fatal" -> result.fatal; "corrected" -> result.corrected; else -> result.warnings }
            issues(list, expected[kind]!!.jsonArray)?.let { failures += "$label $kind : $it" }
        }
        val want = expected["sanitized"]
        val have = result.sanitized
        if ((want == null) != (have == null)) failures += "$label sanitized présence"
        else if (want != null && have != null && !sanitized(have, want)) failures += "$label sanitized :\n$have\n≠ $want"
        return failures
    }

    @Test
    fun validation() {
        val failures = mutableListOf<String>()
        Shared.json("golden/validation.json")["cases"]!!.jsonArray.forEachIndexed { index, item ->
            val c = item.jsonObject
            val constraints = constraints(c["constraints"]!!.jsonObject)
            val w = c["week"]!!.jsonObject
            val sessions = w["prep_sessions"]!!.jsonArray.map {
                val s = it.jsonObject
                PrepSessionDTO(s["index"]!!.jsonPrimitive.int, s["day_offset"]!!.jsonPrimitive.int, s["title"]!!.str(), s["duration_minutes"]!!.jsonPrimitive.int)
            }
            val days = w["days"]!!.jsonArray.map { day(it.jsonObject) }
            val week = AIOutputValidator.validate(WeekPlanDTO(sessions, days), constraints)
            failures += check("cas $index semaine", week, c["week_result"]!!.jsonObject) { have, want ->
                val o = want.jsonObject
                have.prepSessions.map { it.index } == o["prep_sessions"]!!.jsonArray.map { it.jsonPrimitive.int } &&
                    have.days.size == o["days"]!!.jsonArray.size && have.days.zip(o["days"]!!.jsonArray).all { (d, e) -> sameDay(d, day(e.jsonObject)) }
            }
            val strict = c["strict_prep_refs"]!!.jsonPrimitive.booleanOrNull ?: false
            val first = days[0]
            val dayResult = AIOutputValidator.validate(first, constraints, first.dayOffset, sessions.map { it.index }.toSet(), strict)
            failures += check("cas $index jour", dayResult, c["day_result"]!!.jsonObject) { have, want -> sameDay(have, day(want.jsonObject)) }
            val mealResult = AIOutputValidator.validate(first.meals[0], constraints, MealType.DINNER)
            failures += check("cas $index repas", mealResult, c["meal_result"]!!.jsonObject) { have, want -> sameMeal(have, meal(want.jsonObject)) }
        }
        assertEquals(emptyList(), failures.take(8), "${failures.size} écarts")
    }

    /** Avertissements de budget avec stock gardé (FR-2723), absents de la validation seule. */
    @Test
    fun budgetWarnings() {
        val failures = mutableListOf<String>()
        Shared.json("golden/validation.json")["budget_warning_cases"]!!.jsonArray.forEachIndexed { index, item ->
            val c = item.jsonObject
            val constraints = GenerationConstraints(
                MacroTotals(2200.0, 160.0, 240.0, 60.0), 4, 45, c.d("weekly_budget_eur")!!, c.d("budget_tolerance")!!, false, emptyList(), emptyList(),
            )
            val warnings = AIOutputValidator.budgetWarnings(c.d("cost_eur")!!, constraints, c.d("stock_eur")!!)
            issues(warnings, c["warnings"]!!.jsonArray)?.let { failures += "budget $index : $it" }
        }
        assertEquals(emptyList(), failures)
    }
}
