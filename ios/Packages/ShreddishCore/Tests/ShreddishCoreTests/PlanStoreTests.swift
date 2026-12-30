import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

@MainActor
struct PlanStoreTests {
    static let start = LocalDay(year: 2026, month: 11, day: 11)

    // swiftlint:disable:next large_tuple
    static func setup() throws -> (ModelContainer, ModelContext, NutritionTargets) {
        let container = try ShreddishStore.makeContainer(inMemory: true)
        let targets = try NutritionCalculator.targets(for: NutritionCalculatorTests.man)
        return (container, container.mainContext, targets)
    }

    @Test func saveWeekCreatesSevenDaysFromGenerationDay() throws {
        let (container, context, targets) = try Self.setup()
        _ = container
        let plan = try PlanStore.saveWeek(try Fixture.week(), startDay: Self.start, targets: targets, createdAt: .now, in: context)
        #expect(plan.sortedDays.count == 7)
        #expect(plan.sortedDays.first?.day == Self.start)
        #expect(plan.sortedDays.last?.day == LocalDay(year: 2026, month: 11, day: 17))
        #expect(plan.sortedDays[0].sortedMeals.map(\.type) == [.breakfast, .lunch, .snack, .dinner])
        #expect(plan.targets?.targetKcal == 2207)
        #expect(PlanStore.currentPlan(in: context)?.id == plan.id)
    }

    @Test func newWeekKeepsPreviousInHistory() throws {
        let (container, context, targets) = try Self.setup()
        _ = container
        let first = try PlanStore.saveWeek(try Fixture.week(), startDay: Self.start, targets: targets, createdAt: .now, in: context)
        let second = try PlanStore.saveWeek(
            try Fixture.week(), startDay: Self.start.adding(days: 7), targets: targets, createdAt: .now.addingTimeInterval(60), in: context
        )
        #expect(!first.isCurrent)
        #expect(second.isCurrent)
        #expect(try context.fetchCount(FetchDescriptor<WeeklyPlan>()) == 2)
    }

    @Test func shoppingListKeepsCheckedItemsAfterReplacement() throws {
        let (container, context, targets) = try Self.setup()
        _ = container
        let plan = try PlanStore.saveWeek(try Fixture.week(), startDay: Self.start, targets: targets, createdAt: .now, in: context)
        let oats = try #require(plan.shoppingItems.first { $0.key.hasPrefix("flocons avoine") })
        #expect(oats.totalQuantity == 560)
        oats.isChecked = true

        let lunch = try #require(plan.sortedDays[2].sortedMeals.first { $0.type == .lunch })
        lunch.setStatus(.eaten, at: .now)
        let replacement = try PlanStore.replaceMeal(lunch, with: meal(.lunch, name: "Pâtes thon"), in: context)
        #expect(replacement?.status == .planned)
        #expect(replacement?.order == 1)
        #expect(plan.shoppingItems.first { $0.key.hasPrefix("flocons avoine") }?.isChecked == true)
        #expect(plan.sortedDays[2].meals.count == 4)
        #expect(plan.sortedDays[3].sortedMeals[1].name.hasPrefix("Poulet riz"))
    }

    @Test func actualTotalsUseStatusesAndExtras() throws {
        let (container, context, targets) = try Self.setup()
        _ = container
        let plan = try PlanStore.saveWeek(try Fixture.week(), startDay: Self.start, targets: targets, createdAt: .now, in: context)
        let day = plan.sortedDays[0]
        let meals = day.sortedMeals
        meals[1].setStatus(.eaten, at: .now)
        meals[3].setStatus(.skipped, at: .now)
        day.extras.append(ExtraEntry(name: "Carré de chocolat", quantityLabel: nil,
                                     macros: MacroTotals(kcal: 300, proteinG: 4, carbsG: 30, fatG: 18), loggedAt: .now))
        #expect(day.actualTotals.kcal == meals[1].kcal + 300)
    }

    @Test func mealsSortedByTimeOfDay() throws {
        // Collation à 20:15 après le dîner de 19:00 : affichée après lui, même si le type la place avant.
        let day = DayPlan(day: Self.start, offset: 0)
        let meal = { (type: MealType, time: String?, order: Int) in
            Meal(dto: MealDTO(type: type, name: "\(type)-\(time ?? "nil")", ingredients: [], steps: [], prepMinutes: 0,
                              costEur: 0, kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, prepSessionRef: nil, time: time),
                 order: order)
        }
        day.meals = [meal(.lunch, "13:00", 0), meal(.snack, "15:30", 1), meal(.snack, "20:15", 2),
                     meal(.dinner, "19:00", 3), meal(.breakfast, nil, 4)]
        #expect(day.sortedMeals.map(\.name) == ["breakfast-nil", "lunch-13:00", "snack-15:30", "dinner-19:00", "snack-20:15"])
    }

