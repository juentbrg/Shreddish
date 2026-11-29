import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

struct EnergyCalibrationTests {
    static let today = LocalDay(year: 2026, month: 12, day: 1)

    static func intakes(days: Int, kcal: Double, complete: Bool = true, endingDaysAgo: Int = 1) -> [DayIntake] {
        (0..<days).map { DayIntake(day: today.adding(days: -endingDaysAgo - $0), kcal: kcal, isComplete: complete) }
    }

    /// Pesées linéaires de `from` à `to` sur `span` jours, se terminant aujourd'hui.
    static func weights(from: Double, to: Double, span: Int, every step: Int = 1) -> [WeightPoint] {
        stride(from: 0, through: span, by: step).map { offset in
            WeightPoint(day: today.adding(days: offset - span), weightKg: from + (to - from) * Double(offset) / Double(span))
        }
    }

    @Test func estimatesRealExpenditure() throws {
        let outcome = EnergyCalibration.estimate(
            intakes: Self.intakes(days: 14, kcal: 2000), weights: Self.weights(from: 80, to: 79, span: 14),
            formulaTdee: 2273, today: Self.today
        )
        guard case let .estimate(estimate) = outcome else { Issue.record("\(outcome)"); return }
        #expect(abs(estimate.observedTdee - 2550) < 0.5) // 2000 + 1/14 × 7700
        #expect(abs(estimate.weeklyChangeKg + 0.5) < 0.001)
        #expect(estimate.completeDays == 14)
        #expect(abs(estimate.averageIntake - 2000) < 0.001)
    }

    @Test func regressionIgnoresNoise() throws {
        var points = Self.weights(from: 80, to: 79, span: 14)
        points[3].weightKg += 0.6
        points[4].weightKg -= 0.6
        let outcome = EnergyCalibration.estimate(
            intakes: Self.intakes(days: 14, kcal: 2000), weights: points, formulaTdee: 2273, today: Self.today
        )
        guard case let .estimate(estimate) = outcome else { Issue.record("\(outcome)"); return }
        #expect(abs(estimate.observedTdee - 2550) < 60)
    }

    @Test func incompleteDaysAreIgnored() {
        let intakes = Self.intakes(days: 9, kcal: 2000) + Self.intakes(days: 10, kcal: 500, complete: false, endingDaysAgo: 10)
        let outcome = EnergyCalibration.estimate(
            intakes: intakes, weights: Self.weights(from: 80, to: 79, span: 14), formulaTdee: 2273, today: Self.today
        )
        #expect(outcome == .insufficientData(completeDays: 9, weightSpanDays: 14))
    }

    @Test func todayAndOldDaysAreOutsideTheWindow() {
        let intakes = Self.intakes(days: 1, kcal: 2000, endingDaysAgo: 0)
            + Self.intakes(days: 12, kcal: 2000, endingDaysAgo: 29)
        let outcome = EnergyCalibration.estimate(
            intakes: intakes, weights: Self.weights(from: 80, to: 79, span: 14), formulaTdee: 2273, today: Self.today
        )
        #expect(outcome == .insufficientData(completeDays: 0, weightSpanDays: 14))
    }

    @Test func weightsMustCoverTwoWeeks() {
        let outcome = EnergyCalibration.estimate(
            intakes: Self.intakes(days: 14, kcal: 2000), weights: Self.weights(from: 80, to: 79.5, span: 10),
            formulaTdee: 2273, today: Self.today
        )
        #expect(outcome == .insufficientData(completeDays: 14, weightSpanDays: 10))
    }

    @Test func aberrantEstimateIsRejected() {
        // 800 kcal par jour journalisées pour une perte de 0,5 kg / semaine : journal incomplet.
        let outcome = EnergyCalibration.estimate(
            intakes: Self.intakes(days: 14, kcal: 800), weights: Self.weights(from: 80, to: 79, span: 14),
            formulaTdee: 2273, today: Self.today
        )
        guard case let .implausible(observed) = outcome else { Issue.record("\(outcome)"); return }
        #expect(abs(observed - 1350) < 0.5)
    }

