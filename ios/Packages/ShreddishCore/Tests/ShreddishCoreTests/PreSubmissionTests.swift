import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

/// Correctifs de la revue avant soumission (2026-12-30).
struct PreSubmissionTests {
    @Test func aManualDeficitNeverGoesBelowTheBasalRate() throws {
        var input = ProfileInput(
            sex: .male, age: 30, heightCm: 180, weightKg: 80, activity: .sedentary, goal: .maintain
        )
        input.calorieAdjustment = -0.30
        let targets = try NutritionCalculator.targets(for: input)
        #expect(targets.macros.kcal >= NutritionCalculator.bmr(input).rounded(.down))
        #expect(targets.warnings.contains(.floorApplied))
    }

    @Test func foodsMentioningASupplementStayFoods() {
        let owned = ["Vitamine D", "Caféine", "Multivitamines", "Protéine végétale", "Whey"]
        for food in ["Lait demi-écrémé, UHT, enrichi en vitamine D", "Cola, sucré, sans caféine", "Jus multivitamines",
                     "Protéines végétales texturées"] {
            #expect(!AIOutputValidator.isOwnedSupplement(food, owned: owned), "\(food)")
        }
        for supplement in ["Whey vanille", "Protéine whey", "Vitamine D", "Protéine végétale chocolat"] {
            #expect(AIOutputValidator.isOwnedSupplement(supplement, owned: owned), "\(supplement)")
        }
    }

    @Test func fastingDaysNeverEndAtMidnight() {
        let slots = DayStructure.suggested(count: 3, window: EatingWindow(startMinutes: 16 * 60, endMinutes: 23 * 60 + 59))
        #expect(slots.allSatisfy { $0.minutes < 24 * 60 })
    }

    @Test func theDailyBudgetFollowsThePlanLength() {
        var preferences = PromptBuilderTests.preferences
        preferences.weeklyBudgetEur = 30
        func input(_ days: Int) -> String {
            PromptBuilder.replaceMealInput(
                targets: referenceTargets, goal: .cut, preferences: preferences, dayOffset: 0, existingDayMeals: [],
                mealTypeToReplace: .lunch, avoidMealNames: [], costLimitEur: 3, budgetDays: days
            )
        }
        #expect(input(3) != input(7))
    }

    @MainActor @Test func twoScannedProductsWithTheSameNameStayApart() throws {
        let container = try ShreddishStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let day = DayPlan(day: LocalDay(year: 2026, month: 12, day: 30), offset: 0)
        context.insert(day)
        let first = QuickLog.log(
            name: "Skyr · Marque", per100g: MacroTotals(kcal: 60, proteinG: 10, carbsG: 4, fatG: 0), grams: 100, barcode: "1",
            allergens: [.milk], to: day, at: .now, in: context
        )
        let second = QuickLog.log(
            name: "Skyr · Marque", per100g: MacroTotals(kcal: 120, proteinG: 8, carbsG: 14, fatG: 3), grams: 100, barcode: "2",
            allergens: [.soy], to: day, at: .now, in: context
        )
        #expect(first.kcal == 60 && second.kcal == 120)
        #expect(QuickLog.find(name: "Skyr · Marque", barcode: "1", foodCode: nil, in: context)?.allergens == [.milk])
    }
}