    // MARK: Spec 006 : semaine à venir

    @Test func upcomingWeekTrimsOverlappingDays() throws {
        // En cours : jeudi 11 → mercredi 17 ; nouvelle semaine dimanche 15 → samedi 21.
        let (container, context, targets) = try Self.setup()
        _ = container
        let current = try PlanStore.saveWeek(try Fixture.week(), startDay: Self.start, targets: targets, createdAt: .now, in: context)
        let sunday = Self.start.adding(days: 4)
        let upcoming = try PlanStore.saveWeek(
            try Fixture.week(), startDay: sunday, targets: targets, createdAt: .now.addingTimeInterval(60),
            today: Self.start, in: context
        )
        #expect(current.isCurrent)
        #expect(upcoming.isCurrent)
        #expect(current.days.count == 4)
        #expect(current.endDay == Self.start.adding(days: 3))
        #expect(upcoming.startDay == sunday)
        #expect(PlanStore.activePlans(in: context).map(\.startDay) == [Self.start, sunday])
        #expect(PlanStore.focusPlan(PlanStore.activePlans(in: context), today: Self.start) === current)
        #expect(PlanStore.focusPlan(PlanStore.activePlans(in: context), today: sunday) === upcoming)
        // Courses de la semaine en cours : 4 jours seulement.
        let oats = try #require(current.shoppingItems.first { $0.key.hasPrefix("flocons avoine") })
        #expect(oats.totalQuantity == 4 * 80)
    }

    /// Période au milieu d'un planning : chaque morceau garde les sessions de batch cooking de ses propres jours.
    @Test func splitPlanKeepsSessionsWithTheirCookingDay() throws {
        let (container, context, targets) = try Self.setup()
        _ = container
        var week = try Fixture.week()
        week.prepSessions = [
            PrepSessionDTO(index: 0, dayOffset: 0, title: "Début", durationMinutes: 45, steps: ["Cuire"]),
            PrepSessionDTO(index: 1, dayOffset: 5, title: "Fin", durationMinutes: 60, steps: ["Cuire"]),
        ]
        let current = try PlanStore.saveWeek(week, startDay: Self.start, targets: targets, createdAt: .now, in: context)
        // Jours 2 et 3 remplacés : jours 0-1 gardés, jours 4-6 dans leur propre planning.
        var short = try Fixture.week()
        short.days = Array(short.days.prefix(2))
        _ = try PlanStore.saveWeek(
            short, startDay: Self.start.adding(days: 2), targets: targets, createdAt: .now.addingTimeInterval(60),
            today: Self.start, in: context
        )
        let tail = try #require(PlanStore.activePlans(in: context).first { $0.startDay == Self.start.adding(days: 4) })
        #expect(current.prepSessions.map(\.title) == ["Début"])
        #expect(tail.prepSessions.map(\.title) == ["Fin"])
        #expect(tail.prepSessions.map(\.dayOffset) == [1])
    }

    /// Jour de cuisine remplacé avant d'avoir eu lieu : ses repas des jours suivants retrouvent une recette complète.
    @Test func cancelledCookingDayFreesItsMeals() throws {
        let (container, context, targets) = try Self.setup()
        _ = container
        var week = try Fixture.week()
        week.prepSessions = [
            PrepSessionDTO(index: 0, dayOffset: 0, title: "Début", durationMinutes: 45, steps: ["Cuire"]),
            PrepSessionDTO(index: 1, dayOffset: 3, title: "Milieu", durationMinutes: 60, steps: ["Cuire"]),
        ]
        for day in week.days.indices {
            week.days[day].meals[0].prepSessionRef = day < 3 ? 0 : 1
            week.days[day].meals[0].steps = ["Réchauffe."]
        }
        try PlanStore.saveWeek(week, startDay: Self.start, targets: targets, createdAt: .now, in: context)
        var short = try Fixture.week()
        short.days = Array(short.days.prefix(1))
        try PlanStore.saveWeek(
            short, startDay: Self.start.adding(days: 3), targets: targets, createdAt: .now.addingTimeInterval(60), today: Self.start, in: context
        )
        func prepared(_ offset: Int) -> [Meal] {
            PlanStore.activePlans(in: context).flatMap(\.days).filter { $0.day == Self.start.adding(days: offset) }.flatMap(\.meals)
                .filter { $0.prepSessionRef != nil }
        }
        #expect(prepared(1).map(\.steps) == [["Réchauffe."]])
        #expect(prepared(4).isEmpty)
        let freed = PlanStore.activePlans(in: context).flatMap(\.days).filter { $0.day == Self.start.adding(days: 4) }.flatMap(\.meals)
        #expect(freed.filter(\.needsRecipe).count == 1)
    }

