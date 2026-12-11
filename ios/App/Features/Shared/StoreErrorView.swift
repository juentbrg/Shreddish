import SwiftUI

/// Base locale illisible au lancement (spec 032 S-13) : réessayer, exporter le fichier brut, ou réinitialiser
/// après confirmation. Remplace l'ancien `fatalError`.
struct StoreErrorView: View {
    let retry: () -> Void
    @State private var confirmReset = false
    @State private var resetFailed = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Image(systemName: "externaldrive.badge.exclamationmark")
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                    .padding(.top, 48)
                Text("Impossible d'ouvrir tes données")
                    .font(Theme.display(22, .bold, relativeTo: .title2))
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                // swiftlint:disable:next line_length
                Text("Tes repas, pesées et réglages n'ont pas pu être chargés. Réessaie ; si le problème persiste, exporte le fichier brut avant de réinitialiser.")
                    .font(Theme.text(.subheadline))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if resetFailed {
                    Text("La réinitialisation a échoué.")
                        .font(Theme.text(.subheadline))
                        .foregroundStyle(Theme.tomatoInk)
                }
                Button("Réessayer", action: retry)
                    .buttonStyle(PillButtonStyle())
                    .padding(.top, 8)
                    .accessibilityIdentifier("storeRetry")
                let files = ModelContainerFactory.storeFiles().filter {
                    (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
                }
                if !files.isEmpty {
                    ShareLink(items: files) {
                        Text("Exporter le fichier brut")
                    }
                    .buttonStyle(PillButtonStyle(prominent: false))
                }
                Button(role: .destructive) {
                    confirmReset = true
                } label: {
                    Text("Réinitialiser")
                        .font(Theme.text(.body, .semibold))
                        .foregroundStyle(Theme.tomatoInk)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Theme.tomatoSoft, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("storeReset")
                .confirmationDialog("Réinitialiser les données ?", isPresented: $confirmReset, titleVisibility: .visible) {
                    Button("Tout supprimer", role: .destructive, action: reset)
                } message: {
                    Text("Repas, journal, pesées et réglages seront supprimés. Irréversible.")
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            .frame(maxWidth: Theme.readableWidth)
            .frame(maxWidth: .infinity)
        }
        .paperBackground()
    }

    private func reset() {
        do {
            try ModelContainerFactory.deleteStore()
            resetFailed = false
            retry()
        } catch {
            resetFailed = true
        }
    }
}
