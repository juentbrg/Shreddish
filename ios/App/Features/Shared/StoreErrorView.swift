import SwiftUI
import UserNotifications

/// Base locale illisible au lancement (spec 032 S-13) : réessayer, exporter le fichier brut, ou réinitialiser
/// après confirmation. Remplace l'ancien `fatalError`.
struct StoreErrorView: View {
    let retry: () -> Void
    @State private var confirmReset = false
    @State private var resetFailed = false

    var body: some View {
        let files = ModelContainerFactory.storeFiles().filter {
            (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
        }
        ScrollView {
            VStack(spacing: 0) {
                RadishView(height: 230, mood: .surprised).rotationEffect(.degrees(14)).modifier(Sway())
                    .frame(maxWidth: .infinity).padding(.vertical, 22).marketField(Theme.gold)
                FieldEdge(palette: Theme.gold)
                VStack(spacing: 12) {
                    Text("Impossible d'ouvrir tes données").font(Theme.display(33, .heavy, relativeTo: .title)).tracking(-0.8)
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    // swiftlint:disable:next line_length
                    Text("Tes repas, pesées et réglages n'ont pas pu être chargés. Réessaie ; si le problème persiste, exporte le fichier brut avant de réinitialiser.")
                        .font(Theme.text(.body)).foregroundStyle(Theme.muted)
                    if resetFailed {
                        Text("La réinitialisation a échoué.").font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.radishInk)
                    }
                    Button("Réessayer", action: retry)
                        .buttonStyle(.market)
                        .padding(.top, 10)
                        .accessibilityIdentifier("storeRetry")
                    if !files.isEmpty {
                        ShareLink(items: files) { IconText("Exporter le fichier brut", icon: "share") }.buttonStyle(.market(.card))
                    }
                    Button("Réinitialiser") { confirmReset = true }
                        .font(Theme.text(.body, .bold)).foregroundStyle(Theme.radishInk)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .buttonStyle(PressableStyle())
                        .accessibilityIdentifier("storeReset")
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .marketColumn(520)
                .padding(.vertical, 24)
            }
        }
        .background(Theme.paper.ignoresSafeArea())
        .sheet(isPresented: $confirmReset) {
            ConfirmSheet(
                glyph: .icon("trash"), title: Text("Réinitialiser les données ?"),
                message: Text("Repas, journal, pesées et réglages seront supprimés. Irréversible."), confirm: "Tout supprimer",
                confirmID: "confirmStoreReset", action: reset
            )
        }
    }

    private func reset() {
        do {
            try ModelContainerFactory.deleteStore()
            // Rappels de l'ancien planning : plus rien ne les recalcule avant la fin de l'accueil.
            UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
            NotificationService.removeDelivered()
            resetFailed = false
            retry()
        } catch {
            resetFailed = true
        }
    }
}
