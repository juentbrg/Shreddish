package app.shreddish.core

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals

/** Cibles identiques à Swift sur 4 646 profils (`shared/golden/targets.json`), erreurs comprises. */
class NutritionCalculatorTest {
    private fun JsonObject.d(key: String) = this[key]?.jsonPrimitive?.doubleOrNull

    @Test
    fun matchesSwiftOnEveryGoldenProfile() {
        val failures = mutableListOf<String>()
        for (item in Shared.json("golden/targets.json")["cases"]!!.jsonArray) {
            val case = item.jsonObject
            val training = case["training"]?.jsonObject?.let {
                TrainingLoad(
                    it["sessions_per_week"]!!.jsonPrimitive.int, it["minutes_per_session"]!!.jsonPrimitive.int,
                    TrainingIntensity.of(it["intensity"]!!.jsonPrimitive.content)!!,
                )
            }
            val input = ProfileInput(
                sex = if (case["sex"]!!.jsonPrimitive.content == "male") Sex.MALE else Sex.FEMALE,
                age = case["age"]!!.jsonPrimitive.int,
                heightCm = case.d("height_cm")!!,
                weightKg = case.d("weight_kg")!!,
                activity = ActivityLevel.of(case["activity"]!!.jsonPrimitive.content)!!,
                goal = Goal.of(case["goal"]!!.jsonPrimitive.content)!!,
                proteinPerKg = case.d("protein_per_kg"),
                fatPerKg = case.d("fat_per_kg"),
                calorieAdjustment = case.d("calorie_adjustment"),
                dailyActivity = case["daily_activity"]?.jsonPrimitive?.content?.let(DailyActivity::of),
                training = training,
                tdeeAdjustmentKcal = case.d("tdee_adjustment_kcal")!!,
            )
            val actual = runCatching { NutritionCalculator.targets(input) }
            val expectedError = case["error"]?.jsonPrimitive?.content
            if (expectedError != null) {
                val label = (actual.exceptionOrNull() as? ProfileValidationError)?.label
                val swiftLabel = expectedError.replace("ShreddishCore.ProfileValidationError.Field.", "")
                if (label != swiftLabel) failures += "$input : $label ≠ $expectedError"
                continue
            }
            val targets = actual.getOrNull()
            if (targets == null) {
                failures += "$input : erreur ${actual.exceptionOrNull()?.message}"
                continue
            }
            val expected = case["targets"]!!.jsonObject
            fun int(key: String) = expected[key]!!.jsonPrimitive.int
            val ints = mapOf(
                "bmr" to targets.bmr, "tdee" to targets.tdee, "targetKcal" to targets.targetKcal,
                "proteinG" to targets.proteinG, "carbsG" to targets.carbsG, "fatG" to targets.fatG,
            )
            for ((key, value) in ints) if (value != int(key)) failures += "$input $key : $value ≠ ${int(key)}"
            if (targets.floorApplied != expected["floorApplied"]!!.jsonPrimitive.booleanOrNull) failures += "$input floor"
            val warnings = expected["warnings"]!!.jsonArray.map { it.jsonPrimitive.content }
            if (targets.warnings.map { it.raw } != warnings) failures += "$input warnings ${targets.warnings} ≠ $warnings"
            val b = expected["breakdown"]!!.jsonObject
            val bd = targets.breakdown
            val doubles = mapOf(
                "bmr" to bd.bmr, "activityFactor" to bd.activityFactor, "tdee" to bd.tdee,
                "calorieAdjustment" to bd.calorieAdjustment, "adjustedKcal" to bd.adjustedKcal, "floorKcal" to bd.floorKcal,
                "proteinPerKg" to bd.proteinPerKg, "fatPerKg" to bd.fatPerKg, "dailyActivityFactor" to bd.dailyActivityFactor,
                "exerciseKcalPerDay" to bd.exerciseKcalPerDay, "calibrationKcal" to bd.calibrationKcal,
            )
            for ((key, value) in doubles) {
                val want = (b[key] as? JsonPrimitive)?.doubleOrNull
                val same = if (want == null || value == null) want == value else abs(want - value) < 1e-9
                if (!same) failures += "$input breakdown.$key : $value ≠ $want"
            }
        }
        assertEquals(emptyList(), failures.take(15), "${failures.size} écarts")
    }
}
