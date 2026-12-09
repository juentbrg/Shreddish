package app.shreddish.notifications

import app.shreddish.data.DayEntity
import app.shreddish.data.DayWithMeals
import app.shreddish.data.MealEntity
import app.shreddish.data.PlanEntity
import app.shreddish.data.PlanWithDays
import app.shreddish.data.key
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.LocalDate

/** « Mangé » et « Sauté » d'un rappel de repas : le repas visé par son jour et son rang, comme iOS. */
class MealActionTest {
    private val day = LocalDate.of(2026, 12, 8)

    private fun meal(id: Long, order: Int, time: String) = MealEntity(
        id = id, dayId = 1, typeRaw = "lunch", name = "Repas $id", ingredientsJson = "[]", prepMinutes = 10, costEur = 2.0,
        kcal = 500.0, proteinG = 30.0, carbsG = 50.0, fatG = 15.0, time = time, order = order,
    )

    private val plan = PlanWithDays(
        PlanEntity(id = "p", startDayKey = day.key, createdAtMillis = 0, targetsJson = "{}"),
        listOf(DayWithMeals(DayEntity(id = 1, planId = "p", dayKey = day.key, offset = 0), listOf(meal(10, 1, "08:00"), meal(11, 0, "12:30")))),
    )

    @Test
    fun findsTheMealByDayAndRank() {
        assertEquals(11L, Reminders.meal(listOf(plan), day.key, 0)?.id)
        assertEquals(10L, Reminders.meal(listOf(plan), day.key, 1)?.id)
        assertNull(Reminders.meal(listOf(plan), day.plusDays(1).key, 0))
    }
}
