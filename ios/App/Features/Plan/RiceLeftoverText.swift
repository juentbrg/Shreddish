import ShreddishCore
import SwiftUI

/// Restes de riz prévus (spec 033) : textes de la fiche du repas (FR-3307), de la liste de courses (FR-3312) et de la
/// session de batch cooking (FR-3313), quantités du foyer.
@MainActor
enum RiceLeftoverText {
    /// « lundi soir » : jour et moment d'un repas du planning.
    static func label(_ slot: MealSlot, in plan: WeeklyPlan) -> String? {
        guard let day = plan.sortedDays.first(where: { $0.offset == slot.day }) else { return nil }
        let meals = day.sortedMeals
        guard meals.indices.contains(slot.index) else { return nil }
        return "\(Format.weekdayName(day.day)) \(RecipeGenerator.mealPart(meals[slot.index].type))"
    }

    /// Fiche d'un repas : riz à cuire aussi pour le repas suivant, riz cuit la veille à réchauffer, ou riz d'un repas de
    /// batch cooking à cuire le jour même.
    static func meal(_ meal: Meal, portions: Double) -> String? {
        guard meal.ingredients.contains(where: { RigidStarch.kind(of: $0) == .rice }), let day = meal.day, let plan = day.plan,
              let index = day.sortedMeals.firstIndex(where: { $0 === meal }) else { return nil }
        // Repas de batch cooking mangé plus de 24 h après la session : riz cuit ce jour-là (FR-3313).
        if let ref = meal.prepSessionRef, let session = plan.prepSessions.first(where: { $0.index == ref }) {
            let rice = RigidStarch.sessionRice(in: plan.sortedDays.map(\.dto), session: session)
            guard rice?.sameDay.contains(MealSlot(day: day.offset, index: index)) == true else { return nil }
            return String(localized: "Cuis le riz le jour même, pas pendant la session : le riz cuit ne se garde pas plus de 24 h.")
        }
        for pair in RigidStarch.leftovers(in: plan.sortedDays.map(\.dto)) {
            if pair.cookDay == day.offset, pair.cookIndex == index,
               let other = label(MealSlot(day: pair.reuseDay, index: pair.reuseIndex), in: plan) {
                let extra = Format.quantity((pair.reuseRawG * portions).rounded(), unit: .g)
                let total = Format.quantity(((pair.cookRawG + pair.reuseRawG) * portions).rounded(), unit: .g)
                return String(localized: """
                    Restes prévus : cuis aussi le riz de \(other) (\(extra) cru, \(total) en tout). Refroidis le surplus en moins \
                    d'1 h, garde-le au réfrigérateur et mange-le dans les 24 h, réchauffé une seule fois.
                    """)
            }
            if pair.reuseDay == day.offset, pair.reuseIndex == index,
               let other = label(MealSlot(day: pair.cookDay, index: pair.cookIndex), in: plan) {
                return String(localized: "Riz cuit en plus \(other) ? Réchauffe-le bien chaud à cœur, une seule fois, au lieu d'en cuire.")
            }
        }
        return nil
    }

    /// Liste de courses : une ligne par paire de repas qui prennent le riz de cette ligne (riz cru du foyer).
    static func shopping(lineKey: String, plan: WeeklyPlan, portions: Double) -> [String] {
        guard RigidStarch.isRiceLine(key: lineKey) else { return [] }
        let pairs = RigidStarch.leftovers(
            lineKey: lineKey, in: plan.sortedDays.map(\.dto), accepted: PlanHacks.accepted(planId: plan.id)
        )
        return pairs.compactMap { pair in
            guard let cook = label(MealSlot(day: pair.cookDay, index: pair.cookIndex), in: plan),
                  let reuse = label(MealSlot(day: pair.reuseDay, index: pair.reuseIndex), in: plan) else { return nil }
            let total = Format.quantity(((pair.cookRawG + pair.reuseRawG) * portions).rounded(), unit: .g)
            return String(localized: "\(cook) et \(reuse) : \(total) cru en une fois").capitalizedFirst
        }
    }

    /// Session de batch cooking : riz cuit pendant la session pour les repas des 24 h suivantes, le jour même ensuite.
    static func session(_ session: PrepSessionDTO, plan: WeeklyPlan, portions: Double) -> [String] {
        guard let rice = RigidStarch.sessionRice(in: plan.sortedDays.map(\.dto), session: session) else { return [] }
        var lines: [String] = []
        let cooked = rice.cooked.compactMap { label($0, in: plan) }
        if !cooked.isEmpty {
            let total = Format.quantity((rice.rawG * portions).rounded(), unit: .g)
            let meals = cooked.joined(separator: ", ")
            lines.append(String(localized: """
                Riz : cuis-en \(total) cru en une fois pour \(meals). Refroidis le surplus en moins d'1 h, garde-le au \
                réfrigérateur et mange-le dans les 24 h, réchauffé une seule fois.
                """))
        }
        let later = rice.sameDay.compactMap { label($0, in: plan) }
        if !later.isEmpty {
            let meals = later.joined(separator: ", ")
            lines.append(String(localized: "Riz de \(meals) : cuis-le le jour même, le riz cuit ne se garde pas plus de 24 h."))
        }
        return lines
    }
}

/// Liste de courses, ligne de riz : riz cuit une fois pour deux repas qui se suivent (spec 033, FR-3312).
struct RiceLeftoverShoppingNote: View {
    let lines: [String]

    var body: some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Label(String(localized: """
                    Restes prévus : cuis le riz une fois pour deux repas qui se suivent. Refroidis le surplus en moins \
                    d'1 h, garde-le au réfrigérateur et mange-le dans les 24 h, réchauffé une seule fois.
                    """), systemImage: "takeoutbag.and.cup.and.straw")
                ForEach(lines, id: \.self) { line in
                    Text(line).monospacedDigit()
                }
            }
            .font(Theme.text(.caption))
            .foregroundStyle(Theme.muted)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("riceLeftoverShopping")
        }
    }
}
