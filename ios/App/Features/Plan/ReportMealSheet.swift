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

        var icon: String {
            switch self {
            case .dangerous: "alert"
            case .allergen: "shield"
            case .offensive: "ban"
            case .wrong: "list"
            case .other: "dots"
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
    /// Remplacer le repas après l'envoi ; `nil` : jour passé ou recette.
    var replace: (() -> Void)?
    @State private var reason: MealReport.Reason?
    @State private var comment = ""
    @State private var sending = false
    @State private var sent = false
    @State private var failed = false

    var body: some View {
        MarketSheet("Qu'est-ce qui ne va pas ?", subtitle: meal.name) {
            RowCard {
                ForEach(MealReport.Reason.allCases) { item in
                    Button { reason = item } label: {
                        MarketRow(title: Text(item.label)) {
                            Ico(item.icon, size: 22).foregroundStyle(Theme.ink)
                                .frame(width: 44, height: 44)
                                .background(Theme.well, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                        } trailing: { CheckCircle(isOn: reason == item) }
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityAddTraits(reason == item ? .isSelected : [])
                    .accessibilityIdentifier("report-\(item.rawValue)")
                }
            }
            FieldBox {
                TextField("Commentaire (facultatif)", text: $comment, axis: .vertical)
                    .lineLimit(2...5)
                    .padding(.vertical, 14)
                    .onChange(of: comment) { _, text in if text.count > 500 { comment = String(text.prefix(500)) } }
            }
            NoteText("Le contenu du repas et ton commentaire sont envoyés à Shreddish pour vérification.").padding(.horizontal, 4)
            if failed {
                NoticeCard(icon: "alert", message: String(localized: "Envoi impossible. Réessaie plus tard.")) { EmptyView() }
            }
        } footer: {
            Button("Envoyer") { Task { await send() } }
                .buttonStyle(.market)
                .disabled(reason == nil || sending)
                .accessibilityIdentifier("sendReport")
        }
        .sensoryFeedback(.selection, trigger: reason)
        .keyboardDoneButton()
        .sheet(isPresented: $sent, onDismiss: { dismiss() }) {
            ConfirmSheet(
                glyph: .icon("flag"), palette: Theme.leaf, title: Text("Merci, signalement envoyé."),
                message: replace == nil ? Text("On vérifie ce repas.") : Text("On vérifie ce repas. Tu peux le remplacer en attendant."),
                confirm: replace == nil ? "OK" : "Remplacer ce repas", cancel: replace == nil ? nil : "Fermer"
            ) {
                guard let replace else { return }
                Task {
                    // Les deux feuilles se ferment d'abord.
                    try? await Task.sleep(for: .milliseconds(900))
                    replace()
                }
            }
        }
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
