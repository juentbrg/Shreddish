package app.shreddish.core

import java.time.LocalDate
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Calibration, tendance du poids et bilan mensuel (mêmes cas qu'`EnergyCalibrationTests`, `WeightTrendTests`, `ProgressTests`). */
class TrackingTest {
    private val today = LocalDate.of(2026, 12, 1)
    private fun intakes(days: Int, kcal: Double, complete: Boolean = true, endingDaysAgo: Int = 1) =
        (0 until days).map { DayIntake(today.minusDays((endingDaysAgo + it).toLong()), kcal, complete) }
    private fun weights(from: Double, to: Double, span: Int) =
        (0..span).map { WeightPoint(today.minusDays((span - it).toLong()), from + (to - from) * it / span) }

    @Test fun estimatesRealExpenditure() {
        val e = (EnergyCalibration.estimate(intakes(14, 2000.0), weights(80.0, 79.0, 14), 2273.0, today) as CalibrationOutcome.Estimate).estimate
        assertEquals(2550.0, e.observedTdee, 0.5); assertEquals(-0.5, e.weeklyChangeKg, 0.001); assertEquals(14, e.completeDays)
    }

    @Test fun regressionIgnoresNoise() {
        val points = weights(80.0, 79.0, 14).toMutableList()
        points[3] = points[3].copy(weightKg = points[3].weightKg + 0.6); points[4] = points[4].copy(weightKg = points[4].weightKg - 0.6)
        val e = (EnergyCalibration.estimate(intakes(14, 2000.0), points, 2273.0, today) as CalibrationOutcome.Estimate).estimate
        assertTrue(abs(e.observedTdee - 2550) < 60)
    }

    @Test fun incompleteAndOutOfWindowDaysAreIgnored() {
        assertEquals(CalibrationOutcome.InsufficientData(9, 14),
            EnergyCalibration.estimate(intakes(9, 2000.0) + intakes(10, 500.0, false, 10), weights(80.0, 79.0, 14), 2273.0, today))
        assertEquals(CalibrationOutcome.InsufficientData(0, 14),
            EnergyCalibration.estimate(intakes(1, 2000.0, endingDaysAgo = 0) + intakes(12, 2000.0, endingDaysAgo = 29), weights(80.0, 79.0, 14), 2273.0, today))
        assertEquals(CalibrationOutcome.InsufficientData(14, 10), EnergyCalibration.estimate(intakes(14, 2000.0), weights(80.0, 79.5, 10), 2273.0, today))
    }

    @Test fun aberrantEstimateIsRejected() {
        assertEquals(1350.0, (EnergyCalibration.estimate(intakes(14, 800.0), weights(80.0, 79.0, 14), 2273.0, today) as CalibrationOutcome.Implausible).observedTdee, 0.5)
    }

    @Test fun adjustmentSteps() {
        val first = EnergyCalibration.nextAdjustment(0.0, 2273.0, 2550.0)
        assertEquals(138.5, first, 0.001); assertEquals(207.75, EnergyCalibration.nextAdjustment(first, 2273.0, 2550.0), 0.001)
        assertEquals(150.0, EnergyCalibration.nextAdjustment(0.0, 2000.0, 3000.0)); assertEquals(-150.0, EnergyCalibration.nextAdjustment(0.0, 3000.0, 2000.0))
        assertEquals(600.0, EnergyCalibration.nextAdjustment(550.0, 2000.0, 3000.0))
    }

    @Test fun activeEnergy() {
        assertEquals(2295.0, EnergyCalibration.activityTdee(1700.0, 500.0, 2600.0)!!, 0.01)
        assertNull(EnergyCalibration.activityTdee(1700.0, null, 2600.0)); assertNull(EnergyCalibration.activityTdee(1700.0, 5.0, 3500.0))
        val day = LocalDate.of(2026, 11, 30)
        assertNull(EnergyCalibration.averageActiveKcal((1..3).associate { day.minusDays(it.toLong()) to 600.0 }, day))
        assertEquals(500.0, EnergyCalibration.averageActiveKcal((1..10).associate { day.minusDays(it.toLong()) to 500.0 } + (day to 2000.0), day))
    }

    private val start = LocalDate.of(2026, 11, 2)
    private fun point(offset: Int, weight: Double) = WeightPoint(start.plusDays(offset.toLong()), weight)

    @Test fun weightTrend() {
        assertNull(WeightTrend.weeklyLossRate(listOf(point(0, 82.0), point(13, 80.0)))); assertNull(WeightTrend.weeklyLossRate(emptyList()))
        val entries = listOf(point(0, 82.0), point(7, 81.0), point(14, 80.0))
        assertEquals(1.2195, WeightTrend.weeklyLossRate(entries)!!, 0.001); assertTrue(WeightTrend.isTooFast(entries, Goal.CUT))
        assertFalse(WeightTrend.isTooFast(listOf(point(0, 82.0), point(14, 80.0)), Goal.RECOMP))
        assertFalse(WeightTrend.isTooFast(listOf(point(0, 80.0), point(14, 78.4)), Goal.CUT))
        assertEquals((2.0 / 82 * 100) / (17.0 / 7), WeightTrend.weeklyLossRate(listOf(point(0, 90.0), point(11, 82.0), point(28, 80.0), point(20, 81.0)))!!, 0.001)
        assertTrue(WeightTrend.weeklyLossRate(listOf(point(0, 70.0), point(14, 71.0)))!! < 0)
    }

    @Test fun monthlyReport() {
        val day = LocalDate.of(2026, 11, 20)
        val report = MonthlyReport.make(
            day, listOf(WeightPoint(day.minusDays(40), 85.0), WeightPoint(day.minusDays(28), 82.0), WeightPoint(day, 80.5)),
            listOf(day.minusDays(20) to 90.0, day to 87.5),
            listOf(day to MealStatus.EATEN, day to MealStatus.EATEN, day to MealStatus.SKIPPED, day.minusDays(1) to MealStatus.PLANNED),
        )
        assertEquals(-1.5, report.weightChange); assertEquals(-2.5, report.waistChange); assertEquals(0.5, report.adherence); assertEquals(2, report.weighIns)
        val end = LocalDate.of(2026, 11, 30)
        val curve = MonthlyReport.make(end, listOf(WeightPoint(end.minusDays(29), 82.0), WeightPoint(end.minusDays(14), 81.0), WeightPoint(end, 80.0)), emptyList(), emptyList()).curve
        assertEquals(listOf(0.0, 15.0 / 29, 1.0), curve.map { it.x }); assertEquals(1.0, curve.first().y); assertEquals(0.0, curve.last().y)
        val flat = MonthlyReport.make(end, listOf(WeightPoint(end.minusDays(2), 80.2), WeightPoint(end, 80.0)), emptyList(), emptyList()).curve
        assertEquals(0.2, flat.first().y - flat.last().y, 0.001)
        val single = MonthlyReport.make(day, listOf(WeightPoint(day, 80.0)), emptyList(), emptyList())
        assertNull(single.weightChange); assertNull(single.adherence); assertNotNull(single)
    }

    /** « Repas suivis sur 30 jours » : jour gardé dans l'historique puis recopié, compté une fois (comme iOS). */
    @Test
    fun trackedMealsKeepOneCopyPerDay() {
        val day = LocalDate.of(2026, 11, 20)
        val meals = MonthlyReport.trackedMeals(listOf(
            PlannedDayMeals(day, listOf(MealStatus.PLANNED, MealStatus.PLANNED), isCurrent = false, createdAtMillis = 2_000),
            PlannedDayMeals(day, listOf(MealStatus.EATEN), isCurrent = true, createdAtMillis = 1_000),
            PlannedDayMeals(day.minusDays(1), listOf(MealStatus.PLANNED), isCurrent = false, createdAtMillis = 1_000),
            PlannedDayMeals(day.minusDays(1), listOf(MealStatus.SKIPPED, MealStatus.EATEN), isCurrent = false, createdAtMillis = 3_000),
            PlannedDayMeals(day.plusDays(1), listOf(MealStatus.PLANNED), isCurrent = true, createdAtMillis = 1_000),
        ), day)
        assertEquals(listOf(day.minusDays(1) to MealStatus.SKIPPED, day.minusDays(1) to MealStatus.EATEN, day to MealStatus.EATEN), meals)
    }
}
