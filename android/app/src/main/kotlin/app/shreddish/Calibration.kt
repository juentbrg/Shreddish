package app.shreddish

import android.content.Context
import app.shreddish.core.CalibrationOutcome
import app.shreddish.core.DayIntake
import app.shreddish.core.EnergyCalibration
import app.shreddish.core.MealStatus
import app.shreddish.core.NutritionCalculator
import app.shreddish.core.WeightPoint
import app.shreddish.data.ProfileEntity
import app.shreddish.data.ShreddishDatabase
import app.shreddish.data.dayOf
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit

/** Ajustement automatique actif par défaut (`isAutoCalibrationOn`). */
val ProfileEntity.isAutoCalibrationOn get() = autoCalibrate ?: true

/** Calibration de la dépense par pesées et journal (portage de `CalibrationService`, spec 002 US2). */
class Calibration(private val context: Context, private val database: ShreddishDatabase) {
    /** Dépense selon la formule, sans ajustement ; null si le profil est invalide. */
    fun formulaTdee(profile: ProfileEntity, today: LocalDate = LocalDate.now()): Double? {
        val input = profile.input(today).copy(tdeeAdjustmentKcal = 0.0)
        return runCatching { NutritionCalculator.validate(input); NutritionCalculator.formulaTdee(input) }.getOrNull()
    }

    /** Apports par jour : un jour couvert par plusieurs plannings garde la version la plus renseignée. */
    suspend fun intakes(): List<DayIntake> {
        val plans = database.plans()
        val all = (plans.activePlans() + plans.pastPlans()).map { plans.withDays(it) }
        val extras = database.journal().let { j -> all.flatMap { it.days }.associate { it.day.id to j.extras(it.day.id) } }
        val best = HashMap<Int, Pair<Int, app.shreddish.data.DayWithMeals>>()
        for (day in all.flatMap { it.days }.map { it.copy(extras = extras[it.day.id] ?: emptyList()) }) {
            val logged = day.meals.count { it.status != MealStatus.PLANNED } + day.extras.size
            val current = best[day.day.dayKey]
            if (current != null && current.first >= logged) continue
            best[day.day.dayKey] = logged to day
        }
        return best.values.map { (_, day) ->
            DayIntake(day.day.day, day.actualTotals.kcal, day.meals.isNotEmpty() && day.meals.all { it.status != MealStatus.PLANNED })
        }.sortedBy { it.day }
    }

    suspend fun outcome(profile: ProfileEntity, today: LocalDate = LocalDate.now()): CalibrationOutcome? {
        val formula = formulaTdee(profile, today) ?: return null
        val weights = database.profiles().allWeights().map { WeightPoint(dayOf(it.dayKey), it.weightKg) }
        return EnergyCalibration.estimate(intakes(), weights, formula, today)
    }

    /** Ajustement automatique dû : actif et au moins 7 jours depuis le dernier (FR-108, FR-109). */
    fun isDue(profile: ProfileEntity, today: LocalDate = LocalDate.now()): Boolean {
        if (!profile.isAutoCalibrationOn) return false
        val last = profile.lastCalibrationAtMillis ?: return true
        val lastDay = Instant.ofEpochMilli(last).atZone(ZoneId.systemDefault()).toLocalDate()
        return ChronoUnit.DAYS.between(lastDay, today) >= EnergyCalibration.MINIMUM_DAYS_BETWEEN_ADJUSTMENTS
    }

    /** Applique un pas d'ajustement, enregistre le profil et renvoie le message à afficher. */
    suspend fun apply(observedTdee: Double, profile: ProfileEntity, today: LocalDate = LocalDate.now()): String? {
        val formula = formulaTdee(profile, today) ?: return null
        val before = profile.targets(today)?.targetKcal
        val updated = profile.copy(
            tdeeAdjustmentKcal = EnergyCalibration.nextAdjustment(profile.tdeeAdjustmentKcal ?: 0.0, formula, observedTdee),
            lastCalibrationAtMillis = System.currentTimeMillis(),
        )
        database.profiles().save(updated)
        val after = updated.targets(today)?.targetKcal
        if (before == null || after == null) return null
        return if (before == after) context.getString(R.string.tes_pesees_confirment_ta_cible, app.shreddish.ui.Format.kcal(after.toDouble()))
        else context.getString(R.string.cibles_ajustees_d_apres_tes_pesees, app.shreddish.ui.Format.kcal(before.toDouble()), app.shreddish.ui.Format.kcal(after.toDouble()))
    }

    /** À l'ouverture : ajustement hebdomadaire si dû et possible (pesées et journal). */
    suspend fun calibrateIfDue(): String? {
        val profile = database.profiles().read() ?: return null
        if (profile.disclaimerAcceptedAtMillis == null || !isDue(profile)) return null
        val outcome = outcome(profile) as? CalibrationOutcome.Estimate ?: return null
        return apply(outcome.estimate.observedTdee, profile)
    }
}
