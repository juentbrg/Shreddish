import Foundation
import Testing
@testable import ShreddishCore

/// Rappels (spec 016).
struct NotificationPlannerTests {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }()
    let today = LocalDay(year: 2026, month: 11, day: 19)

    func at(_ day: LocalDay, _ hour: Int, _ minute: Int = 0) -> Date {
        day.startDate(calendar: calendar).addingTimeInterval(TimeInterval((hour * 60 + minute) * 60))
    }

    func slot(_ day: LocalDay, _ order: Int, _ time: String?, status: MealStatus = .planned) -> ReminderInput.MealSlot {
        .init(day: day, order: order, time: time, name: "Poulet riz", typeLabel: "Déjeuner", status: status)
    }

    func plan(start: LocalDay, sessions: [PrepSessionDTO] = [], unchecked: Int = 0) -> ReminderInput.PlanSlot {
        .init(startDay: start, endDay: start.adding(days: 6), prepSessions: sessions, uncheckedItems: unchecked)
    }

    func reminders(
        _ settings: NotificationSettings = NotificationSettings(), meals: [ReminderInput.MealSlot] = [],
        plans: [ReminderInput.PlanSlot] = [], weighed: Set<LocalDay> = [], now: Date
    ) -> [PlannedReminder] {
        NotificationPlanner.reminders(
            settings: settings, input: ReminderInput(meals: meals, plans: plans, weighedDays: weighed),
            now: now, calendar: calendar
        )
    }

    @Test func plannedFutureMealsOnly() {
        var settings = NotificationSettings()
        settings.weighInEnabled = false
        settings.planNextEnabled = false
        let meals = [
            slot(today, 0, "08:00"), slot(today, 1, "12:30"), slot(today, 2, "19:00", status: .eaten),
            slot(today, 3, nil), slot(today.adding(days: 8), 0, "12:30"),
        ]
        let result = reminders(settings, meals: meals, now: at(today, 10))
        #expect(result.map(\.id) == ["meal-20261119-1"])
        #expect(result.first?.date == at(today, 12, 30))
        #expect(result.first?.title == "Déjeuner · 12:30")
        #expect(result.first?.order == 1)
    }

    /// Changement d'heure (29 mars 2026, Paris) : rappel à l'heure murale, pas une heure plus tard.
    @Test func daylightSavingDayKeepsWallClockTime() throws {
        var settings = NotificationSettings()
        settings.weighInEnabled = false
        settings.planNextEnabled = false
        settings.mealLeadMinutes = 0
        let day = LocalDay(year: 2026, month: 3, day: 29)
        let result = reminders(settings, meals: [slot(day, 1, "12:30")], now: day.startDate(calendar: calendar))
        let parts = calendar.dateComponents([.hour, .minute], from: try #require(result.first).date)
        #expect(parts.hour == 12 && parts.minute == 30)
    }

    @Test func mealLeadTimeIsApplied() {
        var settings = NotificationSettings()
        settings.mealLeadMinutes = 15
        settings.weighInEnabled = false
        settings.planNextEnabled = false
        let result = reminders(settings, meals: [slot(today, 1, "12:30")], now: at(today, 10))
        #expect(result.first?.date == at(today, 12, 15))
        #expect(result.first?.title == "Déjeuner" + String(localized: " dans \(15) min", bundle: CoreResources.bundle) + " · 12:30")
    }

    @Test func weighInSkipsWeighedDaysAndPastTimes() {
        var settings = NotificationSettings()
        settings.mealsEnabled = false
        let result = reminders(settings, weighed: [today.adding(days: 1)], now: at(today, 9))
        let days = result.filter { $0.kind == .weighIn }.map(\.id)
        #expect(days.count == 5)
        #expect(!days.contains("weighin-20261119"))
        #expect(!days.contains("weighin-20261120"))
    }

    @Test func planNextTheDayBeforeTheLastPlanEnds() {
        var settings = NotificationSettings()
        settings.weighInEnabled = false
        let plans = [plan(start: today.adding(days: -4)), plan(start: today.adding(days: -10))]
        let result = reminders(settings, plans: plans, now: at(today, 9))
        let reminder = result.first { $0.kind == .planNext }
        #expect(reminder?.date == at(today.adding(days: 1), 18))
        #expect(reminder?.title == String(localized: "Ton planning se termine demain", bundle: CoreResources.bundle))
    }

    @Test func planNextOnLastDayWhenTheDayBeforeIsPast() {
        var settings = NotificationSettings()
        settings.weighInEnabled = false
        let result = reminders(settings, plans: [plan(start: today.adding(days: -6))], now: at(today, 9))
        #expect(result.first { $0.kind == .planNext }?.date == at(today, 18))
    }

    @Test func recapOnTheEveningOfTheLastPlannedDay() {
        var settings = NotificationSettings()
        settings.weighInEnabled = false
        let result = reminders(settings, plans: [plan(start: today.adding(days: -2))], now: at(today, 9))
        let recap = result.first { $0.kind == .recap }
        #expect(recap?.id == "recap-20261123")
        #expect(recap?.date == at(today.adding(days: 4), 20))
        #expect(reminders(settings, plans: [plan(start: today.adding(days: -6))], now: at(today, 21)).allSatisfy { $0.kind != .recap })
    }

    @Test func prepAndShoppingOnTheirDays() {
        var settings = NotificationSettings()
        settings.weighInEnabled = false
        settings.planNextEnabled = false
        let start = today.adding(days: 2)
        let session = PrepSessionDTO(index: 0, dayOffset: 0, title: "Poulet et riz", durationMinutes: 60, steps: [])
        let result = reminders(settings, plans: [plan(start: start, sessions: [session], unchecked: 3)], now: at(today, 9))
        #expect(result.map(\.kind) == [.prep, .shopping])
        #expect(result.allSatisfy { $0.date == at(start, 10) })
        #expect(result.last?.body == String(localized: "\(3) articles à acheter sur ta liste.", bundle: CoreResources.bundle))
        #expect(result.first?.dayKey == start.key)
    }

    @Test func everythingOffMeansNoReminder() {
        var settings = NotificationSettings()
        settings.mealsEnabled = false
        settings.weighInEnabled = false
        settings.planNextEnabled = false
        settings.prepEnabled = false
        settings.shoppingEnabled = false
        settings.recapEnabled = false
        #expect(!settings.anyEnabled)
        #expect(reminders(settings, meals: [slot(today, 1, "12:30")], plans: [plan(start: today, unchecked: 2)], now: at(today, 6))
            .isEmpty)
    }

    @Test func settingsDecodeWithMissingFields() throws {
        let decoded = try JSONDecoder().decode(NotificationSettings.self, from: Data(#"{"mealsEnabled":false}"#.utf8))
        #expect(!decoded.mealsEnabled)
        #expect(decoded.weighInMinutes == 8 * 60)
    }
}

/// Rappels pour boire (spec 034, FR-3407) : dans la place laissée par les rappels du planning.
extension NotificationPlannerTests {
    func hydration(enabled: Bool = true, drunk: Int = 0, snoozed: Date? = nil) -> HydrationInput {
        var settings = HydrationSettings()
        settings.enabled = enabled
        return HydrationInput(settings: settings, goalTodayMl: 2400, goalLaterMl: 2400, drunkTodayMl: drunk, snoozedUntil: snoozed)
    }

    func withWater(_ meals: [ReminderInput.MealSlot], hydration: HydrationInput?, now: Date) -> [PlannedReminder] {
        var settings = NotificationSettings()
        settings.weighInEnabled = false
        settings.planNextEnabled = false
        return NotificationPlanner.reminders(
            settings: settings, input: ReminderInput(meals: meals, plans: [], weighedDays: []), hydration: hydration,
            now: now, calendar: calendar
        )
    }

    @Test func hydrationOffAddsNothing() {
        let result = withWater([slot(today, 0, "12:30")], hydration: hydration(enabled: false), now: at(today, 7))
        #expect(result.map(\.kind) == [.meal])
        #expect(withWater([], hydration: nil, now: at(today, 7)).isEmpty)
    }

    @Test func hydrationTodayAndTomorrowAroundMeals() {
        let result = withWater([slot(today, 0, "09:30")], hydration: hydration(), now: at(today, 7)).filter { $0.kind == .hydration }
        // 9 rappels par jour (2,4 L, verres de 250 ml), aujourd'hui et demain ; celui de 09:22 décalé après le repas.
        #expect(result.count == 18)
        #expect(result.first?.date == at(today, 9, 50))
        #expect(result.first?.id == "hydration-20261119-590")
        #expect(result.allSatisfy { $0.date < at(today.adding(days: 2), 0) })
        #expect(result.first?.title == String(localized: "C'est le moment de boire", bundle: CoreResources.bundle))
    }

    @Test func mealsFirstWithinThePendingBudget() {
        // 58 repas à venir sur 7 jours : il reste 2 places pour l'eau, les plus proches.
        let meals = (0..<7).flatMap { offset in
            (0..<9).map { order in slot(today.adding(days: offset), order, String(format: "%02d:00", 8 + order)) }
        }.prefix(58)
        let result = withWater(Array(meals), hydration: hydration(), now: at(today, 7))
        #expect(result.count == NotificationPlanner.maxReminders)
        #expect(result.filter { $0.kind == .meal }.count == 58)
        let water = result.filter { $0.kind == .hydration }
        #expect(water.count == 2)
        #expect(water.map(\.date) == water.map(\.date).sorted())
    }

    @Test func hydrationGoalReachedOrSnoozed() {
        let reached = withWater([], hydration: hydration(drunk: 2400), now: at(today, 10))
        #expect(reached.allSatisfy { $0.dayKey == today.adding(days: 1).key })
        let snoozed = withWater([], hydration: hydration(drunk: 0, snoozed: at(today, 10, 30)), now: at(today, 10))
        #expect(snoozed.first?.date == at(today, 10, 30))
    }
}

/// Pastille de l'icône (spec 016, FR-1615).
struct ReminderBadgeTests {
    let base = NotificationPlannerTests()

    private func planned(_ id: String, _ kind: ReminderKind, _ hour: Int) -> PlannedReminder {
        PlannedReminder(id: id, kind: kind, date: base.at(base.today, hour), title: "", body: "")
    }

    private func delivered(_ id: String, _ kind: ReminderKind, _ hour: Int) -> DeliveredReminder {
        DeliveredReminder(id: id, kind: kind, date: base.at(base.today, hour))
    }

    @Test func everyArrivalRaisesTheBadge() {
        // Ordre d'entrée quelconque : l'eau arrive après les repas dans la liste, pas dans la journée.
        let list = [
            planned("meal-1", .meal, 8), planned("weighin", .weighIn, 8), planned("meal-2", .meal, 13), planned("meal-3", .meal, 20),
            planned("water-1", .hydration, 10), planned("water-2", .hydration, 15),
        ]
        #expect(NotificationPlanner.badges(for: list, waiting: []) == [
            "meal-1": 2, "weighin": 2, "water-1": 3, "meal-2": 4, "water-2": 4, "meal-3": 5,
        ])
    }

    @Test func badgesContinueFromWhatIsWaiting() {
        let badges = NotificationPlanner.badges(
            for: [planned("water-2", .hydration, 15), planned("meal-3", .meal, 20)], waiting: ["meal-2", "hydration"]
        )
        #expect(badges == ["water-2": 2, "meal-3": 3])
    }

    /// Vus à l'ouverture, repas notés et pesée faite (action, montre) : plus en attente.
    @Test func onlyUnseenAndUnhandledRemindersWait() {
        let day = base.today
        let input = ReminderInput(
            meals: [base.slot(day, 0, "08:00"), base.slot(day, 1, "12:30", status: .eaten), base.slot(day, 2, "16:00")],
            plans: [], weighedDays: [day]
        )
        let list = [
            delivered("meal-\(day.key)-0", .meal, 8), delivered("weighin-\(day.key)", .weighIn, 11),
            delivered("meal-\(day.key)-1", .meal, 12), delivered("hydration-\(day.key)-840", .hydration, 14),
            delivered("hydration-\(day.key)-900", .hydration, 15), delivered("meal-\(day.key)-2", .meal, 16),
        ]
        let waiting = NotificationPlanner.waiting(list, seenAt: base.at(day, 9), input: input)
        #expect(waiting == ["meal-\(day.key)-2", "hydration"])
        #expect(NotificationPlanner.waiting(list, seenAt: base.at(day, 17), input: input).isEmpty)
    }

    /// Identifiants des vrais rappels reconnus une fois arrivés.
    @Test func realRemindersAreRecognisedOnceDelivered() throws {
        let day = base.today
        let meals = [base.slot(day, 1, "12:30")]
        let all = base.reminders(meals: meals, now: base.at(day, 7))
        let today = all.filter { $0.date < base.at(day, 23) }
        #expect(today.map(\.kind) == [.weighIn, .meal])
        let arrived = today.map { DeliveredReminder(id: $0.id, kind: $0.kind, date: $0.date) }
        let input = ReminderInput(meals: meals, plans: [], weighedDays: [])
        let waiting = NotificationPlanner.waiting(arrived, seenAt: base.at(day, 7), input: input)
        #expect(waiting.count == 2)
        #expect(NotificationPlanner.badges(for: all, waiting: [])[today[1].id] == waiting.count)
    }
}
