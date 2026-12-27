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

    /// Jours libres, sans planning (2026-12-23, FR-018e) : aujourd'hui dès qu'un planning a existé, et les jours passés
    /// de la fenêtre où un écart a été noté (`logged`). Jamais un jour déjà couvert par un planning (`covered`).
    public static func freeDays(covered: Set<Int>, logged: Set<Int>, hasPlans: Bool, today: LocalDay) -> [LocalDay] {
        (-pastDays...0).map { today.adding(days: $0) }.filter { day in
            !covered.contains(day.key) && (logged.contains(day.key) || (day == today && hasPlans))
        }
    }
}

extension PlanStore {
    /// Jours de l'onglet Repas (`JournalWindow`) : planning du jour (`focusPlan` des plannings actifs), jours à venir des
    /// autres plannings actifs (2026-12-27, FR-018f) et 7 derniers jours de tous les plannings, historique compris.
    public static func journalDays(_ plans: [WeeklyPlan], today: LocalDay) -> [DayPlan] {
        let focus = focusPlan(plans.filter(\.isCurrent), today: today)
        let ahead = plans.filter(\.isCurrent).flatMap(\.days).filter { $0.day > today }
        let days = plans.flatMap { plan in plan.days.map { (day: $0, plan: plan) } }
        return JournalWindow.days(
            days, focusDays: Set(((focus?.days ?? []) + ahead).map(\.dayKey)), today: today,
            day: \.day.day, isCurrent: \.plan.isCurrent, createdAt: \.plan.createdAt
        ).map(\.day)
    }

    /// Jours du journal, jours libres compris (`JournalWindow.freeDays`), triés. `free` : jours sans planning en base.
    public static func journalDays(_ plans: [WeeklyPlan], free: [DayPlan], today: LocalDay) -> [DayPlan] {
        let planned = journalDays(plans, today: today)
        let shown = Set(JournalWindow.freeDays(
            covered: Set(planned.map(\.dayKey)), logged: Set(free.filter { !$0.extras.isEmpty }.map(\.dayKey)),
            hasPlans: !plans.isEmpty, today: today
        ).map(\.key))
        return (planned + free.filter { shown.contains($0.dayKey) }).sorted { $0.dayKey < $1.dayKey }
    }

    /// Semaine (`browsableWeeks`) où se trouve un jour : la dernière commencée ce jour-là ou avant, sinon la première.
    public static func week(of day: LocalDay, in weeks: [WeeklyPlan]) -> WeeklyPlan? {
        weeks.last { $0.startDay <= day } ?? weeks.first
    }

    /// Cases d'une semaine dans l'onglet Repas (2026-12-27, FR-018f) : ses jours, plus ceux du journal (`journalDays`) sans
    /// semaine à eux (jour libre, jour gardé d'un planning remplacé), rangés avec la semaine qui les précède.
    public static func stripDays(of plan: WeeklyPlan, weeks: [WeeklyPlan], journal: [DayPlan]) -> [DayPlan] {
        let near = journal.filter { week(of: $0.day, in: weeks)?.id == plan.id }
        let taken = Set(near.map(\.dayKey))
        return (plan.days.filter { !taken.contains($0.dayKey) } + near).sorted { $0.dayKey < $1.dayKey }
    }

    /// Jours sans planning (FR-018e), un `DayPlan` sans `plan` ni repas.
    public static func freeDays(in context: ModelContext) -> [DayPlan] {
        ((try? context.fetch(FetchDescriptor<DayPlan>(predicate: #Predicate { $0.plan == nil }))) ?? [])
            .filter(\.meals.isEmpty)
    }

    /// Jour libre d'aujourd'hui créé s'il manque (semaine finie ou pas encore commencée) ; jours libres passés restés
    /// vides supprimés.
    public static func ensureFreeDay(today: LocalDay, in context: ModelContext) {
        let free = freeDays(in: context)
        for day in free where day.dayKey < today.key && day.extras.isEmpty { context.delete(day) }
        let plans = (try? context.fetch(FetchDescriptor<WeeklyPlan>())) ?? []
        let covered = plans.contains { plan in plan.days.contains { $0.dayKey == today.key } }
        if !plans.isEmpty, !covered, !free.contains(where: { $0.dayKey == today.key }) {
            context.insert(DayPlan(day: today, offset: 0))
        }
        if context.hasChanges { try? context.save() }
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
