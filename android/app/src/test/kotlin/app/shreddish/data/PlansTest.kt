package app.shreddish.data

import app.shreddish.core.MealStatus
import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDate

/** Lecture des plannings : ordre des repas du jour et ingrédients non mangés, comme iOS. */
class PlansTest {
    private val today = LocalDate.of(2026, 12, 8)

    private fun meal(id: Long, type: String, order: Int, time: String?, ingredients: String = "[]", status: String = "planned") = MealEntity(
        id = id, dayId = 1, typeRaw = type, name = "Repas $id", ingredientsJson = ingredients, prepMinutes = 10, costEur = 2.0,
        kcal = 500.0, proteinG = 30.0, carbsG = 50.0, fatG = 15.0, time = time, order = order, statusRaw = status,
    )

    @Test
    fun mealsFollowTheirTimeThenTheirRank() {
        // Rangs par moment (enregistrement) ; collation du soir après le dîner à l'affichage.
        val meals = listOf(meal(1, "breakfast", 0, "08:00"), meal(2, "lunch", 1, "12:30"), meal(3, "snack", 2, "21:30"), meal(4, "dinner", 3, "19:30"))
        assertEquals(listOf(1L, 2L, 4L, 3L), dayOrder(meals).map { it.id })
    }

    @Test
    fun uneatenQuantitiesAreRoundedLikeSwift() {
        val rice = """[{"name":"Riz","quantity":40.25,"unit":"g","aisle":"epicerie","cost_eur":0.2}]"""
        val day = DayWithMeals(DayEntity(id = 1, planId = "p", dayKey = today.minusDays(1).key, offset = 0), listOf(
            meal(1, "lunch", 0, null, rice), meal(2, "dinner", 1, null, rice, status = MealStatus.SKIPPED.name.lowercase()),
        ))
        val plan = PlanWithDays(PlanEntity(id = "p", startDayKey = today.minusDays(1).key, createdAtMillis = 0, targetsJson = "{}"), listOf(day))
        // 80,5 g : arrondi au-dessus comme `rounded()` Swift (Math.rint donnait 80).
        assertEquals(81.0, PlanStore.uneatenIngredients(listOf(plan), today).single().quantity, 0.0)
    }
}
