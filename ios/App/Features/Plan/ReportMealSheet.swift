import ShreddishCore
import SwiftUI

/// Repas de l'IA signalé (spec 032) : motifs et contenu envoyés, mêmes clés qu'Android.
enum MealReport {
    enum Reason: String, CaseIterable, Identifiable {
        case dangerous, allergen, offensive, wrong, other

        var id: String { rawValue }

        var label: LocalizedStringKey {
            switch self {
            case .dangerous: "Dangereux ou immangeable"
            case .allergen: "Allergène ou aliment exclu"
            case .offensive: "Contenu choquant"
            case .wrong: "Quantités ou recette incohérentes"
            case .other: "Autre raison"
            }
        }
    }

    /// Nom, ingrédients et étapes : rien du profil ni du foyer.
    static func content(of meal: MealDTO) -> String {
        let ingredients = meal.ingredients.map { "- \($0.name) : \($0.quantity.formatted()) \($0.unit)" }
        let steps = meal.steps.enumerated().map { "\($0.offset + 1). \($0.element)" }
        return ([meal.name] + ingredients + steps).joined(separator: "\n")
    }
}

/// « Signaler ce repas » : motif, commentaire facultatif, envoi au serveur.
struct ReportMealSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let meal: MealDTO
    @State private var reason: MealReport.Reason?
    @State private var comment = ""
    @State private var sending = false
    @State private var sent = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            List {
                ThemedSection("Qu'est-ce qui ne va pas ?") {
                    ForEach(MealReport.Reason.allCases) { item in
                        Button { reason = item } label: {
                            HStack {
                                Text(item.label).foregroundStyle(Theme.ink)
                                Spacer()
                                if reason == item { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                            }
                        }
                        .accessibilityAddTraits(reason == item ? .isSelected : [])
                        .accessibilityIdentifier("report-\(item.rawValue)")
                    }
                }
                Section {
                    TextField("Commentaire (facultatif)", text: $comment, axis: .vertical)
                        .lineLimit(2...5)
                        .onChange(of: comment) { _, text in if text.count > 500 { comment = String(text.prefix(500)) } }
                } footer: {
                    ListFooter {
                        Text("Le contenu du repas et ton commentaire sont envoyés à Shreddish pour vérification.")
                    }
                }
                if failed {
                    Text("Envoi impossible. Réessaie plus tard.").foregroundStyle(Theme.tomato)
                }
            }
            .themedList()
            .sheetTitle("Signaler ce repas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCancelButton(title: "Fermer") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Envoyer") { Task { await send() } }
                        .disabled(reason == nil || sending)
                        .accessibilityIdentifier("sendReport")
                }
            }
            .alert("Merci, signalement envoyé.", isPresented: $sent) { Button("OK") { dismiss() } }
        }
        .presentationBackground(Theme.paper)
    }

    private func send() async {
        guard let reason else { return }
        sending = true
        failed = false
        let received = await model.report(meal, reason: reason, comment: comment)
        sending = false
        if received { sent = true } else { failed = true }
    }
}
