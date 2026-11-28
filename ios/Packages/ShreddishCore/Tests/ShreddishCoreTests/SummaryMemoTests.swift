import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

/// Ticket mémorisé : recalculé dès qu'une quantité change, même loin dans le JSON des ingrédients.
@MainActor
struct SummaryMemoTests {
    @Test func memoizedSummaryFollowsIngredientChanges() throws {
        let container = try ShreddishStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let targets = try NutritionCalculator.targets(for: NutritionCalculatorTests.man)
        let plan = try PlanStore.saveWeek(
            try Fixture.week(), startDay: LocalDay(year: 2026, month: 11, day: 23), targets: targets, createdAt: .now, in: context
        )
        let first = PlanStore.fullShoppingSummary(for: plan, in: context)
        #expect(PlanStore.fullShoppingSummary(for: plan, in: context) == first)
        let meal = try #require(plan.sortedDays.first?.sortedMeals.first)
        var ingredients = meal.ingredients
        let last = ingredients.count - 1
        ingredients[last].quantity *= 3
        meal.ingredientsData = try JSONEncoder().encode(ingredients)
        #expect(PlanStore.fullShoppingSummary(for: plan, in: context).checkoutEur > first.checkoutEur)
    }
}
