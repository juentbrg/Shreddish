import Foundation
import Testing
@testable import ShreddishCore

/// Spec 024 : région de prix et calibration sur les tickets.
struct PriceLevelTests {
    func sample(_ paid: Double, _ estimated: Double, plan: UUID = UUID()) -> ReceiptSample {
        ReceiptSample(planID: plan, paid: paid, estimatedFrance: estimated)
    }

    @Test func franceWithoutReceiptsKeepsTodaysPrices() {
        let level = PriceLevel.calibrated(region: .of("FR"), receipts: [])
        #expect(level == PriceLevel(region: .france, factor: 1, receiptCount: 0))
        #expect(level.local(42.5) == 42.5)
        #expect(level.france(70) == 70)
        #expect(level.region.currency == "EUR")
        #expect(!level.isCalibrated)
    }

    @Test func regionsMapToCurrencyAndBase() {
        #expect(PriceRegion.of("CH").currency == "CHF")
        #expect(PriceRegion.of("ch").baseFactor == 1.37)
        #expect(PriceRegion.of("BE").currency == "EUR")
        #expect(PriceRegion.of("MC").baseFactor == 1)
        #expect(PriceRegion.of(nil) == .france)
        let germany = PriceRegion.of("DE")
        #expect(!germany.isSupported)
        #expect(germany.currency == "EUR")
        #expect(germany.baseFactor == 1)
    }

    @Test func oneReceiptIsNotEnough() {
        let level = PriceLevel.calibrated(region: .france, receipts: [sample(60, 50)])
        #expect(level.factor == 1)
        #expect(!level.isCalibrated)
    }

    @Test func medianOfRatiosIgnoringTinyEstimates() {
        let receipts = [sample(55, 50), sample(66, 60), sample(90, 60), sample(30, 5)]
        let level = PriceLevel.calibrated(region: .france, receipts: receipts)
        #expect(level.receiptCount == 3)
        #expect(abs(level.factor - 1.1) < 0.0001)
        #expect(level.adjustmentPercent == 10)
        #expect(abs(level.local(50) - 55) < 0.0001)
    }

    @Test func comparedReceiptIsLeftOut() {
        let plan = UUID()
        let receipts = [sample(40, 50), sample(45, 50), sample(100, 50, plan: plan)]
        let level = PriceLevel.calibrated(region: .france, receipts: receipts, excluding: plan)
        #expect(level.receiptCount == 2)
        #expect(abs(level.factor - 0.85) < 0.0001)
    }

    @Test func factorStaysNearTheRegionBase() {
        let swiss = PriceRegion.of("CH")
        let level = PriceLevel.calibrated(region: swiss, receipts: [sample(500, 50), sample(400, 50)])
        #expect(abs(level.factor - 1.37 * 1.6) < 0.0001)
        let cheap = PriceLevel.calibrated(region: .france, receipts: [sample(10, 50), sample(12, 50)])
        #expect(cheap.factor == 0.6)
    }

    @Test func localBudgetRoundsToFive() {
        let swiss = PriceLevel.calibrated(region: .of("CH"), receipts: [])
        #expect(swiss.localBudget(56) == 75)
        #expect(PriceLevel.france.localBudget(56) == 55)
    }

    /// FR-2409 : minimum tenable par pays (niveau de prix) et par portion du foyer.
    @Test func budgetRangeFollowsCountryAndHousehold() {
        #expect(PriceLevel.france.budgetRange() == 50...300)
        #expect(PriceLevel.france.budgetRange(portions: 2) == 100...600)
        #expect(PriceLevel.france.budgetRange(portions: 0.5) == 50...300)
        let swiss = PriceLevel.calibrated(region: .of("CH"), receipts: [])
        #expect(swiss.budgetRange().lowerBound == 70)
        #expect(PriceLevel.calibrated(region: .of("BE"), receipts: []).budgetRange().lowerBound == 50)
        #expect(PriceLevel.calibrated(region: .of("LU"), receipts: []).budgetRange().lowerBound == 55)
        #expect(PriceLevel.france.budgetPresets().allSatisfy { $0 >= 50 })
    }
}
