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
                StubAI.meal(it, 0.5, MacroTotals(2000.0, 150.0, 200.0, 60.0), "Repas $variant$offset")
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
        // Session du jour 5 : suit son jour de cuisine dans le planning de la fin (rang 1), plus dans le début.
        assertEquals(listOf(1), plans[2].plan.prepSessions.map { it.dayOffset })
        assertEquals(emptyList<Int>(), plans[0].plan.prepSessions.map { it.dayOffset })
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

    /** Écart noté un jour sans planning (FR-018e) : gardé, supprimable, repris par la semaine qui commence ce jour. */
    @Test fun freeDayExtrasJoinTheNewWeek() = runBlocking {
        val journal = database.journal()
        val apple = ExtraEntity(dayId = FreeExtraEntity.freeDayId(today.key), name = "Pomme", kcal = 80.0, proteinG = 0.0, carbsG = 20.0, fatG = 0.0, loggedAtMillis = 0)
        journal.log(apple)
        journal.log(apple.copy(name = "Poire"))
        journal.log(apple.copy(name = "Hier", dayId = FreeExtraEntity.freeDayId(today.minusDays(1).key)))
        journal.remove(journal.freeExtras().first { it.name == "Poire" }.asExtra.id)
        store.saveWeek(week(7, "A"), today, targets, 1, today)
        assertEquals(listOf("Pomme"), active()[0].days[0].extras.map { it.name })
        assertEquals(2, active()[0].days[0].meals.size)
        assertEquals(listOf("Hier"), journal.freeExtras().map { it.name })
    }

    @Test fun pastPlanLeavesTheActiveList() = runBlocking {
        store.saveWeek(week(3, "A"), today.minusDays(5), targets, 1, today.minusDays(5))
        store.saveWeek(week(7, "B"), today, targets, 2, today)
        assertEquals(listOf(today), active().map { it.plan.startDay })
    }

    /** Semaines parcourables : historique sans chevauchement avant les plannings actifs (`browsableWeeksListPastThenActive`). */
    @Test fun browsableWeeksListPastThenActive() = runBlocking {
        store.saveWeek(week(7, "P"), today, targets, 1, today)
        val next = today.plusDays(7)
        store.saveWeek(week(7, "A"), next, targets, 2, next)
        store.saveWeek(week(7, "B"), next, targets, 3, next)
        val all = (database.plans().activePlans() + database.plans().pastPlans()).map { database.plans().withDays(it) }
        val past = all.first { it.plan.createdAtMillis == 1L }
        val replaced = all.first { it.plan.createdAtMillis == 3L }
        val weeks = PlanStore.browsableWeeks(all.filter { it.plan.isCurrent }, all.filter { !it.plan.isCurrent })
        assertEquals(listOf(past.plan.id, replaced.plan.id), weeks.map { it.plan.id })
    }

    /** Courses des plannings terminés ou archivés figées ; planning en cours laissé ouvert (`validatePastShopping`). */
    @Test fun pastShoppingIsValidated() = runBlocking {
        store.saveWeek(week(3, "P"), today, targets, 1, today)
        store.saveWeek(week(3, "C"), today.plusDays(3), targets, 2, today.plusDays(3))
        val shopping = ShoppingStore(database)
        shopping.validatePast(today.plusDays(4))
        val all = (database.plans().activePlans() + database.plans().pastPlans()).map { database.plans().withDays(it) }
        val open = all.filter { it.plan.isCurrent && !it.endDay.isBefore(today.plusDays(4)) }
        assertEquals(1, open.size)
        for (plan in all) assertEquals(plan !in open, shopping.isValidated(plan.plan.id))
    }

    /** Journal d'un membre : un repas compté une fois par jour, à sa portion et à la part mangée. */
    @Test fun memberMealIntakeReplacesSameMeal() = runBlocking {
        val member = MemberEntity(name = "Lea", portion = 0.8)
        database.members().save(member)
        val meal = StubAI.meal(MealType.LUNCH, 0.5, MacroTotals(2000.0, 150.0, 200.0, 60.0), "X")
        database.members().deleteMealIntake(member.id, 20261130, 1)
        database.members().saveIntake(MemberIntakeEntity.meal(meal, 1, member, 20261130, 1.0, 1))
        database.members().deleteMealIntake(member.id, 20261130, 1)
        database.members().saveIntake(MemberIntakeEntity.meal(meal, 1, member, 20261130, 0.5, 2))
        val entries = database.members().allIntakes()
        assertEquals(1, entries.size)
        assertEquals(meal.kcal * 0.8 * 0.5, entries[0].kcal, 0.001)
    }
}
