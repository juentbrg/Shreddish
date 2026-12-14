import StoreKit
import SwiftUI

/// Réglages → Abonnement (spec 017, FR-1715) : formule en cours, essai, renouvellement, gestion Apple ;
/// écran d'achat seulement sans abonnement.
struct SubscriptionSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var showPaywall = false
    @State private var showManage = false
    @State private var redeeming = false
    /// « Restaurer mes achats » sans abonnement trouvé.
    @State private var restoreMessage: String?

    var body: some View {
        let store = model.subscriptions
        List {
            Section {
                PageHero(
                    symbol: "sparkles", tint: Theme.wheatInk,
                    title: store.active.map { $0.isTrial ? String(localized: "Essai en cours") : String(localized: "Abonnement actif") }
                        ?? String(localized: "Shreddish complet"),
                    message: String(localized: """
                        Menus de la semaine, recettes, courses au prix \
                        réel, suivi : un abonnement pour tout le foyer.
                        """)
                )
            }
            if let active = store.active {
                Section {
                    LabeledContent("Formule", value: active.isYearly ? String(localized: "Annuelle") : String(localized: "Mensuelle"))
                    if let date = active.expiresAt {
                        LabeledContent(Self.dateLabel(active), value: date.formatted(date: .long, time: .omitted))
                    }
                } header: {
                    ListHeader { Text(active.isTrial ? "Essai gratuit en cours" : "Abonnement actif") }
                } footer: {
                    if !active.willRenew {
                        ListFooter { Text("Résilié : accès complet jusqu'à la date de fin.") }
                    }
                }
                .accessibilityIdentifier("activeSubscription")
                Section {
                    Button("Gérer mon abonnement", systemImage: "creditcard") { showManage = true }
                        .accessibilityIdentifier("manageSubscription")
                }
            } else {
                Section {
                    // Action principale de l'écran : bouton plein, couleur de l'app (pas une ligne de liste).
                    Button(
                        store.isEligibleForTrial ? "Essayer 7 jours gratuitement" : "S'abonner",
                        systemImage: "sparkles"
                    ) { showPaywall = true }
                    .buttonStyle(PillButtonStyle())
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .accessibilityIdentifier("openPaywall")
                } footer: {
                    ListFooter { Text("Un abonnement couvre tout le foyer.") }
                }
            }
            // Même ordre que l'écran d'achat (paywall) : « Restaurer mes achats », puis « J'ai un code ».
            Section {
                Button("Restaurer mes achats", systemImage: "arrow.clockwise") {
                    Task {
                        await store.restore()
                        restoreMessage = store.isSubscribed ? nil : String(localized: "Aucun abonnement à restaurer.")
                    }
                }
                .accessibilityIdentifier("restoreSubscription")
                Button("Code promo App Store", systemImage: "ticket") { redeeming = true }
                    .accessibilityIdentifier("redeemCode")
            } footer: {
                if let restoreMessage {
                    ListFooter { Text(restoreMessage) }.accessibilityIdentifier("restoreMessage")
                }
            }
        }
        .themedList()
        .navigationTitle("Abonnement")
        .task { await store.load() }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .manageSubscriptionsSheet(isPresented: $showManage)
        .offerCodeRedemption(isPresented: $redeeming) { _ in Task { await store.refresh() } }
        .onChange(of: showManage) { _, shown in if !shown { Task { await store.refresh() } } }
    }

    private static func dateLabel(_ active: ActiveSubscription) -> LocalizedStringKey {
        if !active.willRenew { return "Fin de l'accès" }
        return active.isTrial ? "Premier paiement" : "Renouvellement"
    }
}
