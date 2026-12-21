import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

@MainActor
struct DataExportTests {
    /// FR-1714 : mensurations complètes, ingrédients et macros des repas, écarts, recettes.
    @Test func exportCoversMeasurementsIngredientsAndMacros() throws {
        let container = try ShreddishStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let start = LocalDay(year: 2026, month: 11, day: 23)
        let targets = try NutritionCalculator.targets(for: NutritionCalculatorTests.man)
        let plan = try PlanStore.saveWeek(try Fixture.week(), startDay: start, targets: targets, createdAt: .now, in: context)
        let day = try #require(plan.sortedDays.first)
        day.extras.append(ExtraEntry(
            name: "Carré de chocolat", quantityLabel: "10 g",
            macros: MacroTotals(kcal: 55, proteinG: 1, carbsG: 5, fatG: 3.5), loggedAt: .now
        ))
        let measure = BodyMeasurement(day: start, recordedAt: .now)
        measure.waistCm = 82
        measure.chestCm = 100
        measure.armCm = 35
        measure.thighCm = 55
        context.insert(measure)
        context.insert(SavedRecipe(meal: meal(name: "Poulet riz"), savedAt: .now))
        context.insert(WaterEntry(day: start, ml: 330, at: .now))
        try context.save()

        let data = try DataExport.data(in: context)
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        // Spec 034 : eau bue saisie dans l'app.
        let water = try #require(json["water"] as? [[String: Any]])
        #expect(water.first?["day"] as? String == "2026-11-23")
        #expect(water.first?["ml"] as? Int == 330)

        let measurements = try #require(json["measurements"] as? [[String: Any]])
        #expect(measurements.first?["day"] as? String == "2026-11-23")
        #expect(measurements.first?["chestCm"] as? Double == 100)
        #expect(measurements.first?["armCm"] as? Double == 35)
        #expect(measurements.first?["thighCm"] as? Double == 55)
        #expect(measurements.first?["hipsCm"] is NSNull)

        let plans = try #require(json["plans"] as? [[String: Any]])
        let days = try #require(plans.first?["days"] as? [[String: Any]])
        let firstMeal = try #require((days.first?["meals"] as? [[String: Any]])?.first)
        #expect((firstMeal["ingredients"] as? [[String: Any]])?.isEmpty == false)
        #expect((firstMeal["macros"] as? [String: Any])?["proteinG"] is Double)
        let extra = try #require((days.first?["extras"] as? [[String: Any]])?.first)
        #expect((extra["macros"] as? [String: Any])?["kcal"] as? Double == 55)
        #expect((plans.first?["targets"] as? [String: Any])?["kcal"] as? Int == targets.targetKcal)

        let recipe = try #require((json["recipes"] as? [[String: Any]])?.first)
        #expect((recipe["ingredients"] as? [[String: Any]])?.first?["name"] as? String == "Riz")
        #expect((recipe["macros"] as? [String: Any])?["kcal"] as? Double == 500)
    }
}