    /// Ticket de caisse saisi en fin de semaine : comparé à toute la semaine, pas à ce qu'il reste à acheter.
    @Test func receiptIsComparedWithTheWholeWeek() throws {
        let (container, context, targets) = try Self.setup()
        _ = container
        let plan = try PlanStore.saveWeek(Fixture.week(), startDay: Self.start, targets: targets, createdAt: .now, in: context)
        let whole = PlanStore.receiptEstimate(for: plan, in: context)
        for meal in plan.sortedDays.prefix(5).flatMap(\.meals) { meal.setStatus(.eaten, at: .now) }
        PlanStore.rebuildShoppingList(for: plan, in: context)
        #expect(plan.shoppingSummary.checkoutEur < whole)
        #expect(abs(PlanStore.receiptEstimate(for: plan, in: context) - whole) < 0.01)
    }

    @Test func editedMealKeepsItsNewType() throws {
        let (container, context, targets) = try Self.setup()
        _ = container
        let plan = try PlanStore.saveWeek(Fixture.week(), startDay: Self.start, targets: targets, createdAt: .now, in: context)
        let meal = try #require(plan.sortedDays.first?.sortedMeals.first { $0.type == .lunch })
        var dto = meal.dto
        dto.type = .snack
        try PlanStore.updateMeal(meal, with: dto, in: context)
        #expect(meal.type == .snack)
    }

    /// Sélecteur de semaine : semaines passées puis actives ; un planning remplacé le même jour n'apparaît pas.
    @Test func browsableWeeksListPastThenActive() throws {
        let (container, context, targets) = try Self.setup()
        _ = container
        let past = try PlanStore.saveWeek(
            try Fixture.week(), startDay: Self.start, targets: targets, createdAt: .now, today: Self.start, in: context
        )
        let nextStart = Self.start.adding(days: 7)
        let current = try PlanStore.saveWeek(
            try Fixture.week(), startDay: nextStart, targets: targets, createdAt: .now.addingTimeInterval(60),
            today: nextStart, in: context
        )
        let replaced = try PlanStore.saveWeek(
            try Fixture.week(), startDay: nextStart, targets: targets, createdAt: .now.addingTimeInterval(120),
            today: nextStart, in: context
        )
        let history = try context.fetch(FetchDescriptor<WeeklyPlan>(predicate: #Predicate { !$0.isCurrent }))
        let weeks = PlanStore.browsableWeeks(active: PlanStore.activePlans(in: context), history: history)
        #expect(!current.isCurrent)
        #expect(weeks.map(\.id) == [past.id, replaced.id])
    }

    @Test func weekStartingSameDayReplacesActivePlan() throws {
        let (container, context, targets) = try Self.setup()
        _ = container
        let first = try PlanStore.saveWeek(try Fixture.week(), startDay: Self.start, targets: targets, createdAt: .now, in: context)
        _ = try PlanStore.saveWeek(
            try Fixture.week(), startDay: Self.start, targets: targets, createdAt: .now.addingTimeInterval(60),
            today: Self.start, in: context
        )
        #expect(!first.isCurrent)
        #expect(first.days.count == 7)
        #expect(PlanStore.activePlans(in: context).count == 1)
    }

    @Test func endedPlanIsArchivedWhenNextWeekStarts() throws {
        let (container, context, targets) = try Self.setup()
        _ = container
        let first = try PlanStore.saveWeek(try Fixture.week(), startDay: Self.start, targets: targets, createdAt: .now, in: context)
        _ = try PlanStore.saveWeek(
            try Fixture.week(), startDay: Self.start.adding(days: 9), targets: targets, createdAt: .now,
            today: Self.start.adding(days: 8), in: context
        )
        #expect(!first.isCurrent)
    }
}
