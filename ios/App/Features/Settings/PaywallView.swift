import StoreKit
import SwiftUI

/// Abonnement (spec 017, FR-1715) en trois niveaux : formules et bouton d'achat (prix facturé en premier, essai de
/// 7 jours si l'identifiant Apple y a encore droit) ; « déjà abonné ou un code » (restauration, code unique) ;
/// conditions de renouvellement et liens conditions et confidentialité en pied (règle App Store 3.1.2).
/// Formules indisponibles : message, aucune promesse d'essai ni bouton d'achat.
struct PaywallView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String = SubscriptionStore.productIDs[0]
    @State private var buying = false
    @State private var redeemingStoreCode = false
    /// « Restaurer mes achats » sans abonnement trouvé : message sous les actions.
    @State private var restoreMessage: String?

    private struct Benefit {
        let symbol: String
        let soft: Color
        let ink: Color
        let text: LocalizedStringKey
    }

    private let benefits = [
        Benefit(symbol: "fork.knife", soft: Theme.protein.soft, ink: Theme.protein.ink,
                text: "Une semaine de menus calés sur tes cibles, chaque semaine"),
        Benefit(symbol: "cart", soft: Theme.successSoft, ink: Theme.success,
                text: "Courses au prix réel, paquets entiers, sans gaspillage"),
        Benefit(symbol: "person.2", soft: Theme.fat.soft, ink: Theme.fat.ink, text: "Tout le foyer avec un seul abonnement"),
        Benefit(symbol: "chart.line.downtrend.xyaxis", soft: Theme.wheat, ink: Theme.wheatInk,
                text: "Calibration sur tes pesées, suivi de tes progrès"),
    ]

    var body: some View {
        let store = model.subscriptions
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    benefitList
                    plans
                    if offersTrial { trialSteps }
                    otherActions
                    legalFooter
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) { purchaseBar }
            .paperBackground()
            // Fond de barre : « Plus tard » ne flotte jamais sur le texte qui défile (QA 2026-12).
            .toolbarBackground(Theme.paper, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Plus tard") { dismiss() } }
            }
            .task { await store.load() }
            .onChange(of: store.hasServerAccess) { _, granted in if granted { dismiss() } }
            // Code d'offre App Store (partenaires, promotions : spec 028), saisi dans la feuille d'Apple.
            .offerCodeRedemption(isPresented: $redeemingStoreCode) { _ in
                Task {
                    await store.refresh()
                    if store.isSubscribed { dismiss() }
                }
            }
        }
    }

    private var offersTrial: Bool { model.subscriptions.isEligibleForTrial && !model.subscriptions.products.isEmpty }
    private var selectedProduct: Product? { model.subscriptions.products.first { $0.id == selected } }

    // MARK: - Niveau 1 : promesse, formules, achat

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Shreddish complet")
                .font(Theme.text(.caption, .bold))
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(Theme.wheatInk)
            Text("Ta semaine de repas, calée sur tes macros")
                .font(Theme.display(30, .heavy, relativeTo: .largeTitle))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if offersTrial {
                Label("7 jours gratuits, sans engagement", systemImage: "gift.fill")
                    .font(Theme.text(.subheadline, .semibold))
                    .foregroundStyle(Theme.success)
                    .padding(.vertical, 6)
                    .padding(.horizontal, 12)
                    .background(Theme.successSoft, in: Capsule())
                    .accessibilityIdentifier("trialBadge")
            }
        }
        .padding(.top, 4)
    }

    private var benefitList: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(benefits, id: \.symbol) { benefit in
                HStack(spacing: 12) {
                    Image(systemName: benefit.symbol)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(benefit.ink)
                        .frame(width: 34, height: 34)
                        .background(benefit.soft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text(benefit.text)
                        .font(Theme.text(.callout))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    @ViewBuilder private var plans: some View {
        let store = model.subscriptions
        if !store.products.isEmpty {
            VStack(spacing: 10) {
                ForEach(store.products, id: \.id) { planCard($0) }
            }
            .sensoryFeedback(.selection, trigger: selected)
        } else if store.productsLoaded {
            Label {
                Text("Formules indisponibles pour le moment. Réessaie un peu plus tard.")
                    .font(Theme.text(.callout))
                    .foregroundStyle(Theme.muted)
            } icon: {
                Image(systemName: "wifi.exclamationmark").foregroundStyle(Theme.muted)
            }
            .card()
            .accessibilityIdentifier("plansUnavailable")
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        }
    }

    private func planCard(_ product: Product) -> some View {
        let store = model.subscriptions
        let isSelected = selected == product.id
        let yearly = product.subscription?.subscriptionPeriod.unit == .year
        return Button {
            withAnimation(.snappy(duration: 0.25)) { selected = product.id }
        } label: {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(isSelected ? Theme.accent : Theme.muted.opacity(0.6))
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(yearly ? "Annuel" : "Mensuel").font(Theme.text(.headline, .bold))
                        if yearly, let savings = store.yearlySavingsPercent {
                            Text(verbatim: Format.percent(-Double(savings) / 100))
                                .font(Theme.text(.caption, .bold))
                                .foregroundStyle(Theme.onAccent)
                                .padding(.vertical, 3)
                                .padding(.horizontal, 8)
                                .background(Theme.accent, in: Capsule())
                        }
                    }
                    if let detail = yearly ? Self.monthlyEquivalent(product) : String(localized: "Sans engagement") {
                        Text(detail)
                            .font(Theme.text(.footnote))
                            .foregroundStyle(Theme.muted)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(product.displayPrice).font(Theme.display(20, .heavy, relativeTo: .title3))
                    Text(yearly ? "par an" : "par mois").font(Theme.text(.caption)).foregroundStyle(Theme.muted)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(16)
            .background(isSelected ? Theme.tomatoSoft.opacity(0.45) : Theme.card,
                        in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(isSelected ? Theme.accent : Theme.line, lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("plan-\(product.id)")
    }

    /// Essai : ce qui se passe aujourd'hui, puis au 7e jour (premier paiement sauf résiliation).
    private var trialSteps: some View {
        VStack(alignment: .leading, spacing: 0) {
            trialStep(symbol: "lock.open.fill", tint: Theme.success, title: "Aujourd'hui",
                      text: Text("Accès complet, rien à payer"), last: false)
            trialStep(symbol: "creditcard.fill", tint: Theme.accent, title: "Jour 7",
                      text: Text(priceAfterTrial), last: true)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private func trialStep(symbol: String, tint: Color, title: LocalizedStringKey, text: Text, last: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.card)
                    .frame(width: 26, height: 26)
                    .background(tint, in: Circle())
                if !last {
                    Rectangle().fill(Theme.line).frame(width: 2, height: 22)
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.text(.subheadline, .bold)).foregroundStyle(Theme.ink)
                text.font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
            }
            .padding(.top, 3)
        }
    }

    private var priceAfterTrial: String {
        guard let product = selectedProduct else { return "" }
        return product.subscription?.subscriptionPeriod.unit == .year
            ? String(localized: "Premier paiement de \(product.displayPrice) par an, sauf si tu résilies avant")
            : String(localized: "Premier paiement de \(product.displayPrice) par mois, sauf si tu résilies avant")
    }

    @ViewBuilder private var purchaseBar: some View {
        let store = model.subscriptions
        if let product = selectedProduct {
            VStack(spacing: 8) {
                Button {
                    buying = true
                    Task {
                        await store.purchase(product)
                        buying = false
                        if store.isSubscribed { dismiss() }
                    }
                } label: {
                    if buying { ProgressView().tint(Theme.onAccent) } else {
                        Text(offersTrial ? "Essayer 7 jours gratuitement" : "S'abonner")
                    }
                }
                .buttonStyle(PillButtonStyle())
                .disabled(buying)
                .accessibilityIdentifier("startTrial")
                Text(Self.billingLine(product, trial: offersTrial))
                    .font(Theme.text(.caption))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                if let error = store.purchaseError {
                    Text(error).font(Theme.text(.footnote)).foregroundStyle(Theme.tomato)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background { bottomBarBackground }
        }
    }

    /// Fond du bas : papier avec un léger fondu au-dessus, sans bande blanche.
    private var bottomBarBackground: some View {
        Theme.paper
            .overlay(alignment: .top) { Theme.line.frame(height: 1) }
            .ignoresSafeArea(edges: .bottom)
    }

    // MARK: - Niveau 2 : déjà abonné ou un code

    private var otherActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Déjà abonné ou un code ?")
                .font(Theme.text(.footnote, .semibold))
                .foregroundStyle(Theme.muted)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                actionRow("Restaurer mes achats", symbol: "arrow.clockwise", id: "restorePurchases") {
                    Task {
                        await model.subscriptions.restore()
                        // Abonnement retrouvé : feuille fermée ; sinon, un retour visible.
                        if model.subscriptions.isSubscribed { dismiss() } else {
                            restoreMessage = String(localized: "Aucun abonnement à restaurer.")
                        }
                    }
                }
                Divider().padding(.leading, 50)
                // Code promo App Store (spec 028), saisi dans la feuille d'Apple.
                actionRow("Code promo App Store", symbol: "ticket", id: "paywallCode") { redeemingStoreCode = true }
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            if let restoreMessage {
                Text(restoreMessage)
                    .font(Theme.text(.footnote))
                    .foregroundStyle(Theme.muted)
                    .padding(.leading, 4)
                    .accessibilityIdentifier("restoreMessage")
            }
        }
    }

    private func actionRow(_ title: LocalizedStringKey, symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 26)
                Text(title).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.muted.opacity(0.6))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    // MARK: - Niveau 3 : renouvellement et mentions

    private var legalFooter: some View {
        VStack(spacing: 10) {
            Text(model.subscriptions.isEligibleForTrial ? String(localized: """
                Renouvellement automatique à la fin de l'essai. Sans engagement : résilie à tout moment dans les \
                réglages de ton identifiant Apple, au moins 24 h avant la fin de l'essai pour ne rien payer.
                """) : String(localized: """
                Renouvellement automatique. Sans engagement : résilie à tout moment dans les réglages de ton \
                identifiant Apple, au moins 24 h avant la fin de la période en cours.
                """))
            HStack(spacing: 6) {
                NavigationLink("Conditions d'utilisation") {
                    LegalText(title: "Conditions", text: LegalTexts.terms)
                }
                Text(verbatim: "·")
                NavigationLink("Politique de confidentialité") {
                    LegalText(title: "Politique de confidentialité", text: LegalTexts.privacy)
                }
            }
            .font(Theme.text(.caption, .semibold))
            .tint(Theme.muted)
            .accessibilityIdentifier("paywallLegal")
        }
        .font(Theme.text(.caption2))
        .foregroundStyle(Theme.muted)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 8)
    }

    // MARK: - Textes de prix

    /// Annuel : équivalent mensuel, sous le prix facturé (qui reste le plus visible). Calculé en `Decimal` et arrondi
    /// au centime par le format du prix (49,99 € / 12 → 4,17 €) ; absent si le prix numérique est douteux.
    private static func monthlyEquivalent(_ product: Product) -> String? {
        guard SubscriptionStore.hasReliablePrice(product) else { return nil }
        let monthly = Format.printable((product.price / 12).formatted(product.priceFormatStyle))
        return String(localized: "soit \(monthly) par mois")
    }

    private static func billingLine(_ product: Product, trial: Bool) -> String {
        let yearly = product.subscription?.subscriptionPeriod.unit == .year
        let price = product.displayPrice
        return switch (yearly, trial) {
        case (true, true): String(localized: "7 jours gratuits, puis \(price) par an. Résiliable à tout moment.")
        case (false, true): String(localized: "7 jours gratuits, puis \(price) par mois. Résiliable à tout moment.")
        case (true, false): String(localized: "\(price) par an. Résiliable à tout moment.")
        case (false, false): String(localized: "\(price) par mois. Résiliable à tout moment.")
        }
    }
}
