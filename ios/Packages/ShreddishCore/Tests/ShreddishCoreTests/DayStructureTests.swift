import Foundation
import Testing
@testable import ShreddishCore

/// Spec 026 : structure de la journée choisie, plats recalés sur ses cases.
struct DayStructureTests {
    func plate(_ type: MealType, _ time: String?, _ name: String) -> MealDTO {
        meal(type, name: name, time: time)
    }

    @Test func mealsFollowTheChosenOrderAndTimes() {
        // L'IA a placé les deux collations avant le dîner.
        let meals = [
            plate(.lunch, "12:30", "Poulet riz"), plate(.snack, "16:00", "Skyr"),
            plate(.snack, "17:30", "Fruit"), plate(.dinner, "19:30", "Dahl"),
        ]
        let structured = DayStructure.apply(DayStructure.mealSnack, to: meals)
        let byTime = structured.sorted { SupplementPlacement.minutes($0.time)! < SupplementPlacement.minutes($1.time)! }
        #expect(byTime.map(\.type) == [.lunch, .snack, .dinner, .snack])
        #expect(byTime.map(\.name) == ["Poulet riz", "Skyr", "Dahl", "Fruit"])
        #expect(byTime.map { $0.time ?? "" } == ["12:30", "16:00", "19:30", "21:30"])
    }

    @Test func unmatchedTypesTakeTheRemainingSlotsInOrder() {
        let meals = [plate(.breakfast, "08:00", "Porridge"), plate(.snack, "16:00", "Skyr"),
                     plate(.dinner, "19:30", "Dahl"), plate(.snack, nil, "Fruit")]
        let structured = DayStructure.apply(DayStructure.mealSnack, to: meals)
        #expect(structured[0].type == .lunch)
        #expect(structured[0].time == "12:30")
        #expect(structured[2].time == "19:30")
    }

    @Test func differentCountKeepsMeals() {
        let meals = [plate(.lunch, "12:30", "Poulet riz")]
        #expect(DayStructure.apply(DayStructure.mealSnack, to: meals) == meals)
    }

    @Test func storedStructureRoundTripsAndClears() throws {
        let defaults = try #require(UserDefaults(suiteName: "day-structure-\(UUID().uuidString)"))
        #expect(DayStructure.stored(in: defaults) == nil)
        DayStructure.store([DaySlot(type: .dinner, minutes: 19 * 60), DaySlot(type: .lunch, minutes: 12 * 60)], in: defaults)
        #expect(DayStructure.stored(in: defaults)?.map(\.type) == [.lunch, .dinner])
        DayStructure.store(nil, in: defaults)
        #expect(DayStructure.stored(in: defaults) == nil)
    }

    @Test func validatorAppliesTheStructure() throws {
        var week = try Fixture.week()
        var limits = constraints(mealsPerDay: 4)
        limits.dayStructure = DayStructure.mealSnack
        week.days[0].meals = week.days[0].meals.map { meal in
            var meal = meal
            meal.time = nil
            return meal
        }
        let day = AIOutputValidator.validate(day: week.days[0], constraints: limits, expectedOffset: 0)
        let times = Set((day.sanitized?.meals ?? []).compactMap(\.time))
        #expect(times == ["12:30", "16:00", "19:30", "21:30"])
    }
}

/// Mode manuel : départ calé sur le nombre de repas et la fenêtre de jeûne.
struct SuggestedDayStructureTests {
    @Test func withoutFastingUsesUsualTimes() {
        let four = DayStructure.suggested(count: 4, window: nil)
        #expect(four.map(\.type) == [.breakfast, .lunch, .snack, .dinner])
        #expect(four.map(\.time) == ["08:00", "12:30", "16:30", "19:30"])
        #expect(DayStructure.suggested(count: 2, window: nil).map(\.type) == [.lunch, .dinner])
        #expect(DayStructure.suggested(count: 5, window: nil).count == 5)
    }

    @Test func withFastingStartsWithLunchInsideTheWindow() {
        let window = EatingWindow(startMinutes: 12 * 60 + 30, endMinutes: 21 * 60 + 30)
        let four = DayStructure.suggested(count: 4, window: window)
        #expect(four.map(\.type) == [.lunch, .snack, .dinner, .snack])
        #expect(four.map(\.time) == ["12:30", "15:30", "18:30", "21:30"])
        #expect(DayStructure.suggested(count: 3, window: window).map(\.type) == [.lunch, .snack, .dinner])
    }
}
