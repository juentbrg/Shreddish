package app.shreddish.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.shreddish.R
import app.shreddish.core.MealStatus
import app.shreddish.data.DayEntity
import app.shreddish.data.DayWithMeals
import app.shreddish.data.MealEntity
import app.shreddish.data.PlanEntity
import app.shreddish.data.PlanWithDays
import app.shreddish.data.key
import app.shreddish.ui.journal.JournalActions
import app.shreddish.ui.meals.MealsMode
import app.shreddish.ui.meals.MealsScreen
import app.shreddish.ui.meals.MealsState
import app.shreddish.ui.theme.ShreddishTheme
import app.shreddish.ui.week.WeekActions
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.time.LocalDate

/** Onglet Repas (FR-018f) : aujourd'hui se coche, demain se consulte, la vue semaine mène au jour touché. */
@RunWith(AndroidJUnit4::class)
class MealsScreenTest {
    @get:Rule val compose = createComposeRule()
    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext
    private val today = LocalDate.now()
    private val state = MealsState()
    private val statuses = mutableListOf<Pair<Long, MealStatus>>()
    private val opened = mutableListOf<Long>()
    private var planned = 0

    /** `count` jours dès `start`, un déjeuner par jour (« Plat a0 », « Plat a1 »…). */
    private fun week(id: String, start: LocalDate, count: Int, current: Boolean, first: Long) = PlanWithDays(
        PlanEntity(id = id, startDayKey = start.key, createdAtMillis = first, targetsJson = "{}", isCurrent = current),
        (0 until count).map { i ->
            val meal = MealEntity(
                id = first + i, dayId = first + i, typeRaw = "lunch", name = "Plat $id$i", ingredientsJson = "[]", prepMinutes = 10, costEur = 2.0,
                kcal = 600.0, proteinG = 40.0, carbsG = 60.0, fatG = 20.0, time = "12:30", order = 0,
            )
            DayWithMeals(DayEntity(id = first + i, planId = id, dayKey = start.plusDays(i.toLong()).key, offset = i), listOf(meal))
        },
    )

    private fun show(vararg plans: PlanWithDays) = show { plans.toList() }

    private fun show(plans: () -> List<PlanWithDays>) = compose.setContent {
        ShreddishTheme(false) {
            MealsScreen(
                plans(), emptyList(), today, null, null, hasKey = true, busy = false, warning = null,
                actions = WeekActions(plan = { planned++ }, delete = {}, openMeal = { opened += it }),
                journal = JournalActions({ id, status, _ -> statuses += id to status }, {}, {}, {}), state = state,
            )
        }
    }

    @Test
    fun todayAndTomorrowAreTracked() {
        show(week("a", today, 7, current = true, first = 100))
        compose.onNodeWithTag("nextMeal").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("openMeal").performClick()
        assertEquals(listOf(100L), opened)
        compose.onNodeWithTag("markEaten").performClick()
        assertEquals(listOf(100L to MealStatus.EATEN), statuses)

        compose.onNodeWithTag("journal-day-1").performScrollTo().performClick()
        compose.onNodeWithText("Plat a1").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("nextMeal").assertDoesNotExist()
        // Repas à venir : coché ou sauté à l'avance.
        compose.onNodeWithTag("toggle-Plat a1").performScrollTo().performClick()
        assertEquals(101L to MealStatus.EATEN, statuses.last())
        compose.onNodeWithTag("regenerateDay").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("addExtra").performScrollTo().assertIsDisplayed()
    }

    @Test
    fun weekViewOpensTheTouchedDay() {
        show(week("a", today, 7, current = true, first = 100), week("z", today.minusDays(20), 7, current = false, first = 1))
        compose.onNodeWithText(context.getString(R.string.semaine_3370)).performClick()
        compose.onNodeWithTag("weekStatus", useUnmergedTree = true).assertIsDisplayed()
        compose.onNodeWithTag("weekDay-2").performScrollTo().performClick()
        assertEquals(MealsMode.DAY, state.mode)
        assertEquals(today.plusDays(2).key, state.dayKey)
        // Semaine précédente, ouverte sur son dernier jour ; trop ancienne pour être cochée : lecture seule.
        compose.onNodeWithTag("previousWeek").performClick()
        assertEquals(MealsMode.DAY to today.minusDays(14).key, state.mode to state.dayKey)
        compose.onNodeWithTag("journal-day-0").assertDoesNotExist()
        compose.onNodeWithText("Plat z6").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("toggle-Plat z6").assertDoesNotExist()
        compose.onNodeWithTag("addExtra").assertDoesNotExist()
        // Semaine suivante : retour à aujourd'hui.
        compose.onNodeWithTag("nextWeek").performClick()
        compose.onNodeWithTag("nextMeal").performScrollTo().assertIsDisplayed()
    }

    @Test
    fun finishedWeekInvitesToPlanAboveToday() {
        show(week("a", today.minusDays(7), 7, current = true, first = 100))
        compose.onNodeWithTag("journal-day-0").assertIsDisplayed()
        compose.onNodeWithTag("addExtra").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("generateWeek").performScrollTo().performClick()
        assertEquals(1, planned)
        compose.onNodeWithTag("journal-day--1").performScrollTo().performClick()
        compose.onNodeWithTag("skipRemaining").performScrollTo().assertIsDisplayed()
    }

    /** Semaine créée pour plus tard sans rien aujourd'hui : montrée sur son premier jour ; sinon la vue ne change pas. */
    @Test
    fun weekCreatedForLaterIsShown() {
        var plans by mutableStateOf(emptyList<PlanWithDays>())
        show { plans }
        val later = week("b", today.plusDays(1), 7, current = true, first = 200)
        compose.runOnIdle { plans = listOf(later) }
        compose.waitForIdle()
        assertEquals(today.plusDays(1).key, state.dayKey)
        compose.onNodeWithText("Plat b0").performScrollTo().assertIsDisplayed()
        compose.runOnIdle { state.showToday(); plans = listOf(later, week("a", today, 1, current = true, first = 100)) }
        compose.waitForIdle()
        assertEquals(null, state.dayKey)
    }

    @Test
    fun noPlanInvitesToPlan() {
        show()
        compose.onNodeWithTag("mealsMode").assertDoesNotExist()
        compose.onNodeWithTag("generateWeek").performScrollTo().performClick()
        assertEquals(1, planned)
    }
}
