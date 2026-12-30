import StoreKit
import SwiftUI

/// Abonnement (spec 017, FR-1715) en trois niveaux : formules et bouton d'achat (prix facturé en premier, essai de
/// 7 jours si l'identifiant Apple y a encore droit) ; « déjà abonné ou un code » (restauration, code unique) ;
/// conditions de renouvellement et liens conditions et confidentialité en pied (règle App Store 3.1.2).
/// Formules indisponibles : message, aucune promesse d'essai ni bouton d'achat.
struct PaywallView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String = Self.initialPlan
    @State private var buying = false
    @State private var isReloading = false
    @State private var redeemingStoreCode = false
    @State private var showsError = false
    /// « Restaurer mes achats » sans abonnement trouvé : message sous les actions.
    @State private var restoreMessage: String?

    /// Annuel présélectionné ; mensuel pour la capture de vérification App Store (`-uitest-mensuel`, Debug seulement).
    private static var initialPlan: String {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uitest-mensuel") { return SubscriptionStore.productIDs[1] }
        #endif
        return SubscriptionStore.productIDs[0]
    }

    private struct Benefit {
        let art: String
        let text: LocalizedStringKey
    }

    private let benefits = [
        Benefit(art: "riz", text: "Une semaine de menus calés sur tes cibles, chaque semaine"),
        Benefit(art: "ticket", text: "Courses chiffrées, paquets entiers, sans gaspillage"),
        Benefit(art: "panier", text: "Tout le foyer avec un seul abonnement"),
        Benefit(art: "balance", text: "Calibration sur tes pesées, suivi de tes progrès"),
    ]

    var body: some View {
        let store = model.subscriptions
        NavigationStack {
            SubPage("Ta semaine de repas, calée sur tes macros", palette: Theme.action, mood: .happy, spacing: 18) {
                benefitList
                plans
                if store.isPurchasePending {
                    NoticeCard(palette: Theme.neutral, icon: "info", message: String(localized: """
                        Achat en attente d'approbation. L'accès s'ouvrira dès qu'il sera accepté.
                        """))
                        .accessibilityIdentifier("purchasePending")
                }
                if offersTrial { trialSteps }
                otherActions
                legalFooter
            }
            .pinnedAction { purchaseBar }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { BarLabel(title: "Plus tard", icon: "x") }.tint(Theme.ink)
                        .accessibilityIdentifier("closePaywall")
                }
                if offersTrial {
                    ToolbarItem(placement: .topBarTrailing) {
                        Tag("7 jours gratuits, sans engagement", palette: Theme.leaf).fixedSize().accessibilityIdentifier("trialBadge")
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
            }
            .task { await store.load() }
            .onChange(of: store.hasServerAccess) { _, granted in if granted { dismiss() } }
            // Achat approuvé par un parent, ou fait sur un autre appareil, écran encore ouvert.
            .onChange(of: store.isSubscribed) { _, subscribed in if subscribed { dismiss() } }
            // Code d'offre App Store (partenaires, promotions : spec 028), saisi dans la feuille d'Apple.
            .offerCodeRedemption(isPresented: $redeemingStoreCode) { _ in
                Task {
                    await store.refresh()
                    if store.isSubscribed { dismiss() }
                }
            }
            .sheet(isPresented: $showsError) {
                ConfirmSheet(
                    glyph: .icon("card"), title: Text("Achat impossible"), message: Text(verbatim: store.purchaseError ?? ""), confirm: "Réessayer",
                    cancel: "Fermer", confirmID: "retryPurchase", action: buy
                )
            }
        }
    }

    private var offersTrial: Bool { model.subscriptions.isEligibleForTrial && !model.subscriptions.products.isEmpty }
    /// Formule choisie ; la première disponible si l'App Store n'a pas renvoyé celle-là.
    private var selectedProduct: Product? {
        let products = model.subscriptions.products
        return products.first { $0.id == selected } ?? products.first
    }

    // MARK: - Niveau 1 : promesse, formules, achat

    /// Ticket de caisse : ce que l'abonnement comprend.
    private var benefitList: some View {
        VStack(spacing: 0) {
            ForEach(Array(benefits.enumerated()), id: \.offset) { index, benefit in
                if index > 0 { DashedLine() }
                HStack(spacing: 14) {
                    FoodImage(benefit.art, size: 40)
                    Text(benefit.text).font(Theme.text(.body)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 10)
                .accessibilityElement(children: .combine)
            }
        }
        .receiptPaper()
    }

    @ViewBuilder private var plans: some View {
        let store = model.subscriptions
        if !store.products.isEmpty {
            VStack(spacing: 12) {
                ForEach(store.products, id: \.id) { planCard($0) }
            }
            .sensoryFeedback(.selection, trigger: selected)
        } else if store.productsLoaded, !isReloading {
            VStack(spacing: 12) {
                VStack(spacing: 3) {
                    Text("Formules indisponibles pour le moment").font(Theme.display(20, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                    NoteText("Réessaie un peu plus tard.")
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("plansUnavailable")
                Button {
                    isReloading = true
                    Task {
                        await store.load()
                        isReloading = false
                    }
                } label: { IconText("Réessayer", icon: "refresh") }
                    .buttonStyle(.market(.card))
                    .accessibilityIdentifier("reloadPlans")
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .softCard(Theme.neutral)
        } else {
            VStack(spacing: 12) {
                ForEach(0..<2, id: \.self) { _ in skeleton }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Chargement des formules")
        }
    }

    private var skeleton: some View {
        HStack(spacing: 14) {
            Circle().frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 8) {
                Capsule().frame(width: 104, height: 16)
                Capsule().frame(width: 156, height: 12)
            }
            Spacer()
            Capsule().frame(width: 70, height: 24)
        }
        .foregroundStyle(Theme.well)
        .phaseAnimator(Motion.isReduced ? [1.0] : [1.0, 0.45]) { view, opacity in view.opacity(opacity) } animation: { _ in .easeInOut(duration: 0.8) }
        .marketCard()
    }

    private func planCard(_ product: Product) -> some View {
        let store = model.subscriptions
        let isSelected = selectedProduct?.id == product.id
        let yearly = product.subscription?.subscriptionPeriod.unit == .year
        return Button {
            withAnimation(.snappy(duration: 0.25)) { selected = product.id }
        } label: {
            HStack(alignment: .center, spacing: 14) {
                CheckCircle(isOn: isSelected)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(yearly ? "Annuel" : "Mensuel").font(Theme.display(21, .bold, relativeTo: .headline))
                        if yearly, let savings = store.yearlySavingsPercent {
                            Tag(Format.percent(-Double(savings) / 100), palette: Theme.leaf)
                        }
                    }
                    if let detail = yearly ? Self.monthlyEquivalent(product) : String(localized: "Sans engagement") { NoteText(detail) }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 0) {
                    Text(product.displayPrice).font(Theme.display(23, .heavy, relativeTo: .title3))
                    NoteText(yearly ? "par an" : "par mois")
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(18)
            .background { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.card).marketShadow() }
            .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Theme.accent, lineWidth: isSelected ? 3 : 0) }
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(SpringPressStyle())
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("plan-\(product.id)")
    }

    /// Essai : ce qui se passe aujourd'hui, puis au 7e jour (premier paiement sauf résiliation).
    private var trialSteps: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 0) {
                Circle().fill(Theme.leaf.bar).frame(width: 16, height: 16)
                LinearGradient(colors: [Theme.leaf.bar, Theme.accent], startPoint: .top, endPoint: .bottom).frame(width: 4)
                Circle().fill(Theme.accent).frame(width: 16, height: 16)
            }
            .padding(.vertical, 4)
            VStack(alignment: .leading, spacing: 14) {
                trialStep("Aujourd'hui", Text("Accès complet, rien à payer"))
                trialStep("Jour 7", Text(priceAfterTrial))
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .marketCard()
        .accessibilityElement(children: .combine)
    }

    private func trialStep(_ title: LocalizedStringKey, _ text: Text) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(Theme.text(.body, .bold)).foregroundStyle(Theme.ink)
            text.font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
        }
    }

    private var priceAfterTrial: String {
        guard let product = selectedProduct else { return "" }
        return product.subscription?.subscriptionPeriod.unit == .year
            ? String(localized: "Premier paiement de \(product.displayPrice) par an, sauf si tu résilies au moins 24 h avant")
            : String(localized: "Premier paiement de \(product.displayPrice) par mois, sauf si tu résilies au moins 24 h avant")
    }

    @ViewBuilder private var purchaseBar: some View {
        if let product = selectedProduct {
            Button(action: buy) {
                if buying {
                    HStack(spacing: 10) { RadishLoader(height: 40, slices: 3); Text(verbatim: "App Store…") }
                } else {
                    Text(offersTrial ? "Essayer 7 jours gratuitement" : "S'abonner")
                }
            }
            .buttonStyle(.market)
            .disabled(buying)
            .accessibilityIdentifier("startTrial")
            NoteText(Self.billingLine(product, trial: offersTrial)).multilineTextAlignment(.center)
            legalLinks
        }
    }

    /// Toujours visibles sous le prix (règle App Store 3.1.2).
    private var legalLinks: some View {
        HStack(spacing: 18) {
            NavigationLink("Conditions d'utilisation") {
                LegalText(title: "Conditions", text: LegalTexts.terms)
            }
            NavigationLink("Confidentialité") {
                LegalText(title: "Politique de confidentialité", text: LegalTexts.privacy)
            }
        }
        .font(Theme.text(.footnote, .semibold))
        .tint(Theme.accent)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("paywallLegal")
    }

    private func buy() {
        guard let product = selectedProduct, !buying else { return }
        let store = model.subscriptions
        buying = true
        Task {
            await store.purchase(product)
            buying = false
            if store.isSubscribed { dismiss() } else if store.purchaseError != nil { showsError = true }
        }
    }

    // MARK: - Niveau 2 : déjà abonné ou un code

    private var otherActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            RowCard {
                actionRow("Restaurer mes achats", glyph: .icon("refresh"), id: "restorePurchases") {
                    Task {
                        let message = await model.subscriptions.restore()
                        // Abonnement retrouvé : feuille fermée ; sinon, un retour visible.
                        if model.subscriptions.isSubscribed { dismiss() } else {
                            withAnimation(Motion.snappy) { restoreMessage = message }
                        }
                    }
                }
                // Code promo App Store (spec 028), saisi dans la feuille d'Apple.
                actionRow("Code promo App Store", glyph: .food("ticket"), id: "paywallCode") { redeemingStoreCode = true }
            }
            if let restoreMessage {
                NoticeCard(palette: Theme.neutral, icon: "info", message: restoreMessage).accessibilityIdentifier("restoreMessage")
            }
        }
    }

    private func actionRow(_ title: LocalizedStringKey, glyph: ArtTile.Glyph, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            MarketRow(title: Text(title)) { ArtTile(glyph: glyph, palette: Theme.neutral) } trailing: { RowChevron() }
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier(id)
    }

    // MARK: - Niveau 3 : renouvellement et mentions

    private var legalFooter: some View {
        VStack(alignment: .leading, spacing: 10) {
            NoteText(model.subscriptions.isEligibleForTrial ? String(localized: """
                Renouvellement automatique à la fin de l'essai. Sans engagement : résilie à tout moment dans les \
                réglages de ton identifiant Apple, au moins 24 h avant la fin de l'essai pour ne rien payer.
                """) : String(localized: """
                Renouvellement automatique. Sans engagement : résilie à tout moment dans les réglages de ton \
                identifiant Apple, au moins 24 h avant la fin de la période en cours.
                """))
            if selectedProduct == nil { legalLinks }
        }
        .padding(.horizontal, 4)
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
