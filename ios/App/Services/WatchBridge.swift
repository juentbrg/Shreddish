import Foundation
import ShreddishCore
import SwiftData
import WatchConnectivity
import WidgetKit

/// Pont avec l'Apple Watch (spec 017, FR-1711) et les widgets (spec 036) : la journée en cours part vers eux, les repas
/// cochés et les pesées faites sur la montre reviennent ici. Rien ne passe par internet.
@MainActor
final class WatchBridge: NSObject {
    private let session: WCSession?
    private weak var model: AppModel?
    private var container: ModelContainer?
    /// Journée lue par les widgets de l'iPhone.
    private let glances: GlanceStore
    /// Dernière journée envoyée en priorité aux complications : 50 envois par jour au plus.
    private var lastComplication: WatchDay?
    /// Jours envoyés d'avance (FR-3606, FR-3609).
    static let daysAhead = 7

    /// `sharesDay` : journée écrite pour les widgets (coupé dans les tests d'interface, sauf demande).
    init(enabled: Bool, sharesDay: Bool) {
        glances = sharesDay ? GlanceStore() : GlanceStore(folder: nil)
        session = enabled && WCSession.isSupported() ? WCSession.default : nil
        super.init()
        session?.delegate = self
        session?.activate()
    }

    func attach(model: AppModel, container: ModelContainer) {
        self.model = model
        self.container = container
    }

    /// Journée du jour et suivantes, écrites pour les widgets et envoyées à la montre (dernier état seulement).
    func push() {
        guard let container, let model else { return }
        let day = Self.days(in: container.mainContext, clock: model.clock)
        let hasProfile = ((try? container.mainContext.fetchCount(FetchDescriptor<Profile>())) ?? 0) > 0
        // Sans profil (accueil, « Tout supprimer ») : rien à montrer, copie effacée (FR-3610).
        if hasProfile ? glances.write(day.withoutBody) : glances.clear() { WidgetCenter.shared.reloadAllTimelines() }
        guard let session, session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        try? session.updateApplicationContext(day.encoded())
        // Complication sur le cadran : livrée tout de suite, sinon le contexte attend le bon vouloir du système.
        if session.isComplicationEnabled, session.remainingComplicationUserInfoTransfers > 0, !day.hasSameContent(as: lastComplication) {
            session.transferCurrentComplicationUserInfo(day.encoded())
            lastComplication = day
        }
    }

    /// Aujourd'hui, avec les jours suivants dedans. Jour sans planning : cibles du profil, comme dans l'app.
    static func days(in context: ModelContext, clock: any AppClock) -> WatchDay {
        let planned = PlanStore.activePlans(in: context).flatMap(\.days), free = PlanStore.freeDays(in: context)
        let targets = (try? context.fetch(FetchDescriptor<Profile>()))?.first?.targets(clock: clock)
        func snapshot(_ date: LocalDay) -> WatchDay {
            let day = planned.first { $0.day == date } ?? free.first { $0.day == date }
            return self.day(date, day, targets: day?.plan?.targets ?? targets, at: clock.now)
        }
        var today = snapshot(clock.today)
        today.upcoming = (1...daysAhead).map { snapshot(clock.today.adding(days: $0)) }
        var latest = FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.dayKey, order: .reverse)])
        latest.fetchLimit = 1
        let weight = (try? context.fetch(latest))?.first
        today.lastWeightKg = weight?.weightKg
        today.weighedToday = weight?.dayKey == today.dayKey
        return today
    }

    private static func day(_ date: LocalDay, _ day: DayPlan?, targets: NutritionTargets?, at now: Date) -> WatchDay {
        let actual = day?.actualTotals ?? .zero
        return WatchDay(
            dayKey: date.key,
            meals: (day?.sortedMeals ?? []).map { meal in
                WatchDay.Meal(
                    dayKey: date.key, order: meal.order, time: meal.time, typeLabel: meal.type.label, name: meal.name,
                    kcal: Int(meal.kcal.rounded()), proteinG: Int(meal.proteinG.rounded()), status: meal.statusRaw,
                    type: meal.type.rawValue, arts: meal.arts()
                )
            },
            targetKcal: targets?.targetKcal ?? 0, targetProteinG: targets?.proteinG ?? 0,
            eatenKcal: Int(actual.kcal.rounded()), eatenProteinG: Int(actual.proteinG.rounded()),
            lastWeightKg: nil, weighedToday: false, updatedAt: now
        )
    }

    /// Action de la montre : statut d'un repas ou pesée du jour.
    func apply(_ action: WatchAction) {
        guard let container, let model else { return }
        let context = container.mainContext
        switch action {
        case let .mealStatus(dayKey, order, status):
            let meal = PlanStore.activePlans(in: context).flatMap(\.days).first { $0.dayKey == dayKey }?
                .meals.first { $0.order == order }
            meal?.setStatus(MealStatus(rawValue: status) ?? .planned, at: model.clock.now)
            meal?.eatenFraction = nil
            if let plan = meal?.day?.plan { PlanStore.loggingChanged(in: plan, in: context) }
        case let .weight(kg, dayKey):
            guard NutritionCalculator.weightRange.contains(kg) else { return }
            let day = dayKey.map(LocalDay.init(key:)) ?? model.today
            let isRecent = day <= model.today && day >= model.today.adding(days: -WeightEntry.pastDays)
            WeightEntry.log(kg, on: isRecent ? day : model.today, at: model.clock.now, in: context)
        }
        try? context.save()
        push()
        Task { await model.notifications.reschedule() }
    }
}

extension WatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        Task { @MainActor in self.push() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in self.push() }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let action = WatchAction.decode(message) else { return }
        Task { @MainActor in self.apply(action) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let action = WatchAction.decode(userInfo) else { return }
        Task { @MainActor in self.apply(action) }
    }
}
