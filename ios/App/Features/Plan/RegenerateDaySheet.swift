import ShreddishCore
import SwiftData
import SwiftUI

/// Régénérer un jour, avec des ingrédients à écouler (restes d'un repas sauté, d'un cheat day…).
struct RegenerateDaySheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let day: DayPlan
    let today: LocalDay
    let start: ([IngredientDTO]) -> Void
    @State private var hasPantry = false
    @State private var rows: [PantryRow] = []
    /// Feuille ajustée au contenu (pas de vide sous la question) ; grandit quand « Oui » ajoute des lignes.
    @State private var fittedHeight = Self.fitted(contentHeight: 160)
    @State private var detent = PresentationDetent.height(Self.fitted(contentHeight: 160))

    /// Hauteur de la feuille : contenu, plus la barre de titre et le bas de l'écran.
    private static func fitted(contentHeight: CGFloat) -> CGFloat { contentHeight + 90 }

    /// Repas non mangés des 3 derniers jours, planning de ce jour et précédent.
    private var suggestions: [IngredientDTO] {
        guard let plan = day.plan else { return [] }
        let plans = [PlanStore.previousPlan(before: plan, in: context), plan].compactMap(\.self)
        return PlanStore.uneatenIngredients(in: plans, before: today)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Seule cette journée change.")
                        .font(Theme.text(.footnote))
                        .foregroundStyle(Theme.muted)
                    PantryQuestion(
                        hasPantry: $hasPantry, rows: $rows, suggestions: suggestions,
                        suggestionsTitle: "Pas mangés ces derniers jours"
                    )
                }
                .padding(20)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    // Agrandie à la main : reste en grand ; sinon suit le contenu.
                    let stays = detent == .large
                    fittedHeight = Self.fitted(contentHeight: height)
                    if !stays { detent = .height(fittedHeight) }
                }
            }
            .paperBackground()
            .navigationTitle("Régénérer la journée")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    SheetCancelButton { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button { start(hasPantry ? rows.compactMap(\.ingredient) : []) } label: { SheetConfirmLabel(title: "Régénérer") }
                        .accessibilityIdentifier("confirmRegenerateDay")
                }
            }
        }
        .presentationDetents([.height(fittedHeight), .large], selection: $detent)
    }
}
