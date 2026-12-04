import StoreKit
import SwiftUI

/// Abonnement (spec 017, FR-1715) : avantages, deux formules, essai de 7 jours si l'identifiant Apple y a
/// encore droit, restauration, liens conditions et confidentialité (règle App Store 3.1.2).
struct PaywallView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String = SubscriptionStore.productIDs[0]
    @State private var buying = false
    @State private var redeeming = false

    private let benefits = [
        ("fork.knife", String(localized: "Une semaine de menus calés sur tes cibles, chaque semaine")),
        ("cart", String(localized: "Courses au prix réel, paquets entiers, sans gaspillage")),
        ("person.2", String(localized: "Tout le foyer avec un seul abonnement")),
        ("chart.line.downtrend.xyaxis", String(localized: "Calibration sur tes pesées, suivi de tes progrès")),
    ]

    var body: some View {
        let store = model.subscriptions
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Continue avec Shreddish")
                        .font(Theme.display(28, .heavy, relativeTo: .title))
                        .foregroundStyle(Theme.ink)
                    ForEach(benefits, id: \.1) { icon, text in
                        Label(text, systemImage: icon).font(Theme.text(.body))
                    }
                    ForEach(store.products, id: \.id) { product in
                        planCard(product)
                    }
                    if store.products.isEmpty {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                    Button {
                        guard let product = store.products.first(where: { $0.id == selected }) else { return }
                        buying = true
                        Task {
                            await store.purchase(product)
                            buying = false
                            if store.isSubscribed { dismiss() }
                        }
                    } label: {
                        Text(buying ? "…" : store.isEligibleForTrial
                            ? String(localized: "Essayer 7 jours gratuitement") : String(localized: "S'abonner"))
                    }
                    .buttonStyle(PillButtonStyle())
                    .disabled(store.products.isEmpty || buying)
                    .accessibilityIdentifier("startTrial")
                    if let error = store.purchaseError {
                        Text(error).font(Theme.text(.footnote)).foregroundStyle(Theme.tomato)
                    }
                    Text(store.isEligibleForTrial ? String(localized: """
                        Renouvellement automatique à la fin de l'essai. Sans engagement : résilie à tout moment dans les \
                        réglages de ton identifiant Apple, au moins 24 h avant la fin de l'essai pour ne rien payer.
                        """) : String(localized: """
                        Renouvellement automatique. Sans engagement : résilie à tout moment dans les réglages de ton \
                        identifiant Apple, au moins 24 h avant la fin de la période en cours.
                        """))
                        .font(Theme.text(.caption))
                        .foregroundStyle(Theme.muted)
                    HStack {
                        Button("Restaurer mes achats") { Task { await store.restore() } }
                        Spacer()
                        Button("J'ai un code") { redeeming = true }
                            .accessibilityIdentifier("redeemCode")
                    }
                    .font(Theme.text(.footnote, .semibold))
                    // Serveur configuré : accès par code d'invitation (spec 031, testeurs).
                    if model.server != nil {
                        NavigationLink("J'ai un code d'invitation") { InviteCodeView() }
                            .font(Theme.text(.footnote, .semibold))
                            .accessibilityIdentifier("inviteFromPaywall")
                    }
                    HStack {
                        NavigationLink("Conditions d'utilisation") {
                            LegalText(title: "Conditions", text: LegalTexts.terms)
                        }
                        Spacer()
                        NavigationLink("Confidentialité") {
                            LegalText(title: "Confidentialité", text: LegalTexts.privacy)
                        }
                    }
                    .font(Theme.text(.footnote, .semibold))
                    .accessibilityIdentifier("paywallLegal")
                }
                .padding(20)
            }
            .paperBackground()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Plus tard") { dismiss() } }
            }
            .task { await store.load() }
            .onChange(of: store.hasServerAccess) { _, granted in if granted { dismiss() } }
            // Code d'offre App Store (partenaires, promotions : spec 028), saisi dans la feuille d'Apple.
            .offerCodeRedemption(isPresented: $redeeming) { _ in
                Task {
                    await store.refresh()
                    if store.isSubscribed { dismiss() }
                }
            }
        }
    }

    private func planCard(_ product: Product) -> some View {
        let store = model.subscriptions
        let isSelected = selected == product.id
        let yearly = product.subscription?.subscriptionPeriod.unit == .year
        return Button {
            selected = product.id
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(product.displayName).font(Theme.text(.headline, .semibold))
                    Text(Self.priceLine(product.displayPrice, yearly: yearly, trial: store.isEligibleForTrial))
                        .font(Theme.text(.subheadline))
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                if yearly, let savings = store.yearlySavingsPercent {
                    Text(verbatim: "−\(savings) %").font(Theme.text(.caption, .bold)).padding(6).background(Theme.wheat, in: Capsule())
                }
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? Theme.accent : Theme.muted)
            }
            .foregroundStyle(Theme.ink)
            .card()
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(isSelected ? Theme.accent : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("plan-\(product.id)")
    }

    private static func priceLine(_ price: String, yearly: Bool, trial: Bool) -> String {
        switch (yearly, trial) {
        case (true, true): String(localized: "\(price) par an · 7 jours offerts")
        case (false, true): String(localized: "\(price) par mois · 7 jours offerts")
        case (true, false): String(localized: "\(price) par an")
        case (false, false): String(localized: "\(price) par mois")
        }
    }
}
