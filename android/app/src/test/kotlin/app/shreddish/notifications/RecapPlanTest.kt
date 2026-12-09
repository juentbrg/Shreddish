package app.shreddish.notifications

import app.shreddish.data.DayEntity
import app.shreddish.data.DayWithMeals
import app.shreddish.data.PlanEntity
import app.shreddish.data.PlanWithDays
import app.shreddish.data.key
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDate

/** Rappel « Bilan » : il ouvre le planning qui se termine ce jour-là, pas le plus récent. */
class RecapPlanTest {
    private fun plan(id: String, start: LocalDate, days: Int, current: Boolean = true) = PlanWithDays(
        PlanEntity(id = id, startDayKey = start.key, createdAtMillis = start.toEpochDay(), targetsJson = "{}", isCurrent = current),
        (0 until days).map { DayWithMeals(DayEntity(planId = id, dayKey = start.plusDays(it.toLong()).key, offset = it), emptyList()) },
    )

    private val monday = LocalDate.of(2026, 12, 7)
    private val ending = plan("ending", monday, 7, current = false)
    private val next = plan("next", monday.plusDays(7), 7)

    @Test
    fun opensThePlanEndingOnTheReminderDay() {
        val sunday = monday.plusDays(6)
        // Touché le lendemain, un planning plus récent existe déjà : le bilan reste celui de la semaine finie.
        assertEquals("ending", recapPlan(listOf(next, ending), sunday.key, sunday.plusDays(1))?.plan?.id)
    }

    @Test
    fun withoutDayFallsBackToTheLastFinishedPlan() {
        assertEquals("ending", recapPlan(listOf(next, ending), -1, monday.plusDays(8))?.plan?.id)
        assertEquals("next", recapPlan(listOf(next), -1, monday)?.plan?.id)
    }
}
