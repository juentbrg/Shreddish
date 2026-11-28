import Foundation
import Testing
@testable import ShreddishCore

@MainActor
struct ReviewPromptTests {
    @Test func asksAfterEnoughTrackedDaysThenWaits() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(!ReviewPrompt.shouldAsk(trackedDays: 4, lastAskedAt: nil, now: now))
        #expect(ReviewPrompt.shouldAsk(trackedDays: 5, lastAskedAt: nil, now: now))
        #expect(!ReviewPrompt.shouldAsk(trackedDays: 30, lastAskedAt: now.addingTimeInterval(-119 * 86_400), now: now))
        #expect(ReviewPrompt.shouldAsk(trackedDays: 30, lastAskedAt: now.addingTimeInterval(-120 * 86_400), now: now))
    }

    @Test func countsDistinctDaysWithAnEatenMeal() throws {
        let container = try ShreddishStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let targets = try NutritionCalculator.targets(for: NutritionCalculatorTests.man)
        let plan = try PlanStore.saveWeek(
            try Fixture.week(), startDay: LocalDay(year: 2026, month: 11, day: 23), targets: targets, createdAt: .now, in: context
        )
        let days = plan.sortedDays
        for meal in days[0].sortedMeals { meal.setStatus(.eaten, at: .now) }
        days[1].sortedMeals.first?.setStatus(.eaten, at: .now)
        days[2].sortedMeals.first?.setStatus(.skipped, at: .now)
        try context.save()
        #expect(ReviewPrompt.trackedDays(in: context) == 2)
    }
}
