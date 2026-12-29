package app.shreddish.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.height
import app.shreddish.ui.market.GaugeValue
import app.shreddish.ui.market.MacroGauges
import app.shreddish.ui.theme.ShreddishTheme
import app.shreddish.ui.theme.Theme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

/** Protéines, glucides, lipides : même disposition pour les trois, stable au fil des repas cochés (« 102/196 »). */
class MacroGaugesTest {
    @get:Rule val compose = createComposeRule()

    private class Case(val names: List<String>, val width: Int, val font: Float)

    @Test fun threeGaugesShareOneLayoutAllDay() {
        val french = listOf("Protéines", "Glucides", "Lipides")
        val german = listOf("Eiweiß", "Kohlenhydrate", "Fett")
        val cases = listOf(french, german).flatMap { names -> listOf(360, 411).flatMap { width -> listOf(1f, 1.3f).map { Case(names, width, it) } } }
        var case by mutableStateOf(cases.first())
        var eaten by mutableStateOf(listOf(0.0, 0.0, 0.0))
        compose.setContent {
            CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, case.font)) {
                ShreddishTheme(false) {
                    // Marges de la page (20 dp) et de la ligne (4 dp).
                    Box(Modifier.width((case.width - 48).dp)) {
                        val tints = listOf(Theme.palette.protein, Theme.palette.carbs, Theme.palette.fat)
                        MacroGauges(case.names.mapIndexed { i, name -> GaugeValue(name, eaten[i], listOf(160.0, 196.0, 64.0)[i], tints[i]) })
                    }
                }
            }
        }
        for (next in cases) {
            case = next
            val heights = listOf(listOf(0.0, 0.0, 0.0), listOf(43.0, 102.0, 18.0), listOf(160.0, 196.0, 64.0)).flatMap { day ->
                eaten = day
                compose.waitForIdle()
                next.names.map { compose.onNode(hasContentDescription(it, substring = true)).getUnclippedBoundsInRoot().height.value }
            }
            assertEquals("${next.names[1]} ${next.width} dp, police ${next.font} : $heights", heights.min(), heights.max(), 0.6f)
        }
    }
}
