package app.shreddish.ui

import androidx.compose.runtime.Composable
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTextReplacement
import androidx.room.Room
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.shreddish.AppModel
import app.shreddish.core.Aisle
import app.shreddish.core.IngredientDTO
import app.shreddish.core.MealDTO
import app.shreddish.core.MealType
import app.shreddish.core.NutritionResolver
import app.shreddish.core.ReportReason
import app.shreddish.data.ShreddishDatabase
import app.shreddish.ui.journal.AddExtraScreen
import app.shreddish.ui.journal.QuickAddScreen
import app.shreddish.ui.meal.MealEditScreen
import app.shreddish.ui.meal.ReportMealScreen
import app.shreddish.ui.shopping.StockActions
import app.shreddish.ui.shopping.StockScreen
import app.shreddish.ui.shopping.StockState
import app.shreddish.ui.theme.ShreddishTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.time.LocalDate

/** Saisies gardées quand l'activité est recréée (rotation, langue, thème) : spec 030, 2026-12-22. */
@RunWith(AndroidJUnit4::class)
class FormRestorationTest {
    @get:Rule val compose = createComposeRule()
    private val tester by lazy { StateRestorationTester(compose) }
    private fun show(content: @Composable () -> Unit) = tester.setContent { ShreddishTheme(false) { content() } }
    private fun rotate() = tester.emulateSavedInstanceStateRestore()

    private val meal = MealDTO(
        MealType.LUNCH, "Riz au poulet", listOf(IngredientDTO("Riz basmati", 80.0, "g", Aisle.EPICERIE)), listOf("Cuire."),
        prepMinutes = 15, kcal = 280.0, proteinG = 7.0, carbsG = 60.0, fatG = 1.0,
    )

    @Test
    fun mealEditKeepsTheDraftAndTheOpenSearch() {
        show { MealEditScreen(meal, NutritionResolver(cache = app.shreddish.core.InMemoryFoodMatchCache()), emptyList(), "Modifier", {}, {}) }
        compose.onNodeWithText("Riz au poulet").performTextReplacement("Riz sauté")
        compose.onNodeWithTag("quantity-Riz basmati").performScrollTo().performTextReplacement("120")
        compose.onNodeWithTag("addIngredient").performScrollTo().performClick()
        compose.onNodeWithTag("foodSearch").performTextInput("lent")
        rotate()
        compose.onNodeWithTag("foodSearch").assertTextContains("lent")
        compose.onNodeWithText("Riz sauté").assertExists()
        compose.onNodeWithTag("quantity-Riz basmati").assertTextContains("120")
    }

    @Test
    fun extraKeepsItsName() {
        show { AddExtraScreen({ _, _, _ -> }, {}) }
        compose.onNodeWithTag("extraName").performTextInput("Chocolat")
        rotate()
        compose.onNodeWithTag("extraName").assertTextContains("Chocolat")
    }

    @Test
    fun quickAddKeepsThePortion() {
        val db = Room.inMemoryDatabaseBuilder(InstrumentationRegistry.getInstrumentation().targetContext, ShreddishDatabase::class.java).build()
        show { QuickAddScreen(db.journal(), 0, emptyList(), {}, {}) }
        compose.onNodeWithTag("quickSearch").performTextInput("riz basmati")
        compose.waitUntil(10_000) { compose.onAllNodes(hasFood).fetchSemanticsNodes().isNotEmpty() }
        compose.onAllNodes(hasFood)[0].performClick()
        compose.onNodeWithTag("portionGrams").performTextReplacement("175")
        rotate()
        compose.onNodeWithTag("portionGrams").assertTextContains("175")
        db.close()
    }

    private val hasFood = androidx.compose.ui.test.SemanticsMatcher("aliment trouvé") { node ->
        node.config.getOrElseNullable(androidx.compose.ui.semantics.SemanticsProperties.TestTag) { null }?.startsWith("food-") == true
    }

    @Test
    fun stockKeepsTheProductAndTheQuantity() {
        val actions = StockActions({ StockState(emptyList(), emptyList(), emptyMap(), LocalDate.now()) }, {}, { _, _, _, _, _ -> })
        show { StockScreen(actions, {}) }
        compose.waitUntil(10_000) { compose.onAllNodes(androidx.compose.ui.test.hasTestTag("addStock")).fetchSemanticsNodes().isNotEmpty() }
        compose.onNodeWithTag("addStock").performClick()
        compose.onNodeWithTag("stockProductField").performTextInput("lentilles")
        rotate()
        compose.onNodeWithTag("stockProductField").assertTextContains("lentilles")
    }

    @Test
    fun reportKeepsTheReasonAndTheCommentThenSendsThem() {
        var sent: Pair<ReportReason, String>? = null
        show { ReportMealScreen(meal.name, AppModel.ReportState.IDLE, { reason, comment -> sent = reason to comment }, {}) }
        compose.onNodeWithTag("reportReason-allergen").performClick()
        compose.onNodeWithTag("reportComment").performTextInput("arachides")
        rotate()
        compose.onNodeWithTag("reportComment").assertTextContains("arachides")
        compose.onNodeWithTag("sendReport").performScrollTo().assertIsDisplayed().performClick()
        assertEquals(ReportReason.ALLERGEN to "arachides", sent)
    }
}
