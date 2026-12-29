import Observation
import ShreddishCore
import StoreKit
import SwiftData
import SwiftUI

/// Suivi des repas de l'onglet : repas servi (part du bas de l'assiette), statuts, sauts groupés (US4, FR-018d).
@MainActor
@Observable
final class DayLogger {
    /// Repas servi par jour (rang), choisi au doigt ; absent : prochain repas à cocher.
    private var served: [Int: Int] = [:]
    /// Repas tout juste sautés d'un coup (« Marquer les repas restants comme sautés ») : remis à prévu par « Annuler ».
    private(set) var bulkSkipped: [Meal] = []
    private var bulkDayKey: Int?
    /// Courses du planning suivant recalculées une fois pour une série de coches.
    @ObservationIgnored private var rebuild: Task<Void, Never>?
    @ObservationIgnored private var advance: Task<Void, Never>?

    /// Rang du repas servi : le choix, sinon le prochain à cocher, sinon le dernier d'un jour fini, le premier à venir.
    func servedOrder(in day: DayPlan, today: LocalDay) -> Int {
        let meals = day.sortedMeals
        if let chosen = served[day.dayKey], meals.contains(where: { $0.order == chosen }) { return chosen }
        return (meals.first { $0.status == .planned } ?? (day.day < today ? meals.first : meals.last))?.order ?? 0
    }

    func serve(_ order: Int, in day: DayPlan) {
        advance?.cancel()
        served[day.dayKey] = order
    }

    func servedMeal(in day: DayPlan, today: LocalDay) -> Meal? {
        let order = servedOrder(in: day, today: today)
        return day.sortedMeals.first { $0.order == order }
    }

    /// Statut d'un repas ; noté, le prochain repas à cocher est servi un instant après.
    func set(_ meal: Meal, _ status: MealStatus, fraction: Double? = nil, model: AppModel, context: ModelContext) {
        guard let day = meal.day else { return }
        served[day.dayKey] = meal.order
        meal.setStatus(status, at: model.clock.now)
        meal.eatenFraction = status == .eaten && fraction != 1 ? fraction : nil
        try? context.save()
        loggingChanged(day, context: context)
        guard status != .planned else { return }
        advance?.cancel()
        advance = Task {
            try? await Task.sleep(for: .milliseconds(1100))
            guard !Task.isCancelled, !day.isDeleted, let next = day.sortedMeals.first(where: { $0.status == .planned }) else { return }
            served[day.dayKey] = next.order
        }
    }

    /// Repas sautés d'un coup de ce jour, encore annulables.
    func undoableSkips(in day: DayPlan) -> [Meal] {
        bulkDayKey == day.dayKey ? bulkSkipped.filter { !$0.isDeleted && $0.modelContext != nil } : []
    }

    func skipRemaining(in day: DayPlan, model: AppModel, context: ModelContext) {
        bulkSkipped = PlanStore.skipRemaining(in: day, at: model.clock.now)
        bulkDayKey = day.dayKey
        try? context.save()
        loggingChanged(day, context: context)
    }

    func undoBulkSkip(in day: DayPlan, model: AppModel, context: ModelContext) {
        for meal in undoableSkips(in: day) where meal.status == .skipped { meal.setStatus(.planned, at: model.clock.now) }
        bulkSkipped = []
        bulkDayKey = nil
        try? context.save()
        loggingChanged(day, context: context)
    }

    /// Statut changé : stock entrant et courses du planning suivant recalculés (FR-2725), après une série de coches.
    private func loggingChanged(_ day: DayPlan, context: ModelContext) {
        guard let plan = day.plan else { return }
        rebuild?.cancel()
        rebuild = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            PlanStore.loggingChanged(in: plan, in: context)
            try? context.save()
        }
    }

    /// Note App Store demandée après plusieurs jours suivis (ReviewPrompt).
    static func askForReviewIfDeserved(_ requestReview: RequestReviewAction, model: AppModel, context: ModelContext) {
        guard !model.isUITest else { return }
        let defaults = UserDefaults.standard
        let last = defaults.object(forKey: ReviewPrompt.lastAskedKey) as? Date
        guard ReviewPrompt.shouldAsk(trackedDays: ReviewPrompt.trackedDays(in: context), lastAskedAt: last, now: model.clock.now)
        else { return }
        defaults.set(model.clock.now, forKey: ReviewPrompt.lastAskedKey)
        requestReview()
    }
}

/// Accès au journal d'un jour depuis l'onglet Repas.
struct DayAccess: Equatable {
    /// Jour encore à cocher (7 jours en arrière au plus, jours à venir compris) ; sinon lecture seule.
    var logs = false
    /// Remplacer un repas, régénérer la journée : planning actif, aujourd'hui ou à venir.
    var isEditable = false
}
