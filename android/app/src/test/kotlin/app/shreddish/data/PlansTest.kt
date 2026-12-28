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

    /** Semaine de `start` sur `count` jours, identifiants de jours uniques par planning. */
    private fun week(id: String, start: LocalDate, count: Int, current: Boolean, created: Long) = PlanWithDays(
        PlanEntity(id = id, startDayKey = start.key, createdAtMillis = created, targetsJson = "{}", isCurrent = current),
        (0 until count).map { DayWithMeals(DayEntity(id = (id.hashCode().toLong() shl 8) + it, planId = id, dayKey = start.plusDays(it.toLong()).key, offset = it), emptyList()) },
    )

    /** Journal après coup (2026-12-20) : semaine finie hier toujours atteignable une fois la suivante créée, comme iOS. */
    @Test
    fun journalReachesThePreviousWeek() {
        val today = LocalDate.of(2026, 12, 20)
        val previous = week("a", today.minusDays(7), 7, current = false, created = 1)
        val next = week("b", today, 7, current = true, created = 2)
        val days = PlanStore.journalDays(listOf(next, previous), today)
        assertEquals(14, days.size)
        assertEquals(today.minusDays(7), days.first().first.day.day)
        assertEquals("a", days.first().second.plan.id)
        assertEquals("b", days.last().second.plan.id)
        // Deux semaines plus tard : plus rien de la première.
        assertEquals(setOf("b"), PlanStore.journalDays(listOf(next, previous), today.plusDays(14)).map { it.second.plan.id }.toSet())
    }

    /** Semaine suivante déjà planifiée (FR-018f) : ses jours suivent ceux de la semaine en cours. */
    @Test
    fun nextWeekFollowsTheCurrentOne() {
        val today = LocalDate.of(2026, 12, 15)
        val now = week("a", today.minusDays(1), 7, current = true, created = 1)
        val next = week("b", today.plusDays(6), 7, current = true, created = 2)
        val days = PlanStore.journalDays(listOf(next, now), today)
        assertEquals(List(7) { "a" } + List(7) { "b" }, days.map { it.second.plan.id })
        assertEquals(today.plusDays(12), days.last().first.day.day)
        // Barre de semaine : chaque semaine ne montre que ses jours ; jour libre rangé avec la semaine qui le précède.
        val weeks = PlanStore.browsableWeeks(listOf(next, now), emptyList())
        assertEquals(now.days, PlanStore.stripDays(now, weeks, days).map { it.first })
        assertEquals(next.days, PlanStore.stripDays(next, weeks, days).map { it.first })
        val free = DayWithMeals(DayEntity(-1, "", today.plusDays(15).key, 0), emptyList()) to null
        assertEquals(free, PlanStore.stripDays(next, weeks, days + free).last())
    }

    /** Semaine finie (FR-018e) : aujourd'hui ajouté, sans planning ni repas, avec ses écarts. */
    @Test
    fun journalAddsTodayOnceTheWeekIsOver() {
        val today = LocalDate.of(2026, 12, 23)
        val over = week("a", LocalDate.of(2026, 12, 3), 7, current = true, created = 1)
        val apple = FreeExtraEntity(id = 4, dayKey = today.key, name = "Pomme", kcal = 80.0, proteinG = 0.0, carbsG = 20.0, fatG = 0.0, loggedAtMillis = 0)
        val days = PlanStore.journalDays(listOf(over), listOf(apple), today)
        assertEquals(8, days.size)
        val (day, plan) = days.last()
        assertEquals(null, plan)
        assertEquals(today, day.day.day)
        assertEquals(80.0, day.actualTotals.kcal, 0.0)
        assertEquals(-4L, day.extras.single().id)
        assertEquals(emptyList<Any>(), PlanStore.journalDays(emptyList(), emptyList(), today))
    }

    /** Jour commencé gardé dans l'historique et repris dans le nouveau planning : celui du planning actif. */
    @Test
    fun journalShowsTheActiveCopyOfADay() {
        val today = LocalDate.of(2026, 12, 15)
        val archive = week("h", today, 1, current = false, created = 1)
        val start = week("a", today.minusDays(2), 2, current = true, created = 1)
        val next = week("b", today, 7, current = true, created = 2)
        val days = PlanStore.journalDays(listOf(archive, start, next), today)
        assertEquals(listOf("a", "a") + List(7) { "b" }, days.map { it.second.plan.id })
    }
}
