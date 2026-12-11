package app.shreddish.core

import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Reprise et « Réduire le coût » (QA du 2026-12-08), cas de `GenerationSafetyTests.swift`. */
class GenerationSafetyTest {
    private val wednesday = LocalDate.of(2026, 12, 9)

    /** Mercredi, « aujourd'hui → dimanche » mis en file ; reprise jeudi : jeudi → dimanche, jamais le lundi suivant. */
    @Test fun replayedWeekNeverGoesPastItsOriginalEnd() {
        val thursday = wednesday.plusDays(1)
        assertEquals(thursday to 4, PendingAIAction.replayPeriod(wednesday, 5, thursday))
        assertEquals(wednesday to 5, PendingAIAction.replayPeriod(wednesday, 5, wednesday))
        assertNull(PendingAIAction.replayPeriod(wednesday, 5, wednesday.plusDays(5)))
    }

    @Test fun pendingActionsNameTheirPlan() {
        assertEquals("p", PendingAIAction.ReduceCost("p").targetPlanId)
        assertEquals("p", PendingAIAction.RegenerateDay("p", 1, emptyList()).targetPlanId)
        assertNull(PendingAIAction.GenerateWeek(1, 7, emptyList(), emptyList()).targetPlanId)
    }

    /** « Réduire le coût » : jours passés et repas déjà cochés jamais remplacés. */
    @Test fun onlyPlannedMealsFromTodayAreReplaceable() {
        assertTrue(BudgetReduction.isReplaceable(MealStatus.PLANNED, wednesday, wednesday))
        assertTrue(BudgetReduction.isReplaceable(MealStatus.PLANNED, wednesday.plusDays(2), wednesday))
        assertFalse(BudgetReduction.isReplaceable(MealStatus.PLANNED, wednesday.minusDays(1), wednesday))
        assertFalse(BudgetReduction.isReplaceable(MealStatus.EATEN, wednesday, wednesday))
        assertFalse(BudgetReduction.isReplaceable(MealStatus.SKIPPED, wednesday.plusDays(1), wednesday))
    }

    /** Stub : plats réalistes, sans suffixe, tous différents sur la semaine (par type de repas). */
    @Test fun stubDishesAreDistinctWithoutSuffix() {
        for ((type, pool) in StubAI.DISHES) {
            assertEquals(pool.size, pool.toSet().size, "$type")
            val week = (0 until 7).map { StubAI.weekDish(type, it) }
            assertEquals(7, week.toSet().size)
            assertTrue(week.none { Regex("""\bJ\d|bis$|remplacé""").containsMatchIn(it) })
            assertTrue(StubAI.otherDish(type, 0, week.toSet()) !in week)
        }
    }
}
