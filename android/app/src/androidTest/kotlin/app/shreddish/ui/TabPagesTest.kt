package app.shreddish.ui

import androidx.compose.animation.ExperimentalSharedTransitionApi
import androidx.compose.animation.SharedTransitionLayout
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.unit.dp
import app.shreddish.ui.market.Tab
import app.shreddish.ui.market.TabPages
import app.shreddish.ui.market.pulledUp
import org.junit.Rule
import org.junit.Test

/** Pages d'onglets gardées prêtes (spec 035, FR-3514), dans la mise en page animée de l'app (`SharedTransitionLayout`). */
@OptIn(ExperimentalSharedTransitionApi::class)
class TabPagesTest {
    @get:Rule val compose = createComposeRule()

    private var tab by mutableStateOf(Tab.entries[0])
    private var eaten by mutableIntStateOf(0)
    private var live by mutableIntStateOf(0)

    private fun show() = compose.setContent {
        val count = eaten
        SharedTransitionLayout {
            TabPages(tab) { shown ->
                Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
                    Text("Page ${shown.name}", Modifier.height(80.dp))
                    Column(Modifier.pulledUp(10.dp)) {
                        // Contenu ajouté pendant que la page est cachée : par ses données, ou par un état lu dans la page.
                        repeat(count) { Text("${shown.name} repas ${it + 1}", Modifier.height(40.dp)) }
                        repeat(live) { Text("${shown.name} direct ${it + 1}", Modifier.height(40.dp)) }
                    }
                }
            }
        }
    }

    private fun open(next: Tab) { compose.runOnIdle { tab = next }; compose.waitForIdle() }

    /** Repas coché ailleurs : la page rouverte montre la suite, sans plantage. */
    @Test fun reopenedPageShowsWhatChangedMeanwhile() {
        show()
        for (next in Tab.entries + Tab.entries[0]) open(next)
        compose.runOnIdle { eaten = 1 }
        for (next in Tab.entries.drop(1)) {
            open(next)
            compose.onNodeWithText("${next.name} repas 1").assertIsDisplayed()
        }
        compose.runOnIdle { live = 2; eaten = 3 }
        open(Tab.entries[0])
        compose.onNodeWithText("${Tab.entries[0].name} direct 2").assertIsDisplayed()
        compose.onNodeWithText("${Tab.entries[0].name} repas 3").assertIsDisplayed()
    }

    /** Page cachée : ni lue ni touchable. */
    @Test fun hiddenPageIsNotRead() {
        show()
        open(Tab.entries[1])
        compose.onNodeWithText("Page ${Tab.entries[1].name}").assertIsDisplayed()
        compose.onNodeWithText("Page ${Tab.entries[0].name}").assertDoesNotExist()
    }
}
