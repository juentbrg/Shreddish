import Foundation

/// Réglages des rappels (spec 016), propres à l'appareil (UserDefaults, hors base).
public struct NotificationSettings: Codable, Equatable, Sendable {
    public static let leadOptions = [0, 10, 15, 30, 45, 60]

    public var mealsEnabled = true
    /// Avance sur l'heure du repas, en minutes.
    public var mealLeadMinutes = 0
    public var weighInEnabled = true
    /// Heures en minutes depuis minuit.
    public var weighInMinutes = 8 * 60
    public var planNextEnabled = true
    public var planNextMinutes = 18 * 60
    public var prepEnabled = true
    public var prepMinutes = 10 * 60
    public var shoppingEnabled = true
    public var shoppingMinutes = 10 * 60
    /// Bilan de la semaine, le soir du dernier jour planifié.
    public var recapEnabled = true
    public var recapMinutes = 20 * 60

    public init() {}

    public var anyEnabled: Bool {
        mealsEnabled || weighInEnabled || planNextEnabled || prepEnabled || shoppingEnabled || recapEnabled
    }

    // Champs ajoutés plus tard : défaut si absents.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = NotificationSettings()
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? container.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        mealsEnabled = value(.mealsEnabled, defaults.mealsEnabled)
        mealLeadMinutes = value(.mealLeadMinutes, defaults.mealLeadMinutes)
        weighInEnabled = value(.weighInEnabled, defaults.weighInEnabled)
        weighInMinutes = value(.weighInMinutes, defaults.weighInMinutes)
        planNextEnabled = value(.planNextEnabled, defaults.planNextEnabled)
        planNextMinutes = value(.planNextMinutes, defaults.planNextMinutes)
        prepEnabled = value(.prepEnabled, defaults.prepEnabled)
        prepMinutes = value(.prepMinutes, defaults.prepMinutes)
        shoppingEnabled = value(.shoppingEnabled, defaults.shoppingEnabled)
        shoppingMinutes = value(.shoppingMinutes, defaults.shoppingMinutes)
        recapEnabled = value(.recapEnabled, defaults.recapEnabled)
        recapMinutes = value(.recapMinutes, defaults.recapMinutes)
    }
}

/// Nature d'un rappel : catégorie iOS et onglet ouvert au toucher.
public enum ReminderKind: String, Sendable, CaseIterable {
    case meal, weighIn, planNext, prep, shopping, recap, hydration
}

/// Rappel à programmer.
public struct PlannedReminder: Equatable, Sendable {
    public var id: String
    public var kind: ReminderKind
    public var date: Date
    public var title: String
    public var body: String
    /// Cible du rappel : jour et rang du repas, ou début du planning (batch cooking).
    public var dayKey: Int?
    public var order: Int?
}

/// Données du planning utiles aux rappels, extraites de la base par l'app.
public struct ReminderInput: Sendable {
    public struct MealSlot: Sendable {
        public var day: LocalDay
        public var order: Int
        public var time: String?
        public var name: String
        public var typeLabel: String
        public var status: MealStatus

        public init(day: LocalDay, order: Int, time: String?, name: String, typeLabel: String, status: MealStatus) {
            self.day = day
            self.order = order
            self.time = time
            self.name = name
            self.typeLabel = typeLabel
            self.status = status
        }
    }

    public struct PlanSlot: Sendable {
        public var startDay: LocalDay
        public var endDay: LocalDay
        public var prepSessions: [PrepSessionDTO]
        public var uncheckedItems: Int

        public init(startDay: LocalDay, endDay: LocalDay, prepSessions: [PrepSessionDTO], uncheckedItems: Int) {
            self.startDay = startDay
            self.endDay = endDay
            self.prepSessions = prepSessions
            self.uncheckedItems = uncheckedItems
        }
    }

    public var meals: [MealSlot]
    public var plans: [PlanSlot]
    public var weighedDays: Set<LocalDay>

    public init(meals: [MealSlot], plans: [PlanSlot], weighedDays: Set<LocalDay>) {
        self.meals = meals
        self.plans = plans
        self.weighedDays = weighedDays
    }
}

