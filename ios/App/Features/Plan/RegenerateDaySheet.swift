import ShreddishCore
import SwiftData
import SwiftUI

/// Régénérer un jour, avec des ingrédients à écouler (restes d'un repas sauté, d'un cheat day…).
struct RegenerateDaySheet: View {
    @Environment(\.modelContext) private var context
    let day: DayPlan
    let today: LocalDay
    let start: ([IngredientDTO]) -> Void
    @State private var hasPantry = false
    @State private var rows: [PantryRow] = []
    /// Repas non mangés des 3 derniers jours, planning de ce jour et précédent.
    private var suggestions: [IngredientDTO] {
        guard let plan = day.plan else { return [] }
        let plans = [PlanStore.previousPlan(before: plan, in: context), plan].compactMap(\.self)
        return PlanStore.uneatenIngredients(in: plans, before: today)
    }

    var body: some View {
        MarketSheet("Régénérer \(Format.weekdayName(day.day))", subtitle: String(localized: "Seule cette journée change."), closeLabel: "Annuler") {
            PantryQuestion(
                hasPantry: $hasPantry, rows: $rows, suggestions: suggestions, suggestionsTitle: "Pas mangés ces derniers jours"
            )
        } footer: {
            Button { start(hasPantry ? rows.compactMap(\.ingredient) : []) } label: { IconText("Régénérer", icon: "refresh") }
                .buttonStyle(.market)
                .accessibilityIdentifier("confirmRegenerateDay")
        }
        .keyboardDoneButton()
    }
}
