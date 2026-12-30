import SwiftUI

/// Repas tout juste remplacé : remettre l'ancien (recette et statut compris) ou fermer.
struct UndoReplacementCard: View {
    let name: String
    let undo: () -> Void
    let dismiss: () -> Void

    var body: some View {
        NoticeCard(palette: Theme.leaf, icon: "swap", message: String(localized: "« \(name) » a été remplacé."), dismiss: dismiss) {
            Button("Remettre l'ancien repas", action: undo)
                .buttonStyle(.market(.tinted(Theme.leaf)))
                .accessibilityIdentifier("undoReplacement")
        }
    }
}
