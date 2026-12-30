package app.shreddish.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import app.shreddish.core.ActivityLevel
import app.shreddish.core.DayPlanDTO
import app.shreddish.core.Goal
import app.shreddish.core.MacroTotals
import app.shreddish.core.MealType
import app.shreddish.core.NutritionCalculator
import app.shreddish.core.PriceCatalog
import app.shreddish.core.PriceLevel
import app.shreddish.core.ProfileInput
import app.shreddish.core.Sex
import app.shreddish.core.StubAI
import app.shreddish.core.WeekPlanDTO
import app.shreddish.data.PlanStore
import app.shreddish.data.PlanWithDays
import app.shreddish.data.ShoppingItemEntity
import app.shreddish.data.ShoppingStore
import app.shreddish.data.ShoppingValidationEntity
import app.shreddish.data.ShreddishDatabase
import app.shreddish.ui.market.DockState
import app.shreddish.ui.market.LocalDock
import app.shreddish.ui.market.MarketDock
import app.shreddish.ui.market.Tab
import app.shreddish.ui.shopping.ShoppingActions
import app.shreddish.ui.shopping.ShoppingData
import app.shreddish.ui.shopping.ShoppingScreen
import app.shreddish.ui.theme.ShreddishTheme
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import java.time.LocalDate

/** Onglet Courses (spec 035, FR-3510 à FR-3512) : panier au-dessus de la barre, achat malin replié, validation puis réouverture. */
@RunWith(AndroidJUnit4::class)
class ShoppingScreenTest {
    @get:Rule val compose = createComposeRule()
    private lateinit var database: ShreddishDatabase
    private lateinit var plan: PlanWithDays
    private val today = LocalDate.now()
    private val answers = mutableListOf<Pair<String, Boolean>>()
    private var items by mutableStateOf(emptyList<ShoppingItemEntity>())
    private var validations by mutableStateOf(emptyList<ShoppingValidationEntity>())
    private var tab by mutableStateOf(Tab.SHOPPING)
    /** Deux produits qui ont un équivalent moins cher. */
    private val offers = PriceCatalog.shared.allSmartBuys.keys.sorted().take(2)

    @Before fun open() = runBlocking {
        database = ShreddishDatabase.open(InstrumentationRegistry.getInstrumentation().targetContext, inMemory = true)
        val meal = StubAI.meal(MealType.LUNCH, 0.5, MacroTotals(2000.0, 150.0, 200.0, 60.0), "Repas")
        val store = PlanStore(database)
        store.saveWeek(WeekPlanDTO(emptyList(), listOf(DayPlanDTO(0, listOf(meal)))), today, NutritionCalculator.targets(ProfileInput(Sex.MALE, 30, 180.0, 80.0, ActivityLevel.MODERATE, Goal.CUT)), 1, today)
        plan = store.observeActive().first().single()
        items = offers.mapIndexed { i, id -> ShoppingItemEntity(id = i + 1L, planId = plan.plan.id, name = id, key = "$id|g", totalQuantity = 500.0, unitRaw = "g", aisleRaw = "viande_poisson", costEur = 5.0) }
    }

    @After fun close() = database.close()

    private fun show() = compose.setContent {
        ShreddishTheme(false) {
            val dock = remember { DockState() }
            Box {
                CompositionLocalProvider(LocalDock provides dock) {
                    ShoppingScreen(
                        listOf(plan), today, ShoppingData(items, validations, emptyList(), emptyList(), null, PriceLevel.FRANCE), remember { ShoppingStore(database) }, false,
                        ShoppingActions(
                            toggle = { item, _ -> items = items.map { if (it.id == item.id) it.copy(isChecked = !it.isChecked) else it } }, uncheckAll = {},
                            validate = { validations = listOf(ShoppingValidationEntity(it, System.currentTimeMillis())) }, reopen = { validations = emptyList() },
                            decide = { _, product, yes -> answers += product to yes }, ban = { emptyList() }, replaceAll = {}, recordReceipt = { _, _ -> }, comparedLevel = { PriceLevel.FRANCE },
                        ),
                    )
                }
                MarketDock(tab, dock, { tab = it }, {}, Modifier.align(Alignment.BottomCenter))
            }
        }
    }

    /** Sans viser l'écran : `performScrollTo` peut laisser la ligne sous la barre. */
    private fun tapRow(id: String) = compose.onNodeWithTag("shopping-$id|g").performSemanticsAction(SemanticsActions.OnClick)

    @Test
    fun oneSmartBuyAtATimeUnfoldsBeforeItsAnswer() {
        show()
        compose.onAllNodesWithTag("smartBuyOffer").assertCountEquals(1)
        compose.onNodeWithTag("acceptSmartBuy").assertDoesNotExist()
        compose.onNodeWithTag("openSmartBuy").performScrollTo().performClick()
        compose.onNodeWithTag("acceptSmartBuy").performScrollTo().performClick()
        assertEquals(listOf(offers[0] to true), answers)
    }

    @Test
    fun allTickedValidatesThenReopens() {
        show()
        compose.onNodeWithTag("remainingCost").assertIsDisplayed()
        for (id in offers) tapRow(id)
        compose.waitForIdle()
        assertEquals(listOf(true, true), items.map { it.isChecked })
        compose.onNodeWithTag("validateShopping").assertIsDisplayed().performClick()
        compose.onNodeWithTag("reopenShopping").assertIsDisplayed()
        // Liste figée : une ligne touchée reste cochée.
        tapRow(offers[0])
        assertEquals(true, items[0].isChecked)
    }

    /** Rien derrière la barre ne se coche : `performScrollTo` pose la ligne dessous. */
    @Test
    fun rowsBehindTheBarAreOutOfReach() {
        show()
        for (id in offers) compose.onNodeWithTag("shopping-$id|g").performScrollTo()
        // Une ligne est bien sous le point touché.
        val touched = compose.onNodeWithTag("remainingCost").getUnclippedBoundsInRoot().let { (it.top + it.bottom) / 2 }
        assertTrue(offers.any { id -> compose.onNodeWithTag("shopping-$id|g").getUnclippedBoundsInRoot().let { touched > it.top && touched < it.bottom } })
        compose.onNodeWithTag("remainingCost").performClick()
        compose.waitForIdle()
        assertEquals(listOf(false, false), items.map { it.isChecked })
    }

    /** Appui long : autres actions de l'aliment, sans cocher. */
    @Test
    fun longPressOpensTheOtherActions() {
        show()
        compose.onNodeWithTag("shopping-${offers[0]}|g").performSemanticsAction(SemanticsActions.OnLongClick)
        compose.waitForIdle()
        compose.onNodeWithTag("banItem").assertExists()
        assertEquals(false, items[0].isChecked)
    }

    /** Le panier n'est posé au-dessus de la barre que sur Courses. */
    @Test
    fun basketLeavesWithTheTab() {
        show()
        compose.onNodeWithTag("remainingCost").assertIsDisplayed()
        compose.onNodeWithTag("tab-recipes").performClick()
        compose.waitForIdle()
        compose.onNodeWithTag("remainingCost").assertDoesNotExist()
        compose.onNodeWithTag("tab-shopping").performClick()
        compose.onNodeWithTag("remainingCost").assertIsDisplayed()
    }
}
