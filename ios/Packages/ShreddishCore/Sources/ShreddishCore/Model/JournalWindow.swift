import Foundation
import SwiftData

/// Jours atteignables depuis le journal (2026-12-20, FR-018c) : ceux du planning affiché, plus les `pastDays` derniers
/// jours, quel que soit leur planning (semaine terminée, jour gardé dans l'historique). Un même jour peut figurer dans
/// plusieurs plannings (spec 021) : un seul exemplaire, celui que compte le bilan (`MonthlyReport.trackedMeals`).
/// Partagé avec Android (`JournalWindow`, `shared/fixtures/journal_days.json`).
public enum JournalWindow {
    /// Jours passés atteignables, aujourd'hui exclu.
    public static let pastDays = 7

    /// Un exemplaire par jour, trié par jour : planning actif, sinon le plus récent ; premier gardé à égalité.
    public static func onePerDay<T>(
        _ items: [T], day: (T) -> LocalDay, isCurrent: (T) -> Bool, createdAt: (T) -> Date
    ) -> [T] {
        var kept: [Int: T] = [:]
        for item in items {
            let key = day(item).key
            guard let other = kept[key] else {
                kept[key] = item
                continue
            }
            if (isCurrent(item) ? 1 : 0, createdAt(item)) > (isCurrent(other) ? 1 : 0, createdAt(other)) { kept[key] = item }
        }
        return kept.values.sorted { day($0) < day($1) }
    }

    /// Jours du journal : jours du planning affiché (`focusDays`) et jours de `today − pastDays` à `today`.
    public static func days<T>(
        _ items: [T], focusDays: Set<Int>, today: LocalDay,
        day: (T) -> LocalDay, isCurrent: (T) -> Bool, createdAt: (T) -> Date
    ) -> [T] {
        let earliest = today.adding(days: -pastDays)
        let visible = items.filter { item in
            let date = day(item)
            return focusDays.contains(date.key) || (earliest <= date && date <= today)
        }
        return onePerDay(visible, day: day, isCurrent: isCurrent, createdAt: createdAt)
    }
}

extension PlanStore {
    /// Jours du journal (`JournalWindow`) : planning du jour (`focusPlan` des plannings actifs) et 7 derniers jours de
    /// tous les plannings, historique compris.
    public static func journalDays(_ plans: [WeeklyPlan], today: LocalDay) -> [DayPlan] {
        let focus = focusPlan(plans.filter(\.isCurrent), today: today)
        let days = plans.flatMap { plan in plan.days.map { (day: $0, plan: plan) } }
        return JournalWindow.days(
            days, focusDays: Set(focus?.days.map(\.dayKey) ?? []), today: today,
            day: \.day.day, isCurrent: \.plan.isCurrent, createdAt: \.plan.createdAt
        ).map(\.day)
    }

    /// Repas encore prévus d'un jour passé marqués sautés (écart, cheat meal) ; renvoie les repas changés, pour
    /// pouvoir les remettre à prévu.
    @discardableResult
    public static func skipRemaining(in day: DayPlan, at date: Date) -> [Meal] {
        let meals = day.sortedMeals.filter { $0.status == .planned }
        for meal in meals {
            meal.setStatus(.skipped, at: date)
            meal.eatenFraction = nil
        }
        return meals
    }

    /// Statut d'un repas changé (journal, montre, notification) : courses du planning suivant recalculées, son stock
    /// entrant dépend des repas sautés de ce planning (FR-2725). Liste du planning lui-même : recalculée à l'affichage.
    public static func loggingChanged(in plan: WeeklyPlan, in context: ModelContext) {
        rebuildFollowingShoppingList(after: plan, in: context)
    }
}