/// Calcule les rappels des prochains jours (spec 016). iOS garde 64 rappels en attente au plus.
public enum NotificationPlanner {
    public static let horizonDays = 7
    public static let maxReminders = 60

    /// Rappels du planning, puis rappels pour boire dans la place restante (spec 034, FR-3407 : les repas d'abord).
    public static func reminders(
        settings: NotificationSettings, input: ReminderInput, hydration: HydrationInput?, now: Date, calendar: Calendar
    ) -> [PlannedReminder] {
        let planned = reminders(settings: settings, input: input, now: now, calendar: calendar)
        guard let hydration, hydration.settings.enabled else { return planned }
        let room = maxReminders - planned.count
        guard room > 0 else { return planned }
        let water = Self.hydration(hydration, meals: planned.filter { $0.kind == .meal }, window: Window(now: now, calendar: calendar))
        return planned + water.prefix(room)
    }

    public static func reminders(
        settings: NotificationSettings, input: ReminderInput, now: Date, calendar: Calendar
    ) -> [PlannedReminder] {
        let window = Window(now: now, calendar: calendar)
        var reminders: [PlannedReminder] = []
        if settings.mealsEnabled { reminders += meals(input.meals, lead: settings.mealLeadMinutes, window: window) }
        if settings.weighInEnabled { reminders += weighIns(input.weighedDays, minutes: settings.weighInMinutes, window: window) }
        if settings.planNextEnabled, let reminder = planNext(input.plans, minutes: settings.planNextMinutes, window: window) {
            reminders.append(reminder)
        }
        if settings.prepEnabled { reminders += prepSessions(input.plans, minutes: settings.prepMinutes, window: window) }
        if settings.shoppingEnabled { reminders += shopping(input.plans, minutes: settings.shoppingMinutes, window: window) }
        if settings.recapEnabled { reminders += recaps(input.plans, minutes: settings.recapMinutes, window: window) }
        return Array(reminders.sorted { $0.date < $1.date }.prefix(maxReminders))
    }

    /// Instant présent et horizon des rappels.
    struct Window {
        let now: Date
        let calendar: Calendar
        var today: LocalDay { LocalDay(date: now, calendar: calendar) }

        /// Date du rappel si elle est à venir et avant l'horizon. Heure murale (calcul calendaire) : pas de
        /// décalage d'une heure les jours de changement d'heure ; minutes hors de 0..<1440 : jour voisin.
        func upcoming(_ day: LocalDay, _ minutes: Int) -> Date? {
            let offset = Int((Double(minutes) / 1440).rounded(.down))
            let rest = minutes - offset * 1440
            guard let date = calendar.date(
                bySettingHour: rest / 60, minute: rest % 60, second: 0,
                of: day.adding(days: offset).startDate(calendar: calendar)
            ) else { return nil }
            return date > now && day < today.adding(days: horizonDays) ? date : nil
        }
    }

    static func meals(_ meals: [ReminderInput.MealSlot], lead: Int, window: Window) -> [PlannedReminder] {
        meals.compactMap { meal in
            guard meal.status == .planned, let minutes = SupplementPlacement.minutes(meal.time),
                  let date = window.upcoming(meal.day, minutes - lead) else { return nil }
            let leadText = lead > 0 ? String(localized: " dans \(lead) min", bundle: .module) : ""
            return PlannedReminder(
                id: mealID(meal.day, meal.order), kind: .meal, date: date,
                title: "\(meal.typeLabel)\(leadText) · \(meal.time ?? "")", body: meal.name,
                dayKey: meal.day.key, order: meal.order
            )
        }
    }

    static func weighIns(_ weighed: Set<LocalDay>, minutes: Int, window: Window) -> [PlannedReminder] {
        (0..<horizonDays).compactMap { offset in
            let day = window.today.adding(days: offset)
            guard !weighed.contains(day), let date = window.upcoming(day, minutes) else { return nil }
            return PlannedReminder(
                id: weighInID(day), kind: .weighIn, date: date, title: String(localized: "Pesée du matin", bundle: .module),
                body: String(localized: "Au réveil, à jeun, pour suivre ton rythme.", bundle: .module)
            )
        }
    }

