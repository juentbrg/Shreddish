package app.shreddish.data

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.shreddish.core.DayPlanDTO
import app.shreddish.core.MacroTotals
import app.shreddish.core.MealStatus
import app.shreddish.core.MealType
import app.shreddish.core.NutritionCalculator
import app.shreddish.core.PrepSessionDTO
import app.shreddish.core.ProfileInput
import app.shreddish.core.Sex
import app.shreddish.core.ActivityLevel
import app.shreddish.core.Goal
import app.shreddish.core.StubAI
import app.shreddish.core.WeekPlanDTO
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.time.LocalDate

/** Enregistrement des plannings (mêmes règles que `PlanStoreTests.swift`) : chevauchements, historique, jours commencés. */
@RunWith(AndroidJUnit4::class)
class PlanStoreTest {
    private lateinit var database: ShreddishDatabase
    private lateinit var store: PlanStore
    private val today = LocalDate.of(2026, 11, 30)
    private val targets = NutritionCalculator.targets(ProfileInput(Sex.MALE, 30, 180.0, 80.0, ActivityLevel.MODERATE, Goal.CUT))

    @Before fun open() {
        database = ShreddishDatabase.open(InstrumentationRegistry.getInstrumentation().targetContext, inMemory = true)
        store = PlanStore(database)
    }

    @After fun close() = database.close()

    private fun week(days: Int, variant: String, sessions: List<PrepSessionDTO> = emptyList()) = WeekPlanDTO(
        sessions,
        (0 until days).map { offset ->
            // Dîner avant déjeuner : rangés par moment de la journée à l'enregistrement.
            DayPlanDTO(offset, listOf(MealType.DINNER, MealType.LUNCH).map {
                StubAI.meal(it, 0.5, MacroTotals(2000.0, 150.0, 200.0, 60.0), "$variant$offset")
            })
        },
    )

    private suspend fun active() = store.observeActive().first()

    @Test fun weekIsSavedWithMealsInDayOrder() = runBlocking {
        store.saveWeek(week(7, "A"), today, targets, 1, today)
        val plans = active()
        assertEquals(1, plans.size)
        assertEquals(7, plans[0].days.size)
        assertEquals(listOf(MealType.LUNCH, MealType.DINNER), plans[0].days[0].meals.map { it.type })
        assertEquals(today.plusDays(6), plans[0].endDay)
    }

    @Test fun samePeriodSendsTheOldPlanToHistory() = runBlocking {
        store.saveWeek(week(7, "A"), today, targets, 1, today)
        store.saveWeek(week(7, "B"), today, targets, 2, today)
        val plans = active()
        assertEquals(1, plans.size)
        assertTrue(plans[0].days.flatMap { it.meals }.all { it.name.endsWith("B" + it.name.last()) || it.name.contains(" B") })
        assertEquals(1, database.plans().pastPlans().size)
    }

    @Test fun laterPeriodKeepsEarlierDaysAndSplitsTheTail() = runBlocking {
        store.saveWeek(week(7, "A", listOf(PrepSessionDTO(0, 5, "Batch", 60, listOf("Cuire")))), today, targets, 1, today)
        // Jours 2 et 3 remplacés : jours 0-1 gardés, jours 4-6 dans leur propre planning.
        store.saveWeek(week(2, "B"), today.plusDays(2), targets, 2, today)
        val plans = active().sortedBy { it.plan.startDayKey }
        assertEquals(listOf(today, today.plusDays(2), today.plusDays(4)), plans.map { it.plan.startDay })
        assertEquals(listOf(2, 2, 3), plans.map { it.days.size })
        assertEquals(listOf(0, 1, 2), plans[2].days.map { it.day.offset })
        // Comme iOS (`sibling`) : le planning de la fin repart sans les sessions de batch cooking.
        assertEquals(emptyList<Int>(), plans[2].plan.prepSessions.map { it.dayOffset })
        assertEquals(listOf(5), plans[0].plan.prepSessions.map { it.dayOffset })
        assertTrue(plans[1].days.flatMap { it.meals }.all { it.name.contains(" B") })
    }

    @Test fun replacedTodayKeepsEatenMeals() = runBlocking {
        store.saveWeek(week(7, "A"), today, targets, 1, today)
        val lunch = active()[0].days[0].meals.first { it.type == MealType.LUNCH }
        database.plans().update(lunch.copy(statusRaw = "eaten"))
        store.saveWeek(week(7, "B"), today, targets, 2, today)
        val meals = active()[0].days[0].meals
        assertEquals(listOf(MealType.LUNCH, MealType.DINNER), meals.map { it.type })
        assertEquals(MealStatus.EATEN, meals[0].status)
        assertEquals(lunch.name, meals[0].name)
        assertTrue(meals[1].name.contains(" B"))
    }

    @Test fun pastPlanLeavesTheActiveList() = runBlocking {
        store.saveWeek(week(3, "A"), today.minusDays(5), targets, 1, today.minusDays(5))
        store.saveWeek(week(7, "B"), today, targets, 2, today)
        assertEquals(listOf(today), active().map { it.plan.startDay })
    }
}
