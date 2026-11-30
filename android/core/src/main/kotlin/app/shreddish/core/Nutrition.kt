package app.shreddish.core

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** Kcal et macros d'un repas, d'une journée ou d'une cible. */
@Serializable
data class MacroTotals(val kcal: Double, val proteinG: Double, val carbsG: Double, val fatG: Double) {
    /** Kcal recalculées depuis les macros (4 / 4 / 9). */
    val kcalFromMacros get() = 4 * proteinG + 4 * carbsG + 9 * fatG

    operator fun plus(other: MacroTotals) =
        MacroTotals(kcal + other.kcal, proteinG + other.proteinG, carbsG + other.carbsG, fatG + other.fatG)

    operator fun minus(other: MacroTotals) =
        MacroTotals(kcal - other.kcal, proteinG - other.proteinG, carbsG - other.carbsG, fatG - other.fatG)

    operator fun times(factor: Double) = MacroTotals(kcal * factor, proteinG * factor, carbsG * factor, fatG * factor)

    val rounded get() = MacroTotals(kcal.roundedSwift(), proteinG.roundedSwift(), carbsG.roundedSwift(), fatG.roundedSwift())

    companion object { val ZERO = MacroTotals(0.0, 0.0, 0.0, 0.0) }
}

fun Iterable<MacroTotals>.sum() = fold(MacroTotals.ZERO, MacroTotals::plus)

@Serializable
enum class TargetWarning(val raw: String) {
    /** Cible ramenée au plancher de sécurité (FR-004). */
    @SerialName("floor_applied") FLOOR_APPLIED("floor_applied"),
    /** Lipides abaissés sous 0,8 g/kg (jusqu'à 0,6) pour garder des glucides ≥ 0 (FR-003). */
    @SerialName("fat_reduced") FAT_REDUCED("fat_reduced"),
    /** Glucides à 0. */
    @SerialName("carbs_at_zero") CARBS_AT_ZERO("carbs_at_zero"),
    /** IMC sous 18,5 : pas de déficit (spec 017, FR-1714). */
    @SerialName("underweight_no_deficit") UNDERWEIGHT_NO_DEFICIT("underweight_no_deficit"),
}

/** Étapes du calcul, affichées à l'utilisateur (FR-005). Valeurs non arrondies. */
@Serializable
data class CalculationBreakdown(
    val bmr: Double,
    val activityFactor: Double,
    val tdee: Double,
    val calorieAdjustment: Double,
    val adjustedKcal: Double,
    val floorKcal: Double,
    val proteinPerKg: Double,
    val fatPerKg: Double,
    val dailyActivityFactor: Double? = null,
    val exerciseKcalPerDay: Double? = null,
    val calibrationKcal: Double? = null,
)

/** Cibles quotidiennes, arrondies à l'unité en fin de calcul. */
@Serializable
data class NutritionTargets(
    val bmr: Int,
    val tdee: Int,
    val targetKcal: Int,
    val proteinG: Int,
    val carbsG: Int,
    val fatG: Int,
    val floorApplied: Boolean,
    val warnings: List<TargetWarning>,
    val breakdown: CalculationBreakdown,
) {
    val macros get() = MacroTotals(targetKcal.toDouble(), proteinG.toDouble(), carbsG.toDouble(), fatG.toDouble())
}

/** Données de profil nécessaires au calcul des cibles. */
data class ProfileInput(
    val sex: Sex,
    val age: Int,
    val heightCm: Double,
    val weightKg: Double,
    val activity: ActivityLevel,
    val goal: Goal,
    val proteinPerKg: Double? = null,
    val fatPerKg: Double? = null,
    val calorieAdjustment: Double? = null,
    val dailyActivity: DailyActivity? = null,
    val training: TrainingLoad? = null,
    val tdeeAdjustmentKcal: Double = 0.0,
)

sealed class ProfileValidationError(val label: String) : Exception(label) {
    data object AgeOutOfRange : ProfileValidationError("ageOutOfRange")
    data object HeightOutOfRange : ProfileValidationError("heightOutOfRange")
    data object WeightOutOfRange : ProfileValidationError("weightOutOfRange")
    data class OverrideOutOfRange(val field: String) : ProfileValidationError("overrideOutOfRange($field)")
    data object TrainingOutOfRange : ProfileValidationError("trainingOutOfRange")
}

/** Calcul déterministe des cibles (portage de `NutritionCalculator.swift`). Jamais délégué à l'IA. */
object NutritionCalculator {
    val AGE = 18..90
    const val UNDERWEIGHT_BMI = 18.5
    val HEIGHT = 120.0..230.0
    val WEIGHT = 35.0..250.0
    val PROTEIN_PER_KG = 1.2..3.0
    val FAT_PER_KG = 0.6..1.5
    val CALORIE_ADJUSTMENT = -0.30..0.20
    const val DEFAULT_FAT_PER_KG = 0.8
    const val MINIMUM_FAT_PER_KG = 0.6
    const val MAX_TDEE_ADJUSTMENT = 600.0