    @Test func adjustmentMovesHalfway() {
        let first = EnergyCalibration.nextAdjustment(current: 0, formulaTdee: 2273, observedTdee: 2550)
        #expect(abs(first - 138.5) < 0.001)
        let second = EnergyCalibration.nextAdjustment(current: first, formulaTdee: 2273, observedTdee: 2550)
        #expect(abs(second - 207.75) < 0.001)
    }

    @Test func adjustmentStepIsCapped() {
        #expect(EnergyCalibration.nextAdjustment(current: 0, formulaTdee: 2000, observedTdee: 3000) == 150)
        #expect(EnergyCalibration.nextAdjustment(current: 0, formulaTdee: 3000, observedTdee: 2000) == -150)
    }

    @Test func adjustmentTotalIsCapped() {
        #expect(EnergyCalibration.nextAdjustment(current: 550, formulaTdee: 2000, observedTdee: 3000) == 600)
    }

    @MainActor
    @Test func intakesFromPlansKeepBestLoggedDay() throws {
        let container = try ShreddishStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let targets = try NutritionCalculator.targets(for: NutritionCalculatorTests.man)
        let start = LocalDay(year: 2026, month: 11, day: 11)
        let old = try PlanStore.saveWeek(try Fixture.week(), startDay: start, targets: targets, createdAt: .now, in: context)
        // Ancien planning, jour 3 : tout journalisé. Jour 0 : partiel.
        for meal in old.sortedDays[3].meals { meal.setStatus(.eaten, at: .now) }
        old.sortedDays[0].sortedMeals[0].setStatus(.eaten, at: .now)
        // Nouveau planning dès le jour 3 : jour 3 journalisé archivé, nouveau jour 3 sans rien.
        try PlanStore.saveWeek(
            try Fixture.week(), startDay: start.adding(days: 3), targets: targets, createdAt: .now.addingTimeInterval(1), in: context
        )

        let intakes = EnergyCalibration.intakes(from: try context.fetch(FetchDescriptor<DayPlan>()))
        let day3 = try #require(intakes.first { $0.day == start.adding(days: 3) })
        #expect(day3.isComplete)
        #expect(day3.kcal == 2208)
        #expect(intakes.first { $0.day == start }?.isComplete == false)
        #expect(Set(intakes.map(\.day)).count == intakes.count)
    }

    @Test func activeEnergyReplacesTheActivityFactorWithoutDoubleCounting() {
        // BMR 1 700, 500 kcal actives : 1 870 + 425 = 2 295, quelle que soit l'activité déclarée.
        let observed = EnergyCalibration.activityTdee(bmr: 1700, averageActiveKcal: 500, formulaTdee: 2600)
        #expect(observed.map { abs($0 - 2295) < 0.01 } == true)
        #expect(EnergyCalibration.activityTdee(bmr: 1700, averageActiveKcal: nil, formulaTdee: 2600) == nil)
        // Montre portée une heure par jour : estimation absurde, ignorée.
        #expect(EnergyCalibration.activityTdee(bmr: 1700, averageActiveKcal: 5, formulaTdee: 3500) == nil)
        // Pas et plafonds habituels : 150 kcal au plus par semaine.
        let step = EnergyCalibration.nextAdjustment(current: 0, formulaTdee: 2600, observedTdee: 2295)
        #expect(step == -150)
    }

    @Test func activeEnergyNeedsTenOfTheLastFourteenDays() {
        let today = LocalDay(key: 20_261_130)
        let three = Dictionary(uniqueKeysWithValues: (1...3).map { (today.adding(days: -$0), 600.0) })
        #expect(EnergyCalibration.averageActiveKcal(daily: three, today: today) == nil)
        var ten = Dictionary(uniqueKeysWithValues: (1...10).map { (today.adding(days: -$0), 500.0) })
        ten[today] = 2000 // jour en cours, incomplet : ignoré
        #expect(EnergyCalibration.averageActiveKcal(daily: ten, today: today) == 500)
    }
}
