import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

/// Journal après coup (2026-12-20, FR-018c/d) : jours passés atteignables d'un planning à l'autre, repas restants
/// marqués sautés, stock et courses suivantes à jour.
@MainActor
struct JournalRetroTests {
    // Semaine du 11 au 17 novembre, puis semaine suivante déjà créée (18 au 24), aujourd'hui le 18.
    // swiftlint:disable:next large_tuple
    private func twoWeeks() throws -> (ModelContainer, ModelContext, WeeklyPlan, WeeklyPlan) {
        let (container, context, targets) = try PlanStoreTests.setup()
        let first = try PlanStore.saveWeek(
            try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
        )
        let second = try PlanStore.saveWeek(
            try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 7), targets: targets,
            createdAt: .now.addingTimeInterval(60), in: context
        )
        return (container, context, first, second)
    }

    @Test func previousWeekStaysReachableFromTheJournal() throws {
        let (container, context, first, second) = try twoWeeks()
        _ = container
        let today = second.startDay
        let plans = try context.fetch(FetchDescriptor<WeeklyPlan>())
        let days = PlanStore.journalDays(plans, today: today)
        #expect(days.count == 14)
        #expect(days.first?.plan?.id == first.id)
        #expect(days.first?.day == today.adding(days: -7))
        #expect(days.last?.plan?.id == second.id)
        // Deux semaines plus tard : plus rien de la première.
        let later = PlanStore.journalDays(plans, today: today.adding(days: 14))
        #expect(later.allSatisfy { $0.plan?.id == second.id })
    }

    /// Semaine suivante déjà planifiée (FR-018f) : ses jours suivent ceux de la semaine en cours.
    @Test func nextWeekFollowsTheCurrentOne() throws {
        let (container, context, first, second) = try twoWeeks()
        _ = container
        // Archivé par `twoWeeks` (deuxième semaine créée le 18) : ici, les deux semaines sont en cours.
        first.isCurrent = true
        let plans = try context.fetch(FetchDescriptor<WeeklyPlan>())
        let days = PlanStore.journalDays(plans, today: first.startDay.adding(days: 1))
        #expect(days.map { $0.plan?.id } == Array(repeating: first.id, count: 7) + Array(repeating: second.id, count: 7))
        #expect(days.last?.day == second.endDay)
        // Barre de semaine : chaque semaine ne montre que ses jours.
        let weeks = PlanStore.browsableWeeks(active: plans, history: [])
        #expect(PlanStore.stripDays(of: first, weeks: weeks, journal: days).map(\.dayKey) == first.sortedDays.map(\.dayKey))
        #expect(PlanStore.stripDays(of: second, weeks: weeks, journal: days).map(\.dayKey) == second.sortedDays.map(\.dayKey))
        #expect(PlanStore.week(of: second.startDay, in: weeks)?.id == second.id)
        // Jour libre après la dernière semaine : rangé avec elle ; avant la première : avec la première.
        let after = DayPlan(day: second.endDay.adding(days: 3), offset: 0), before = DayPlan(day: first.startDay.adding(days: -2), offset: 0)
        #expect(PlanStore.stripDays(of: second, weeks: weeks, journal: days + [after]).last === after)
        #expect(PlanStore.stripDays(of: first, weeks: weeks, journal: [before] + days).first === before)
    }

    /// Semaine finie (FR-018e) : aujourd'hui libre, écart noté, gardé le lendemain, exporté, repris par un planning.
    @Test func dayWithoutPlanTakesExtrasThenJoinsANewPlan() throws {
        let (container, context, _, second) = try twoWeeks()
        _ = container
        let today = second.endDay.adding(days: 14)
        func journal(_ day: LocalDay) throws -> [DayPlan] {
            PlanStore.ensureFreeDay(today: day, in: context)
            return PlanStore.journalDays(
                try context.fetch(FetchDescriptor<WeeklyPlan>()), free: PlanStore.freeDays(in: context), today: day
            )
        }
        // Jour resté vide : supprimé le lendemain.
        #expect(try journal(today.adding(days: -1)).last?.day == today.adding(days: -1))
        let days = try journal(today)
        #expect(days.count == 8)
        let free = try #require(days.last)
        #expect(free.day == today && free.plan == nil)
        #expect(PlanStore.freeDays(in: context).count == 1)
        free.extras.append(ExtraEntry(
            name: "Pomme", quantityLabel: nil, macros: MacroTotals(kcal: 80, proteinG: 0, carbsG: 20, fatG: 0), loggedAt: .now
        ))
        try context.save()
        #expect(free.actualTotals.kcal == 80)
        #expect(try journal(today.adding(days: 1)).suffix(2).map(\.day) == [today, today.adding(days: 1)])

        let json = try #require(try JSONSerialization.jsonObject(with: DataExport.data(in: context)) as? [String: Any])
        let exported = try #require(json["daysWithoutPlan"] as? [[String: Any]])
        #expect(exported.count == 1)
        #expect((exported.first?["extras"] as? [[String: Any]])?.first?["name"] as? String == "Pomme")

        let targets = try #require(second.targets)
        let next = try PlanStore.saveWeek(try Fixture.week(), startDay: today, targets: targets, createdAt: .now, in: context)
        #expect(next.day(today)?.extras.map(\.name) == ["Pomme"])
        #expect(!PlanStore.freeDays(in: context).contains { $0.day == today })
        #expect(try context.fetchCount(FetchDescriptor<ExtraEntry>()) == 1)
    }

    @Test func remainingMealsOfAPastDayAreSkippedThenRestored() throws {
        let (container, context, first, _) = try twoWeeks()
        _ = container
        let day = try #require(first.sortedDays.last)
        let meals = day.sortedMeals
        meals[0].setStatus(.eaten, at: .now)
        let skipped = PlanStore.skipRemaining(in: day, at: .now)
        #expect(skipped.count == meals.count - 1)
        #expect(day.sortedMeals.map(\.status) == [.eaten] + Array(repeating: .skipped, count: meals.count - 1))
        #expect(PlanStore.skipRemaining(in: day, at: .now).isEmpty)
        // Bilan : le jour compte 1 mangé sur 4.
        let tracked = MonthlyReport.trackedMeals(plans: try context.fetch(FetchDescriptor<WeeklyPlan>()), through: day.day)
            .filter { $0.day == day.day }
        #expect(tracked.filter { $0.status == .eaten }.count == 1)
        #expect(tracked.filter { $0.status == .skipped }.count == meals.count - 1)
        for meal in skipped { meal.setStatus(.planned, at: .now) }
        #expect(day.sortedMeals.filter { $0.status == .planned }.count == meals.count - 1)
    }

    /// Cheat meal la veille d'un planning déjà créé : repas sautés après coup, leurs ingrédients achetés reviennent
    /// au stock du planning suivant et ses courses baissent, même liste précédente validée.
    @Test func skippingAPastDayReturnsItsIngredientsToTheNextPlan() throws {
        let (container, context, first, second) = try twoWeeks()
        _ = container
        for item in first.shoppingItems { item.isChecked = true }
        PlanStore.validatePastShopping(today: second.startDay, in: context)
        #expect(PlanStore.isShoppingValidated(first, in: context))
        PlanStore.rebuildFollowingShoppingList(after: first, in: context)
        func stock() -> [String: Double] {
            Dictionary(PlanStore.carriedStock(for: second, in: context).map { (TextNormalizer.singular($0.name), $0.quantity) },
                       uniquingKeysWith: +)
        }
        let stockBefore = stock()
        let toBuyBefore = second.shoppingItems.reduce(0) { $0 + $1.totalQuantity }

        // Les deux derniers jours, rien de suivi : tout sauté d'un coup.
        for day in first.sortedDays.suffix(2) { PlanStore.skipRemaining(in: day, at: .now) }
        PlanStore.loggingChanged(in: first, in: context)

        let stockAfter = stock()
        #expect(stockAfter.contains { name, quantity in quantity > (stockBefore[name] ?? 0) })
        #expect(stockAfter.allSatisfy { name, quantity in quantity >= (stockBefore[name] ?? 0) })
        let toBuyAfter = second.shoppingItems.reduce(0) { $0 + $1.totalQuantity }
        #expect(toBuyAfter < toBuyBefore)
        // Sans planning suivant (génération d'une nouvelle semaine) : même stock rendu.
        let generation = PlanStore.carriedStock(before: second.startDay, through: second.endDay, declared: [], in: context)
        #expect(generation.reduce(0) { $0 + $1.quantity } == stockAfter.values.reduce(0, +))
        // Liste précédente figée (validée) : inchangée.
        #expect(first.shoppingItems.allSatisfy { $0.isChecked })
    }

    /// Un repas d'un jour passé encore prévu ne déclenche aucun rappel.
    @Test func pastPlannedMealsGetNoReminder() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        let today = LocalDay(year: 2026, month: 12, day: 20)
        let yesterday = today.adding(days: -1)
        let meals = [
            ReminderInput.MealSlot(day: yesterday, order: 1, time: "12:30", name: "Poulet riz", typeLabel: "Déjeuner", status: .planned),
            ReminderInput.MealSlot(day: yesterday, order: 3, time: "19:30", name: "Saumon", typeLabel: "Dîner", status: .planned),
        ]
        var settings = NotificationSettings()
        settings.weighInEnabled = false
        settings.planNextEnabled = false
        let reminders = NotificationPlanner.reminders(
            settings: settings, input: ReminderInput(meals: meals, plans: [], weighedDays: []),
            now: today.startDate(calendar: calendar).addingTimeInterval(8 * 3600), calendar: calendar
        )
        #expect(reminders.filter { $0.id.hasPrefix("meal-") }.isEmpty)
    }

    /// Ligne achetée pour des repas sautés depuis : sa part reste en stock en plus du paquet entamé (Android :
    /// `JournalWindowTest.skippedMealsLeaveTheirPurchaseInStock`).
    @Test func skippedMealsLeaveTheirPurchaseInStock() throws {
        let pasta = IngredientDTO(name: "Pâtes", quantity: 300, unit: "g", aisle: .epicerie, costEur: 0)
        let bought = try #require(ShoppingListBuilder.build(from: [pasta]).first)
        let halfPasta = IngredientDTO(name: "Pâtes", quantity: 150, unit: "g", aisle: .epicerie, costEur: 0)
        let halfLines = ShoppingListBuilder.build(from: [halfPasta])
        func stock(_ lines: [ShoppingLine], skipped: [ShoppingLine]) -> Double {
            ShoppingListBuilder.stockAfter(lines: lines, bought: [bought], carried: [], declared: [], boughtDay: 0, skipped: skipped)
                .reduce(0) { $0 + $1.ingredient.quantity }
        }
        let eaten = stock([bought], skipped: [])
        let half = stock(halfLines, skipped: halfLines)
        let skipped = stock([], skipped: [bought])
        #expect(eaten < half && half < skipped)
        #expect(skipped - eaten >= 290)
        // Article plus demandé sans repas sauté (remplacé, achat malin accepté) : pas de stock fantôme.
        #expect(stock([], skipped: []) == eaten)
    }
}
