import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

/// Suivi des progrès (spec 017, FR-1708).
struct ProgressTests {
    let today = LocalDay(year: 2026, month: 11, day: 20)

    @Test func monthlyReportSummarizesTheLast30Days() {
        let weights = [
            WeightPoint(day: today.adding(days: -40), weightKg: 85),
            WeightPoint(day: today.adding(days: -28), weightKg: 82),
            WeightPoint(day: today, weightKg: 80.5),
        ]
        let measures: [(day: LocalDay, waist: Double?)] = [(today.adding(days: -20), 90), (today, 87.5)]
        let meals: [(day: LocalDay, status: MealStatus)] = [
            (today, .eaten), (today, .eaten), (today, .skipped), (today.adding(days: -1), .planned),
        ]
        let report = MonthlyReport.make(today: today, weights: weights, measurements: measures, meals: meals)
        #expect(report.weightChange == -1.5)
        #expect(report.waistChange == -2.5)
        #expect(report.adherence == 0.5)
        #expect(report.weighIns == 2)
    }

    @Test func curveIsNormalizedWithoutKilos() {
        let today = LocalDay(key: 20_261_130)
        let weights = [
            WeightPoint(day: today.adding(days: -29), weightKg: 82), WeightPoint(day: today.adding(days: -14), weightKg: 81),
            WeightPoint(day: today, weightKg: 80),
        ]
        let curve = MonthlyReport.make(today: today, weights: weights, measurements: [], meals: []).curve
        #expect(curve.map(\.x) == [0, 15.0 / 29, 1])
        #expect(curve.first?.y == 1 && curve.last?.y == 0)
        #expect(curve.allSatisfy { (0...1).contains($0.y) })
        // 200 g d'écart : courbe presque plate, pas un précipice.
        let flat = MonthlyReport.make(
            today: today, weights: [WeightPoint(day: today.adding(days: -2), weightKg: 80.2), WeightPoint(day: today, weightKg: 80)],
            measurements: [], meals: []
        ).curve
        #expect(abs((flat.first?.y ?? 0) - (flat.last?.y ?? 0) - 0.2) < 0.001)
    }

    @Test func singleWeighInHasNoChange() {
        let report = MonthlyReport.make(today: today, weights: [WeightPoint(day: today, weightKg: 80)], measurements: [], meals: [])
        #expect(report.weightChange == nil)
        #expect(report.adherence == nil)
    }

    @MainActor @Test func measurementsAndPhotosArePersisted() throws {
        let container = try ShreddishStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let entry = BodyMeasurement(day: today, recordedAt: .now)
        #expect(entry.isEmpty)
        entry.waistCm = 88
        context.insert(entry)
        context.insert(ProgressPhoto(day: today, pose: "front", imageData: Data([1, 2, 3]), createdAt: .now))
        try context.save()
        #expect(try context.fetch(FetchDescriptor<BodyMeasurement>()).first?.waistCm == 88)
        #expect(try context.fetch(FetchDescriptor<ProgressPhoto>()).first?.imageData == Data([1, 2, 3]))
    }
}

/// « Repas suivis sur 30 jours » : tous les plannings lus, un seul exemplaire par jour.
@MainActor
struct TrackedMealsTests {
    @Test func regeneratedDayIsCountedOnce() throws {
        let (container, context, targets) = try PlanStoreTests.setup()
        _ = container
        let start = PlanStoreTests.start
        let first = try PlanStore.saveWeek(try Fixture.week(), startDay: start, targets: targets, createdAt: .now, in: context)
        let started = try #require(first.sortedDays.first { $0.day == start.adding(days: 1) })
        started.sortedMeals[0].setStatus(.eaten, at: .now)
        try context.save()
        // Nouvelle période le lendemain : ce jour gardé dans l'historique, puis recopié (repas coché repris).
        _ = try PlanStore.saveWeek(
            try Fixture.week(), startDay: start.adding(days: 1), targets: targets, createdAt: .now.addingTimeInterval(60),
            today: start.adding(days: 1), in: context
        )
        let plans = try context.fetch(FetchDescriptor<WeeklyPlan>())
        let today = start.adding(days: 1)
        let naive = plans.flatMap(\.days).filter { $0.day <= today }.flatMap(\.meals)
        #expect(naive.count > 8)
        let meals = MonthlyReport.trackedMeals(plans: plans, through: today)
        #expect(meals.count == 8)
        #expect(meals.filter { $0.status == .eaten }.count == 1)
    }

    @Test func activePlanWinsOverANewerArchive() {
        let day = LocalDay(year: 2026, month: 11, day: 20)
        let meals = MonthlyReport.trackedMeals([
            PlannedDayMeals(day: day, statuses: [.planned, .planned], isCurrent: false, createdAt: .now),
            PlannedDayMeals(day: day, statuses: [.eaten], isCurrent: true, createdAt: .distantPast),
            PlannedDayMeals(day: day.adding(days: 1), statuses: [.planned], isCurrent: true, createdAt: .now),
        ], through: day)
        #expect(meals.map(\.status) == [.eaten])
    }
}
