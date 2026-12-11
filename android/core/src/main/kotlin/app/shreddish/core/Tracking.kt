package app.shreddish.core

import java.time.LocalDate
import java.time.temporal.ChronoUnit

/** Pesée d'un jour. */
data class WeightPoint(val day: LocalDate, val weightKg: Double)

/** Apport d'un jour d'après le journal (FR-105) ; complet : au moins un repas et aucun encore prévu. */
data class DayIntake(val day: LocalDate, val kcal: Double, val isComplete: Boolean)

data class EnergyEstimate(val observedTdee: Double, val averageIntake: Double, val weeklyChangeKg: Double, val completeDays: Int, val weightSpanDays: Int)

sealed interface CalibrationOutcome {
    data class Estimate(val estimate: EnergyEstimate) : CalibrationOutcome
    data class InsufficientData(val completeDays: Int, val weightSpanDays: Int) : CalibrationOutcome
    /** Hors [60 %, 150 %] de la formule : journal probablement incomplet (FR-107). */
    data class Implausible(val observedTdee: Double) : CalibrationOutcome
}

private fun daysBetween(from: LocalDate, to: LocalDate) = ChronoUnit.DAYS.between(from, to).toInt()

/** Dépense réelle d'après pesées et journal, et ajustement hebdomadaire (portage d'`EnergyCalibration`, spec 002). */
object EnergyCalibration {
    const val WINDOW_DAYS = 28
    const val REQUIRED_COMPLETE_DAYS = 10
    const val REQUIRED_WEIGHT_SPAN_DAYS = 14
    const val KCAL_PER_KG = 7700.0
    val PLAUSIBLE_RANGE = 0.6..1.5
    const val MAX_WEEKLY_STEP = 150.0
    const val MINIMUM_DAYS_BETWEEN_ADJUSTMENTS = 7
    const val RESTING_OVERHEAD = 0.1
    const val ACTIVE_ENERGY_WEIGHT = 0.85
    const val ACTIVE_WINDOW_DAYS = 14
    const val MINIMUM_ACTIVE_DAYS = 10

    /** Estimation sur les 28 derniers jours : apport sur [J−28, J−1], pesées sur [J−28, J]. */
    fun estimate(intakes: List<DayIntake>, weights: List<WeightPoint>, formulaTdee: Double, today: LocalDate): CalibrationOutcome {
        val start = today.minusDays(WINDOW_DAYS.toLong())
        val complete = intakes.filter { it.isComplete && !it.day.isBefore(start) && it.day.isBefore(today) }
        val points = weights.filter { !it.day.isBefore(start) && !it.day.isAfter(today) }.sortedBy { it.day }
        val span = if (points.size >= 2) daysBetween(points.first().day, points.last().day) else 0
        val slope = slopePerDay(points)
        if (complete.size < REQUIRED_COMPLETE_DAYS || span < REQUIRED_WEIGHT_SPAN_DAYS || slope == null) {
            return CalibrationOutcome.InsufficientData(complete.size, span)
        }
        val averageIntake = complete.sumOf { it.kcal } / complete.size
        val observed = averageIntake - slope * KCAL_PER_KG
        if (formulaTdee <= 0 || observed / formulaTdee !in PLAUSIBLE_RANGE) return CalibrationOutcome.Implausible(observed)
        return CalibrationOutcome.Estimate(EnergyEstimate(observed, averageIntake, slope * 7, complete.size, span))
    }

    /** Dépense active moyenne par jour renseigné sur les 14 jours avant `today` ; null sous 10 jours. */
    fun averageActiveKcal(daily: Map<LocalDate, Double>, today: LocalDate): Double? {
        val start = today.minusDays(ACTIVE_WINDOW_DAYS.toLong())
        val values = daily.filter { !it.key.isBefore(start) && it.key.isBefore(today) && it.value > 0 }.values
        if (values.size < MINIMUM_ACTIVE_DAYS) return null
        return values.sum() / values.size
    }

    /** Dépense d'après l'activité mesurée : métabolisme de base + 10 % + dépense active à 85 % ; null si invraisemblable. */
    fun activityTdee(bmr: Double, averageActiveKcal: Double?, formulaTdee: Double): Double? {
        val active = averageActiveKcal ?: return null
        if (active <= 0 || bmr <= 0 || formulaTdee <= 0) return null
        val observed = bmr * (1 + RESTING_OVERHEAD) + active * ACTIVE_ENERGY_WEIGHT
        return observed.takeIf { it / formulaTdee in PLAUSIBLE_RANGE }
    }

    /** Ajustement suivant : moitié de l'écart restant, pas de ±150 kcal, total de ±600 kcal (FR-108). */
    fun nextAdjustment(current: Double, formulaTdee: Double, observedTdee: Double): Double {
        val step = ((observedTdee - formulaTdee - current) / 2).coerceIn(-MAX_WEEKLY_STEP, MAX_WEEKLY_STEP)
        return (current + step).coerceIn(-NutritionCalculator.MAX_TDEE_ADJUSTMENT, NutritionCalculator.MAX_TDEE_ADJUSTMENT)
    }

    /** Pente du poids en kg par jour, moindres carrés. */
    fun slopePerDay(points: List<WeightPoint>): Double? {
        if (points.size < 2) return null
        val first = points.first().day
        val xs = points.map { daysBetween(first, it.day).toDouble() }
        val ys = points.map { it.weightKg }
        val meanX = xs.average()
        val meanY = ys.average()
        val numerator = xs.indices.sumOf { (xs[it] - meanX) * (ys[it] - meanY) }
        val denominator = xs.sumOf { (it - meanX) * (it - meanX) }
        return if (denominator > 0) numerator / denominator else null
    }
}

