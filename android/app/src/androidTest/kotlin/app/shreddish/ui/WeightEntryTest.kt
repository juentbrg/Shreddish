package app.shreddish.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.shreddish.R
import app.shreddish.data.ProfileEntity
import app.shreddish.data.WeightEntryEntity
import app.shreddish.data.key
import app.shreddish.ui.profile.WeightEntrySection
import app.shreddish.ui.theme.ShreddishTheme
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** Pesée oubliée (FR-016b) : jour passé choisi, poids déjà noté signalé, retour à aujourd'hui après l'enregistrement. */
@RunWith(AndroidJUnit4::class)
class WeightEntryTest {
    @get:Rule val compose = createComposeRule()
    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext

    @Test
    fun weighInForYesterdayThenToday() {
        val today = LocalDate.now()
        val yesterday = today.minusDays(1)
        // Calendrier ouvert sur le mois en cours : hier hors écran le 1er du mois.
        assumeTrue(yesterday.month == today.month)
        val saved = mutableListOf<Pair<Double, LocalDate>>()
        val profile = ProfileEntity(sexRaw = "male", birthDateEpochDay = 7_000, heightCm = 180.0, weightKg = 80.0, goalRaw = "cut")
        compose.setContent {
            ShreddishTheme(false) {
                Column { WeightEntrySection(listOf(WeightEntryEntity(yesterday.key, 81.0, 0), WeightEntryEntity(today.key, 80.0, 0)), profile, { kg, day -> saved += kg to day }, {}) }
            }
        }
        compose.onNodeWithText(context.getString(R.string.aujourd_hui_baca)).assertIsDisplayed()
        compose.onNodeWithTag("weightDate").performClick()
        val label = yesterday.format(DateTimeFormatter.ofLocalizedDate(FormatStyle.FULL))
        compose.onNode(hasText(label, substring = true) and hasClickAction()).performClick()
        compose.onNodeWithText(context.getString(R.string.ok)).performClick()
        compose.onNodeWithText(context.getString(R.string.deja_kg_ce_jour_la_remplace_a, Format.number(81.0))).assertIsDisplayed()
        compose.onNodeWithTag("weightInput").performTextInput("80.5")
        compose.onNodeWithTag("saveWeight").performClick()
        compose.onNodeWithText(context.getString(R.string.aujourd_hui_baca)).assertIsDisplayed()
        compose.onNodeWithTag("weightInput").performTextInput("79.9")
        compose.onNodeWithTag("saveWeight").performClick()
        assertEquals(listOf(80.5 to yesterday, 79.9 to today), saved)
    }
}
