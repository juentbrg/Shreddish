package app.shreddish.ui

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.onChildren
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.shreddish.core.HydrationSettings
import app.shreddish.data.key
import app.shreddish.health.HealthConnectWater
import app.shreddish.ui.journal.HydrationCard
import app.shreddish.ui.journal.HydrationUi
import app.shreddish.ui.journal.mlText
import app.shreddish.ui.settings.HydrationScreen
import app.shreddish.ui.theme.ShreddishTheme
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.time.LocalDate

/** Carte de l'eau et réglages (spec 034) : un verre ajouté puis annulé, module désactivé par défaut. */
@RunWith(AndroidJUnit4::class)
class HydrationUiTest {
    @get:Rule val compose = createComposeRule()
    private val today = LocalDate.now()

    @Test
    fun addGlassThenUndo() {
        compose.setContent {
            var entries by remember { mutableStateOf(listOf<Int>()) }
            ShreddishTheme(false) {
                HydrationCard(
                    today, today,
                    HydrationUi(HydrationSettings(enabled = true), 2350, mapOf(today.key to entries.sum()), entries.isNotEmpty(),
                        add = { entries = entries + (it ?: 250) }, undo = { entries = entries.dropLast(1) }),
                )
            }
        }
        fun drunk() = compose.onNodeWithTag("hydrationDrunk", useUnmergedTree = true).onChildren().onFirst()
        drunk().assertTextEquals(Format.liters(0))
        compose.onNodeWithTag("hydrationAddGlass").performClick()
        drunk().assertTextEquals(Format.liters(250))
        compose.onNodeWithTag("hydrationUndo").performClick()
        drunk().assertTextEquals(Format.liters(0))
        compose.onNodeWithTag("hydrationUndo").assertDoesNotExist()
    }

    @Test
    fun offByDefaultThenShowsTheAutomaticGoal() {
        var saved: HydrationSettings? = null
        val water = HealthConnectWater(InstrumentationRegistry.getInstrumentation().targetContext)
        compose.setContent {
            var settings by remember { mutableStateOf(HydrationSettings()) }
            ShreddishTheme(false) { HydrationScreen(settings, 2350, water, { true }, { settings = it; saved = it }, {}) }
        }
        compose.onNodeWithTag("hydrationAutoGoal").assertDoesNotExist()
        compose.onNodeWithTag("hydrationToggle").performClick()
        compose.onNodeWithTag("hydrationAutoGoal").assertIsDisplayed()
        compose.onNodeWithText(mlText(2350)).assertIsDisplayed()
        assertTrue(saved?.enabled == true && saved?.healthConnect == false)
    }
}
