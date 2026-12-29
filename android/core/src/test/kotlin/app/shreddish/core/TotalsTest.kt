package app.shreddish.core

import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Portage de `TotalsTests.swift`. */
class TotalsTest {
    @Test fun dayIsOnTargetWithinFiftyKcal() {
        assertTrue(Totals.isOnTarget(1843.0, 1819.0))
        assertTrue(Totals.isOnTarget(1869.0, 1819.0))
        assertTrue(Totals.isOnTarget(1769.0, 1819.0))
        assertFalse(Totals.isOnTarget(1870.0, 1819.0))
        assertFalse(Totals.isOnTarget(1768.0, 1819.0))
        assertFalse(Totals.isOnTarget(0.0, 0.0))
    }
}
