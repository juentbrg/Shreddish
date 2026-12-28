package app.shreddish.ui

import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.shreddish.R
import app.shreddish.core.MealStatus
import app.shreddish.core.MonthlyReport
import app.shreddish.data.DayEntity
import app.shreddish.data.DayWithMeals
import app.shreddish.data.MealEntity
import app.shreddish.data.PlanEntity
import app.shreddish.data.PlanWithDays
import app.shreddish.data.ProfileEntity
import app.shreddish.data.key
import app.shreddish.ui.targets.TrackingActions
import app.shreddish.ui.targets.TrackingScreen
import app.shreddish.ui.theme.ShreddishTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.time.LocalDate

/** Onglet Suivi (FR-018g) : chaque élément de l'ancien profil mène à son écran, bilan de la semaine compris. */
@RunWith(AndroidJUnit4::class)
class TrackingScreenTest {
    @get:Rule val compose = createComposeRule()
    private val today = LocalDate.now()
    private val profile = ProfileEntity(sexRaw = "male", birthDateEpochDay = 7_000, heightCm = 180.0, weightKg = 80.0, goalRaw = "cut")
    private val opened = mutableListOf<String>()

    private fun show(week: PlanWithDays?) = compose.setContent {
        ShreddishTheme(false) {
            TrackingScreen(
                profile, profile.targets(today)!!, emptyList(), week,
                MonthlyReport.make(today, emptyList(), emptyList(), listOf(today.minusDays(9) to MealStatus.PLANNED)), today,
                actions = TrackingActions(
                    progress = { opened += "progress" }, macros = { opened += "macros" }, calibration = { opened += "calibration" },
                    weighIn = { opened += "weighIn" }, weightHistory = { opened += "history" }, targetDetail = { opened += "detail" }, weekReview = { opened += it },
                ),
            )
        }
    }

    @Test
    fun everyEntryOpensItsScreen() {
        val start = today.minusDays(1)
        val meal = MealEntity(
            id = 1, dayId = 1, typeRaw = "lunch", name = "Plat", ingredientsJson = "[]", prepMinutes = 10, costEur = 2.0,
            kcal = 600.0, proteinG = 40.0, carbsG = 60.0, fatG = 20.0, time = "12:30", order = 0,
        )
        show(PlanWithDays(
            PlanEntity(id = "semaine", startDayKey = start.key, createdAtMillis = 1, targetsJson = "{}", isCurrent = true),
            listOf(DayWithMeals(DayEntity(id = 1, planId = "semaine", dayKey = start.key, offset = 0), listOf(meal))),
        ))
        compose.onNodeWithTag("targetKcal").performScrollTo().assertIsDisplayed()
        for (tag in listOf("weighIn", "weightHistory", "targetDetail", "macroSettings", "calibration", "weekReview", "bodyProgress")) {
            compose.onNodeWithTag(tag).performScrollTo().performClick()
        }
        assertEquals(listOf("weighIn", "history", "detail", "macros", "calibration", "semaine", "progress"), opened)
    }

    @Test
    fun noReviewBeforeTheFirstPlan() {
        show(null)
        compose.onNodeWithTag("weekReview").assertDoesNotExist()
        compose.onNodeWithTag("bodyProgress").performScrollTo().assertIsDisplayed()
        // Repas manqués sur 30 jours : jamais montrés, seul le bilan de la semaine les compte.
        val tracked = InstrumentationRegistry.getInstrumentation().targetContext.getString(R.string.repas_suivis)
        compose.onAllNodesWithText(tracked, useUnmergedTree = true).assertCountEquals(0)
    }
}