/** Rythme de perte de poids (portage de `WeightTrend`, US6). */
object WeightTrend {
    const val MAX_WEEKLY_LOSS_PERCENT = 1.0
    private const val MINIMUM_SPAN_DAYS = 14

    /** Perte en % du poids par semaine entre la dernière pesée et la plus proche d'au moins 14 jours avant. */
    fun weeklyLossRate(entries: List<WeightPoint>): Double? {
        val sorted = entries.sortedBy { it.day }
        val latest = sorted.lastOrNull() ?: return null
        val reference = sorted.lastOrNull { daysBetween(it.day, latest.day) >= MINIMUM_SPAN_DAYS } ?: return null
        if (reference.weightKg <= 0) return null
        val weeks = daysBetween(reference.day, latest.day) / 7.0
        return (reference.weightKg - latest.weightKg) / reference.weightKg * 100 / weeks
    }

    fun isTooFast(entries: List<WeightPoint>, goal: Goal): Boolean {
        if (goal != Goal.CUT) return false
        val rate = weeklyLossRate(entries) ?: return false
        return rate > MAX_WEEKLY_LOSS_PERCENT + 1e-9
    }
}

/** Point d'une courbe normalisée : `x` jour dans la période, `y` valeur, tous deux dans [0, 1]. */
data class CurvePoint(val x: Double, val y: Double)

/** Bilan d'un mois (portage de `MonthlyReport`) : poids, tour de taille, adhérence, courbe sans kilos. */
/**
 * Jour d'un planning vu par le bilan (statuts de ses repas). Un même jour peut figurer dans plusieurs plannings : jour
 * commencé gardé dans l'historique puis recopié dans le nouveau planning (spec 021).
 */
data class PlannedDayMeals(val day: LocalDate, val statuses: List<MealStatus>, val isCurrent: Boolean, val createdAtMillis: Long)

data class MonthlyReport(
    val firstWeight: Double?, val lastWeight: Double?, val waistChange: Double?, val adherence: Double?,
    val mealsEaten: Int, val mealsPlanned: Int, val weighIns: Int, val curve: List<CurvePoint> = emptyList(),
) {
    val weightChange get() = if (firstWeight != null && lastWeight != null) lastWeight - firstWeight else null

    companion object {
        /** Bilan des 30 derniers jours jusqu'à `today` inclus. */
        fun make(today: LocalDate, weights: List<WeightPoint>, measurements: List<Pair<LocalDate, Double?>>, meals: List<Pair<LocalDate, MealStatus>>): MonthlyReport {
            val start = today.minusDays(29)
            fun inRange(day: LocalDate) = !day.isBefore(start) && !day.isAfter(today)
            val monthWeights = weights.filter { inRange(it.day) }.sortedBy { it.day }
            val waists = measurements.filter { inRange(it.first) }.sortedBy { it.first }.mapNotNull { it.second }
            val past = meals.filter { inRange(it.first) }
            val eaten = past.count { it.second == MealStatus.EATEN }
            return MonthlyReport(
                monthWeights.firstOrNull()?.weightKg, if (monthWeights.size > 1) monthWeights.last().weightKg else null,
                if (waists.size > 1) waists.last() - waists.first() else null, if (past.isEmpty()) null else eaten.toDouble() / past.size,
                eaten, past.size, monthWeights.size, normalized(monthWeights, start, 29),
            )
        }

        /**
         * Repas suivis jusqu'à `today` sur tous les plannings (historique compris), un seul exemplaire par jour : celui du
         * planning actif, sinon du plus récent (portage de `MonthlyReport.trackedMeals`).
         */
        fun trackedMeals(days: List<PlannedDayMeals>, today: LocalDate): List<Pair<LocalDate, MealStatus>> {
            val kept = LinkedHashMap<LocalDate, PlannedDayMeals>()
            val rank = compareBy<PlannedDayMeals>({ it.isCurrent }, { it.createdAtMillis })
            for (day in days.filter { !it.day.isAfter(today) }) {
                val other = kept[day.day]
                if (other == null || rank.compare(day, other) > 0) kept[day.day] = day
            }
            return kept.values.sortedBy { it.day }.flatMap { d -> d.statuses.map { d.day to it } }
        }

        /** Écart vertical d'au moins 1 kg : une variation de 200 g ne paraît pas spectaculaire. */
        fun normalized(points: List<WeightPoint>, start: LocalDate, days: Int): List<CurvePoint> {
            if (points.size < 2 || days <= 0) return emptyList()
            val low = points.minOf { it.weightKg }
            val high = points.maxOf { it.weightKg }
            val span = maxOf(high - low, 1.0)
            val middle = (high + low) / 2
            return points.map { CurvePoint((daysBetween(start, it.day).toDouble() / days).coerceIn(0.0, 1.0), ((it.weightKg - middle) / span + 0.5).coerceIn(0.0, 1.0)) }
        }
    }
}

/** Demande de note après plusieurs jours suivis, au plus tous les quatre mois (`ReviewPrompt`). */
object ReviewPrompt {
    const val MIN_TRACKED_DAYS = 5
    const val COOLDOWN_DAYS = 120

    fun shouldAsk(trackedDays: Int, lastAskedAtMillis: Long?, nowMillis: Long): Boolean {
        if (trackedDays < MIN_TRACKED_DAYS) return false
        return lastAskedAtMillis == null || nowMillis - lastAskedAtMillis >= COOLDOWN_DAYS * 86_400_000L
    }
}