    fun validate(input: ProfileInput) {
        if (input.age !in AGE) throw ProfileValidationError.AgeOutOfRange
        if (input.heightCm !in HEIGHT) throw ProfileValidationError.HeightOutOfRange
        if (input.weightKg !in WEIGHT) throw ProfileValidationError.WeightOutOfRange
        input.proteinPerKg?.let { if (it !in PROTEIN_PER_KG) throw ProfileValidationError.OverrideOutOfRange("proteinPerKg") }
        input.fatPerKg?.let { if (it !in FAT_PER_KG) throw ProfileValidationError.OverrideOutOfRange("fatPerKg") }
        input.calorieAdjustment?.let {
            if (it !in CALORIE_ADJUSTMENT) throw ProfileValidationError.OverrideOutOfRange("calorieAdjustment")
        }
        input.training?.let { if (!it.isValid) throw ProfileValidationError.TrainingOutOfRange }
    }

    fun bmi(input: ProfileInput): Double { val m = input.heightCm / 100; return input.weightKg / (m * m) }

    /** Métabolisme de base, Mifflin-St Jeor. */
    fun bmr(input: ProfileInput): Double =
        10 * input.weightKg + 6.25 * input.heightCm - 5 * input.age.toDouble() + if (input.sex == Sex.MALE) 5.0 else -161.0

    fun exerciseKcalPerDay(input: ProfileInput): Double? =
        if (input.dailyActivity == null) null else input.training?.kcalPerDay(input.weightKg) ?: 0.0

    fun formulaTdee(input: ProfileInput): Double = input.dailyActivity?.let { bmr(input) * it.factor + (exerciseKcalPerDay(input) ?: 0.0) }
        ?: (bmr(input) * input.activity.factor)

    fun clampedAdjustment(input: ProfileInput) = input.tdeeAdjustmentKcal.coerceIn(-MAX_TDEE_ADJUSTMENT, MAX_TDEE_ADJUSTMENT)

    fun tdee(input: ProfileInput) = formulaTdee(input) + clampedAdjustment(input)

    /** Plancher : 1500 kcal homme, 1200 kcal femme ; en sèche, jamais sous le BMR. */
    fun floorKcal(input: ProfileInput): Double {
        val base = if (input.sex == Sex.MALE) 1500.0 else 1200.0
        return if (input.goal == Goal.CUT) maxOf(base, bmr(input)) else base
    }

    fun targets(input: ProfileInput): NutritionTargets {
        validate(input)
        val bmr = bmr(input)
        val tdee = tdee(input)
        val requested = input.calorieAdjustment ?: input.goal.defaultCalorieAdjustment
        val underweight = bmi(input) < UNDERWEIGHT_BMI && requested < 0
        val adjustment = if (underweight) 0.0 else requested
        val adjusted = tdee * (1 + adjustment)
        val floor = floorKcal(input)
        val floorApplied = adjusted < floor
        val kcal = maxOf(adjusted, floor)
        val warnings = mutableListOf<TargetWarning>()
        if (floorApplied) warnings += TargetWarning.FLOOR_APPLIED
        if (underweight) warnings += TargetWarning.UNDERWEIGHT_NO_DEFICIT

        val proteinPerKg = input.proteinPerKg ?: input.goal.defaultProteinPerKg
        val protein = input.weightKg * proteinPerKg
        var fat = input.weightKg * (input.fatPerKg ?: DEFAULT_FAT_PER_KG)
        var carbsKcal = kcal - 4 * protein - 9 * fat
        if (carbsKcal < 0) {
            // Lipides abaissés juste assez pour des glucides à 0, sans passer sous 0,6 g/kg.
            val reduced = maxOf(input.weightKg * MINIMUM_FAT_PER_KG, (kcal - 4 * protein) / 9)
            if (reduced < fat) {
                fat = reduced
                warnings += TargetWarning.FAT_REDUCED
            }
            carbsKcal = kcal - 4 * protein - 9 * fat
            if (carbsKcal < 0) {
                carbsKcal = 0.0
                warnings += TargetWarning.CARBS_AT_ZERO
            }
        }
        val calibration = clampedAdjustment(input)
        return NutritionTargets(
            bmr = bmr.roundedSwift().toInt(),
            tdee = tdee.roundedSwift().toInt(),
            targetKcal = kcal.roundedSwift().toInt(),
            proteinG = protein.roundedSwift().toInt(),
            carbsG = (carbsKcal / 4).roundedSwift().toInt(),
            fatG = fat.roundedSwift().toInt(),
            floorApplied = floorApplied,
            warnings = warnings,
            breakdown = CalculationBreakdown(
                bmr = bmr,
                activityFactor = input.dailyActivity?.factor ?: input.activity.factor,
                tdee = tdee,
                calorieAdjustment = adjustment,
                adjustedKcal = kcal,
                floorKcal = floor,
                proteinPerKg = proteinPerKg,
                fatPerKg = fat / input.weightKg,
                dailyActivityFactor = input.dailyActivity?.factor,
                exerciseKcalPerDay = exerciseKcalPerDay(input),
                calibrationKcal = if (calibration == 0.0) null else calibration,
            ),
        )
    }
}