    /// Veille du dernier jour planifié, ou ce jour-là si la veille est passée.
    static func planNext(_ plans: [ReminderInput.PlanSlot], minutes: Int, window: Window) -> PlannedReminder? {
        guard let end = plans.map(\.endDay).max() else { return nil }
        let id = "plannext-\(end.key)"
        if let date = window.upcoming(end.adding(days: -1), minutes) {
            return PlannedReminder(
                id: id, kind: .planNext, date: date, title: String(localized: "Ton planning se termine demain", bundle: .module),
                body: String(localized: "Planifie la suite pour garder le rythme.", bundle: .module)
            )
        }
        guard let date = window.upcoming(end, minutes) else { return nil }
        return PlannedReminder(
            id: id, kind: .planNext, date: date, title: String(localized: "Dernier jour de ton planning",
                bundle: .module), body: String(localized: "Planifie la suite pour demain.", bundle: .module)
        )
    }

    static func prepSessions(_ plans: [ReminderInput.PlanSlot], minutes: Int, window: Window) -> [PlannedReminder] {
        plans.flatMap { plan in
            plan.prepSessions.compactMap { session in
                let day = plan.startDay.adding(days: session.dayOffset)
                guard let date = window.upcoming(day, minutes) else { return nil }
                return PlannedReminder(
                    id: "prep-\(day.key)-\(session.index)", kind: .prep, date: date,
                    title: String(localized: "Batch cooking aujourd'hui",
                        bundle: .module), body: "\(session.title) · \(session.durationMinutes) min",
                    dayKey: plan.startDay.key
                )
            }
        }
    }

    static func shopping(_ plans: [ReminderInput.PlanSlot], minutes: Int, window: Window) -> [PlannedReminder] {
        plans.compactMap { plan in
            let count = plan.uncheckedItems
            guard count > 0, let date = window.upcoming(plan.startDay, minutes) else { return nil }
            return PlannedReminder(
                id: "shopping-\(plan.startDay.key)", kind: .shopping, date: date,
                title: String(localized: "Courses de la semaine", bundle: .module),
                body: count > 1
                    ? String(localized: "\(count) articles à acheter sur ta liste.", bundle: .module)
                    : String(localized: "\(count) article à acheter sur ta liste.", bundle: .module)
            )
        }
    }
}

extension NotificationPlanner {
    /// Bilan le soir du dernier jour de chaque planning : repas suivis, poids, budget (journal).
    static func recaps(_ plans: [ReminderInput.PlanSlot], minutes: Int, window: Window) -> [PlannedReminder] {
        plans.compactMap { plan in
            guard let date = window.upcoming(plan.endDay, minutes) else { return nil }
            return PlannedReminder(
                id: "recap-\(plan.endDay.key)", kind: .recap, date: date,
                title: String(localized: "Bilan de ta semaine", bundle: .module),
                body: String(localized: "Repas suivis, poids, budget : vois comment s'est passée ta semaine.", bundle: .module)
            )
        }
    }
}

/// Rappel déjà affiché dans le centre de notifications.
public struct DeliveredReminder: Equatable, Sendable {
    public var id: String
    public var kind: ReminderKind
    public var date: Date

    public init(id: String, kind: ReminderKind, date: Date) {
        self.id = id
        self.kind = kind
        self.date = date
    }
}

/// Pastille de l'icône (FR-1615) : rappels arrivés depuis la dernière ouverture de l'app et pas encore traités.
extension NotificationPlanner {
    /// Chaque repas compte ; les autres natures une seule fois (cinq rappels pour boire : une chose à faire).
    private static func badgeKey(_ kind: ReminderKind, _ id: String) -> String { kind == .meal ? id : kind.rawValue }

    /// Déjà en attente : arrivés après `seenAt`, sans les repas notés ni les pesées faites depuis (montre, action).
    public static func waiting(_ delivered: [DeliveredReminder], seenAt: Date, input: ReminderInput) -> Set<String> {
        let planned = Set(input.meals.filter { $0.status == .planned }.map { mealID($0.day, $0.order) })
        let weighed = Set(input.weighedDays.map(weighInID))
        return Set(delivered.filter { reminder in
            guard reminder.date > seenAt else { return false }
            return switch reminder.kind {
            case .meal: planned.contains(reminder.id)
            case .weighIn: !weighed.contains(reminder.id)
            default: true
            }
        }.map { badgeKey($0.kind, $0.id) })
    }

