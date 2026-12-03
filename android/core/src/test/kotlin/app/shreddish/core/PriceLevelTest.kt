package app.shreddish.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/** Région de prix et calibration sur les tickets (mêmes cas que `PriceLevelTests.swift`). */
class PriceLevelTest {
    private var next = 0
    private fun sample(paid: Double, estimated: Double, plan: String = "p${next++}") = ReceiptSample(plan, paid, estimated)

    @Test fun franceWithoutReceiptsKeepsTodaysPrices() {
        val level = PriceLevel.calibrated(PriceRegion.of("FR"), emptyList())
        assertEquals(PriceLevel(PriceRegion.FRANCE, 1.0, 0), level)
        assertEquals(42.5, level.local(42.5)); assertEquals(70.0, level.france(70.0)); assertFalse(level.isCalibrated)
    }

    @Test fun regionsMapToCurrencyAndBase() {
        assertEquals("CHF", PriceRegion.of("CH").currency); assertEquals(1.37, PriceRegion.of("ch").baseFactor)
        assertEquals(PriceRegion.FRANCE, PriceRegion.of(null))
        val germany = PriceRegion.of("DE")
        assertFalse(germany.isSupported); assertEquals("EUR", germany.currency); assertEquals(1.0, germany.baseFactor)
    }

    @Test fun oneReceiptIsNotEnough() {
        val level = PriceLevel.calibrated(PriceRegion.FRANCE, listOf(sample(60.0, 50.0)))
        assertEquals(1.0, level.factor); assertFalse(level.isCalibrated)
    }

    @Test fun medianOfRatiosIgnoringTinyEstimates() {
        val level = PriceLevel.calibrated(PriceRegion.FRANCE, listOf(sample(55.0, 50.0), sample(66.0, 60.0), sample(90.0, 60.0), sample(30.0, 5.0)))
        assertEquals(3, level.receiptCount); assertEquals(1.1, level.factor, 1e-4); assertEquals(10, level.adjustmentPercent)
        assertEquals(55.0, level.local(50.0), 1e-4); assertTrue(level.isCalibrated)
    }

    @Test fun comparedReceiptIsLeftOut() {
        val level = PriceLevel.calibrated(PriceRegion.FRANCE, listOf(sample(40.0, 50.0), sample(45.0, 50.0), sample(100.0, 50.0, "x")), excluding = "x")
        assertEquals(2, level.receiptCount); assertEquals(0.85, level.factor, 1e-4)
    }

    @Test fun factorStaysNearTheRegionBase() {
        assertEquals(1.37 * 1.6, PriceLevel.calibrated(PriceRegion.of("CH"), listOf(sample(500.0, 50.0), sample(400.0, 50.0))).factor, 1e-4)
        assertEquals(0.6, PriceLevel.calibrated(PriceRegion.FRANCE, listOf(sample(10.0, 50.0), sample(12.0, 50.0))).factor)
    }

    @Test fun localBudgetRoundsToFive() {
        assertEquals(75.0, PriceLevel.calibrated(PriceRegion.of("CH"), emptyList()).localBudget(56.0))
        assertEquals(55.0, PriceLevel.FRANCE.localBudget(56.0))
    }

    /** FR-2409 : minimum tenable par pays (niveau de prix) et par portion du foyer, comme en Swift. */
    @Test fun budgetRangeFollowsCountryAndHousehold() {
        assertEquals(50.0..300.0, PriceLevel.FRANCE.budgetRange())
        assertEquals(100.0..600.0, PriceLevel.FRANCE.budgetRange(2.0))
        assertEquals(70.0, PriceLevel.calibrated(PriceRegion.of("CH"), emptyList()).budgetRange().start)
        assertEquals(55.0, PriceLevel.calibrated(PriceRegion.of("LU"), emptyList()).budgetRange().start)
        assertEquals(true, PriceLevel.FRANCE.budgetPresets().all { it >= 50.0 })
    }
}
