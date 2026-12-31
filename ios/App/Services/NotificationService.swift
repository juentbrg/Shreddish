import Foundation
import Observation
import ShreddishCore
import SwiftData
import UIKit
import UserNotifications

/// Rappels locaux (spec 016) : repas, pesée, suite du planning, batch cooking, courses ; eau (spec 034) dans la
/// place laissée par les autres (64 rappels en attente au plus sur iOS).
/// Tout est recalculé à chaque passage au premier plan ou en arrière-plan : aucun rappel périmé.
@MainActor
@Observable
final class NotificationService: NSObject {
    static let settingsKey = "notificationSettings"
    static let seenKey = "notificationsSeenAt"
    static let mealCategory = "MEAL"
    static let eatenAction = "MEAL_EATEN"
    static let skippedAction = "MEAL_SKIPPED"
    static let hydrationCategory = "HYDRATION"
    static let drankAction = "WATER_DRANK"
    static let laterAction = "WATER_LATER"

    private let center: UNUserNotificationCenter?
    private let defaults: UserDefaults
    private weak var model: AppModel?
    private var container: ModelContainer?

    /// Dernier calcul des rappels lancé.
    @ObservationIgnored private var run = 0

    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    var settings: NotificationSettings {
        didSet {
            guard settings != oldValue else { return }
            if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.settingsKey) }
            Task { await reschedule() }
        }
    }

    /// `enabled` faux (tests d'interface) : aucune demande d'autorisation ni rappel.
    init(enabled: Bool, defaults: UserDefaults = .standard) {
        center = enabled ? UNUserNotificationCenter.current() : nil
        self.defaults = defaults
        settings = defaults.data(forKey: Self.settingsKey)
            .flatMap { try? JSONDecoder().decode(NotificationSettings.self, from: $0) } ?? NotificationSettings()
        super.init()
        guard let center else { return }
        center.delegate = self
        let eaten = UNNotificationAction(identifier: Self.eatenAction, title: String(localized: "Mangé"))
        let skipped = UNNotificationAction(identifier: Self.skippedAction, title: String(localized: "Sauté"))
        // « J'ai bu » et « Plus tard » sans ouvrir l'app (FR-3407).
        let drank = UNNotificationAction(identifier: Self.drankAction, title: String(localized: "J'ai bu"))
        let later = UNNotificationAction(identifier: Self.laterAction, title: String(localized: "Plus tard"))
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.mealCategory, actions: [eaten, skipped], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.hydrationCategory, actions: [drank, later], intentIdentifiers: []),
        ])
    }

    func attach(model: AppModel, container: ModelContainer) {
        self.model = model
        self.container = container
    }

    /// Autorisation demandée une fois, quand un profil existe (après l'accueil).
    func requestAuthorizationIfNeeded() async {
        guard let center else { return }
        authorization = await center.notificationSettings().authorizationStatus
        guard authorization == .notDetermined, settings.anyEnabled || model?.hydration.settings.enabled == true, hasProfile else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        authorization = await center.notificationSettings().authorizationStatus
    }

    /// Données effacées : rappels déjà affichés dans le centre de notifications et pastille retirés.
    static func removeDelivered() {
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.setBadgeCount(0)
    }

    /// App à l'écran, ou quittée à l'instant : rappels arrivés jusque-là vus, la pastille repart de zéro (FR-1615).
    func markSeen() { defaults.set(Date.now, forKey: Self.seenKey) }

    /// Remplace tous les rappels en attente par ceux calculés depuis la base ; pastille de l'icône à jour.
    func reschedule() async {
        model?.watch.push()
        guard let center, let container, let model else { return }
        // Aussi appelé app fermée (« Mangé », montre, iCloud) : la pastille garde alors les rappels non vus.
        if UIApplication.shared.applicationState != .background { markSeen() }
        run += 1
        let current = run
        authorization = await center.notificationSettings().authorizationStatus
        let delivered = await Self.delivered()
        // Appel plus récent en cours : lui seul pose les rappels, avec la bonne pastille.
        guard current == run else { return }
        center.removeAllPendingNotificationRequests()
        // Sans profil (accueil, après « Tout supprimer ») : aucun rappel, pesée comprise.
        guard hasProfile, [.authorized, .provisional, .ephemeral].contains(authorization) else {
            try? await center.setBadgeCount(0)
            return
        }
        let input = Self.input(in: container.mainContext)
        let seenAt = defaults.object(forKey: Self.seenKey) as? Date ?? .distantPast
        let waiting = NotificationPlanner.waiting(delivered, seenAt: seenAt, input: input)
        let reminders = NotificationPlanner.reminders(
            settings: settings, input: input, hydration: model.hydration.input(in: container.mainContext, clock: model.clock),
            now: model.clock.now, calendar: model.clock.calendar
        )
        let badges = NotificationPlanner.badges(for: reminders, waiting: waiting)
        try? await center.setBadgeCount(waiting.count)
        for reminder in reminders {
            guard current == run else { return }
            try? await center.add(Self.request(reminder, badge: badges[reminder.id], calendar: model.clock.calendar))
        }
    }

    /// Rappels encore dans le centre de notifications.
    nonisolated private static func delivered() async -> [DeliveredReminder] {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getDeliveredNotifications { notifications in
                continuation.resume(returning: notifications.compactMap { notification in
                    let content = notification.request.content
                    guard let kind = (content.userInfo["kind"] as? String).flatMap(ReminderKind.init(rawValue:)) else { return nil }
                    return DeliveredReminder(id: notification.request.identifier, kind: kind, date: notification.date)
                })
            }
        }
    }

    /// Verre bu ou reporté : les rappels pour boire déjà affichés n'attendent plus rien.
    private func clearDeliveredHydration() async {
        guard let center else { return }
        let ids = await Self.delivered().filter { $0.kind == .hydration }.map(\.id)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    private var hasProfile: Bool {
        guard let context = container?.mainContext else { return false }
        return ((try? context.fetchCount(FetchDescriptor<Profile>())) ?? 0) > 0
    }

    static func input(in context: ModelContext) -> ReminderInput {
        let plans = PlanStore.activePlans(in: context)
        let meals = plans.flatMap(\.days).flatMap { day in
            day.sortedMeals.map { meal in
                ReminderInput.MealSlot(
                    day: day.day, order: meal.order, time: meal.time, name: meal.name, typeLabel: meal.type.label,
                    status: meal.status
                )
            }
        }
        let slots = plans.map { plan in
            ReminderInput.PlanSlot(
                startDay: plan.startDay, endDay: plan.endDay, prepSessions: plan.prepSessions,
                // Lignes « Déjà chez toi » (rien à acheter) hors du compte.
                uncheckedItems: plan.shoppingItems.filter { !$0.isChecked && $0.totalQuantity > 0 }.count
            )
        }
        let weighed = Set(((try? context.fetch(FetchDescriptor<WeightEntry>())) ?? []).map(\.day))
        return ReminderInput(meals: meals, plans: slots, weighedDays: weighed)
    }

    static func request(_ reminder: PlannedReminder, badge: Int?, calendar: Calendar) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.badge = badge.map { NSNumber(value: $0) }
        content.threadIdentifier = reminder.kind.rawValue
        var info: [String: Any] = ["kind": reminder.kind.rawValue]
        if let day = reminder.dayKey { info["dayKey"] = day }
        if let order = reminder.order { info["order"] = order }
        if reminder.kind == .meal { content.categoryIdentifier = mealCategory }
        if reminder.kind == .hydration { content.categoryIdentifier = hydrationCategory }
        content.userInfo = info
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        return UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)
    }

    /// Action d'un rappel : statut du repas, ou onglet ouvert au toucher.
    func handle(action: String, kind: String?, dayKey: Int?, order: Int?) async {
        guard let container, let model else { return }
        if [Self.drankAction, Self.laterAction].contains(action) { await clearDeliveredHydration() }
        if action == Self.drankAction {
            await model.hydration.addGlass()
            return
        }
        if action == Self.laterAction {
            await model.hydration.snooze()
            return
        }
        if [Self.eatenAction, Self.skippedAction].contains(action), let dayKey, let order {
            let context = container.mainContext
            let meal = PlanStore.activePlans(in: context).flatMap(\.days).first { $0.dayKey == dayKey }?
                .meals.first { $0.order == order }
            meal?.setStatus(action == Self.eatenAction ? .eaten : .skipped, at: model.clock.now)
            // Repas sauté : courses du planning suivant recalculées (stock entrant, FR-2725).
            if let plan = meal?.day?.plan { PlanStore.loggingChanged(in: plan, in: context) }
            try? context.save()
            await reschedule()
            return
        }
        open(kind.flatMap(ReminderKind.init(rawValue:)), dayKey: dayKey, order: order, model: model)
    }

    /// Toucher d'un rappel : onglet et écran concernés.
    private func open(_ kind: ReminderKind?, dayKey: Int?, order: Int?, model: AppModel) {
        switch kind {
        case .meal:
            model.selectedTab = .meals
            if let dayKey, let order { model.deepLink = .meal(MealRef(dayKey: dayKey, order: order)) }
        case .planNext:
            model.selectedTab = .meals
            model.deepLink = .planNext
        case .prep:
            model.selectedTab = .meals
            if let dayKey { model.deepLink = .prep(planStartKey: dayKey) }
        case .weighIn:
            model.selectedTab = .tracking
            model.deepLink = .weighIn
        case .shopping:
            model.selectedTab = .shopping
        case .recap, .hydration:
            model.selectedTab = .meals
            model.deepLink = .today
        case nil: break
        }
    }
}

extension NotificationService: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .list])
    }

    /// Version à completion : UIKit exige l'appel sur le fil principal (la version async le fait hors du fil
    /// principal et l'app plantait au toucher d'une notification).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let action = response.actionIdentifier
        let kind = info["kind"] as? String
        let dayKey = info["dayKey"] as? Int
        let order = info["order"] as? Int
        Task { @MainActor in
            await self.handle(action: action, kind: kind, dayKey: dayKey, order: order)
            completionHandler()
        }
    }
}
