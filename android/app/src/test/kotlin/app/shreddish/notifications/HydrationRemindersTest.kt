package app.shreddish.notifications

import app.shreddish.core.HydrationSettings
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate
import java.time.LocalDateTime

/** Rappels pour boire (spec 034) : aujourd'hui et demain, à l'écart des repas, comme `NotificationPlannerTests` iOS. */
class HydrationRemindersTest {
    private val today = LocalDate.of(2026, 11, 19)
    private val settings = HydrationSettings(enabled = true)

    private fun input(drunk: Int = 0, snoozed: LocalDateTime? = null) = NotificationPlanner.Hydration(settings, 2400, 2400, drunk, snoozed)

    @Test
    fun todayAndTomorrowAroundMeals() {
        val times = NotificationPlanner.hydrationTimes(input(), listOf(today.atTime(9, 30)), today.atTime(7, 0))
        // 9 rappels par jour (2,4 L, verres de 250 ml) ; celui de 09:22 décalé 20 min après le repas.
        assertEquals(18, times.size)
        assertEquals(today.atTime(9, 50), times.first())
        assertTrue(times.all { it.isBefore(today.plusDays(2).atStartOfDay()) })
        assertEquals(times.sorted(), times)
    }

    @Test
    fun goalReachedOrSnoozed() {
        val reached = NotificationPlanner.hydrationTimes(input(drunk = 2400), emptyList(), today.atTime(10, 0))
        assertTrue(reached.isNotEmpty() && reached.all { it.toLocalDate() == today.plusDays(1) })
        val snoozed = NotificationPlanner.hydrationTimes(input(snoozed = today.atTime(10, 30)), emptyList(), today.atTime(10, 0))
        assertEquals(today.atTime(10, 30), snoozed.first())
    }

}
