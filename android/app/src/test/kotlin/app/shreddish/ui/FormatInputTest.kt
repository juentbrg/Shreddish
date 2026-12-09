package app.shreddish.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.util.Locale

/** Quantité du stock (spec 027, FR-2725) : préremplie sans milliers, relue selon la langue. */
class FormatInputTest {
    private val languages = listOf(Locale.FRANCE, Locale.US, Locale.GERMANY, Locale.ITALY, Locale.forLanguageTag("es-ES"))

    @Test fun prefilledQuantityReadsBackInEveryLanguage() {
        for (locale in languages) {
            for (value in listOf(1500.0, 12_000.0, 1.5, 250.0)) {
                assertEquals("$locale $value", value, Format.parseInput(Format.input(value, locale = locale), locale)!!, 1e-9)
            }
        }
        assertEquals("1500", Format.input(1500.0, locale = Locale.US))
    }

    @Test fun typedQuantity() {
        assertEquals(1500.0, Format.parseInput("1,500", Locale.US)!!, 1e-9)
        assertEquals(1.5, Format.parseInput("1,5", Locale.US)!!, 1e-9)
        assertEquals(1500.0, Format.parseInput("1 500", Locale.FRANCE)!!, 1e-9)
        assertEquals(1.5, Format.parseInput("1,5", Locale.FRANCE)!!, 1e-9)
        assertEquals(1.5, Format.parseInput("1.5", Locale.FRANCE)!!, 1e-9)
        assertEquals(1500.0, Format.parseInput("1.500", Locale.GERMANY)!!, 1e-9)
        assertEquals(1.5, Format.parseInput("1.5", Locale.GERMANY)!!, 1e-9)
        assertEquals(1234.5, Format.parseInput("1.234,5", Locale.GERMANY)!!, 1e-9)
        assertNull(Format.parseInput("abc", Locale.FRANCE))
    }
}