    /// Nombre posé par chaque rappel à son arrivée (identifiant → pastille), app fermée entre-temps.
    public static func badges(for reminders: [PlannedReminder], waiting: Set<String>) -> [String: Int] {
        var keys = waiting
        var badges: [String: Int] = [:]
        // Rappels de la même minute : même nombre, quel que soit l'ordre d'arrivée.
        for (_, group) in Dictionary(grouping: reminders, by: \.date).sorted(by: { $0.key < $1.key }) {
            keys.formUnion(group.map { badgeKey($0.kind, $0.id) })
            for reminder in group { badges[reminder.id] = keys.count }
        }
        return badges
    }

    static func mealID(_ day: LocalDay, _ order: Int) -> String { "meal-\(day.key)-\(order)" }
    static func weighInID(_ day: LocalDay) -> String { "weighin-\(day.key)" }
}

/// Données de l'hydratation utiles aux rappels (spec 034).
public struct HydrationInput: Sendable {
    public var settings: HydrationSettings
    /// Objectif du jour, et des jours suivants (sans la dépense active du jour).
    public var goalTodayMl: Int
    public var goalLaterMl: Int
    /// Bu aujourd'hui : saisies de l'app et eau des autres sources Santé.
    public var drunkTodayMl: Int
    /// « Plus tard » touché : pas de rappel avant.
    public var snoozedUntil: Date?

    public init(settings: HydrationSettings, goalTodayMl: Int, goalLaterMl: Int, drunkTodayMl: Int, snoozedUntil: Date? = nil) {
        self.settings = settings
        self.goalTodayMl = goalTodayMl
        self.goalLaterMl = goalLaterMl
        self.drunkTodayMl = drunkTodayMl
        self.snoozedUntil = snoozedUntil
    }
}

extension NotificationPlanner {
    /// Rappels pour boire : aujourd'hui et demain seulement, recalculés à chaque passage dans l'app.
    public static let hydrationHorizonDays = 2

    static func hydration(_ input: HydrationInput, meals: [PlannedReminder], window: Window) -> [PlannedReminder] {
        let calendar = window.calendar
        func minutes(_ date: Date) -> Int {
            let parts = calendar.dateComponents([.hour, .minute], from: date)
            return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        }
        let glass = input.settings.glassMl
        return (0..<hydrationHorizonDays).flatMap { offset -> [PlannedReminder] in
            let day = window.today.adding(days: offset)
            let isToday = offset == 0
            let goal = isToday ? input.goalTodayMl : input.goalLaterMl
            let drunk = isToday ? input.drunkTodayMl : 0
            let snooze = input.snoozedUntil.flatMap { isToday && LocalDay(date: $0, calendar: calendar) == day ? minutes($0) : nil }
            let mealMinutes = meals.filter { LocalDay(date: $0.date, calendar: calendar) == day }.map { minutes($0.date) }
            let times = HydrationPlan.reminderMinutes(
                settings: input.settings, goalMl: goal, drunkMl: drunk, nowMinutes: isToday ? minutes(window.now) : nil,
                mealMinutes: mealMinutes, snoozedUntil: snooze
            )
            return times.compactMap { time in
                guard let date = window.upcoming(day, time) else { return nil }
                let body = isToday && input.settings.mode == .smart
                    ? String(localized: "Un verre de \(glass) ml pour rester sur ton plan : \(drunk) ml sur \(goal).", bundle: .module)
                    : String(localized: "Un verre de \(glass) ml pour suivre ton plan d'hydratation.", bundle: .module)
                return PlannedReminder(
                    id: "hydration-\(day.key)-\(time)", kind: .hydration, date: date,
                    title: String(localized: "C'est le moment de boire", bundle: .module), body: body, dayKey: day.key
                )
            }
        }
    }
}

/// Ressources du paquet (traductions), pour les tests et l'app.
public enum CoreResources {
    public static var bundle: Bundle { .module }
}
