import StoreKit
import SwiftUI

/// Profil → Abonnement (spec 017, FR-1715) : carte de fidélité de l'essai, formule, échéance, gestion Apple ; écran d'achat
/// seulement sans abonnement.
struct SubscriptionSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var showPaywall = false
    @State private var showManage = false
    @State private var redeeming = false
    /// « Restaurer mes achats » sans abonnement trouvé.
    @State private var restoreMessage: String?

    var body: some View {
        let store = model.subscriptions
        SubPage("Abonnement", spacing: 16) {
            card(store.active)
            if let active = store.active {
                RowCard {
                    line("Formule", active.isYearly ? String(localized: "Annuelle") : String(localized: "Mensuelle"))
                    if let date = active.expiresAt { line(Self.dateLabel(active), date.formatted(date: .long, time: .omitted)) }
                }
                Button("Gérer mon abonnement") { showManage = true }
                    .buttonStyle(.market(.calm))
                    .accessibilityIdentifier("manageSubscription")
            } else {
                Button(store.isEligibleForTrial ? "Essayer 7 jours gratuitement" : "S'abonner") { showPaywall = true }
                    .buttonStyle(.market)
                    .accessibilityIdentifier("openPaywall")
            }
            if let restoreMessage {
                NoticeCard(palette: Theme.neutral, icon: "info", message: restoreMessage).accessibilityIdentifier("restoreMessage")
            }
            // Même ordre que l'écran d'achat (paywall) : « Restaurer mes achats », puis « J'ai un code ».
            RowCard {
                action("Restaurer mes achats", glyph: .icon("refresh"), id: "restoreSubscription") {
                    Task {
                        await store.restore()
                        withAnimation(Motion.snappy) {
                            restoreMessage = store.isSubscribed ? nil : String(localized: "Aucun abonnement à restaurer.")
                        }
                    }
                }
                action("Code promo App Store", glyph: .food("ticket"), id: "redeemCode") { redeeming = true }
            }
            NoteText("Un abonnement couvre tout le foyer.").padding(.horizontal, 4)
        }
        .task { await store.load() }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .manageSubscriptionsSheet(isPresented: $showManage)
        .offerCodeRedemption(isPresented: $redeeming) { _ in Task { await store.refresh() } }
        .onChange(of: showManage) { _, shown in if !shown { Task { await store.refresh() } } }
    }

    // MARK: Carte

    /// Sept pastilles : une par jour d'essai, toutes pleines une fois abonné.
    private func card(_ active: ActiveSubscription?) -> some View {
        let filled = active.map { $0.isTrial ? trialDay($0) : 7 } ?? 0
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                Text("Shreddish complet").font(Theme.display(23, .heavy, relativeTo: .title3)).tracking(-0.5)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                Spacer(minLength: 8)
                FoodImage("balance", size: 50).modifier(Bob(distance: 3))
            }
            HStack(spacing: 8) {
                ForEach(1...7, id: \.self) { day in
                    ZStack {
                        if day <= filled {
                            Circle().fill(Theme.onAccent)
                            Ico("check", size: 19).foregroundStyle(Theme.accent)
                        } else {
                            Circle().strokeBorder(Theme.onAccent.opacity(0.75), style: StrokeStyle(lineWidth: 2, dash: [4, 4]))
                        }
                    }
                    .frame(maxWidth: 38)
                    .aspectRatio(1, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: headline(active)).font(Theme.display(20, .bold, relativeTo: .headline))
                Text(verbatim: detail(active)).font(Theme.text(.subheadline))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.onAccent)
        .padding(20)
        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .floatingShadow()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(active == nil ? "noSubscription" : "activeSubscription")
    }

    private func trialDay(_ active: ActiveSubscription) -> Int {
        guard let end = active.expiresAt else { return 1 }
        let left = Int((end.timeIntervalSince(model.clock.now) / 86_400).rounded(.up))
        return min(max(8 - left, 1), 7)
    }

    private func headline(_ active: ActiveSubscription?) -> String {
        guard let active else { return String(localized: "Pas encore abonné") }
        if !active.willRenew { return String(localized: "Résilié") }
        return active.isTrial ? String(localized: "Essai, jour \(trialDay(active)) sur 7") : String(localized: "Abonnement actif")
    }

    private func detail(_ active: ActiveSubscription?) -> String {
        guard let active else {
            return String(localized: "Menus de la semaine, recettes, courses au prix réel, suivi : un abonnement pour tout le foyer.")
        }
        guard let date = active.expiresAt?.formatted(date: .long, time: .omitted) else { return String(localized: "Un abonnement couvre tout le foyer.") }
        if !active.willRenew { return String(localized: "Accès complet jusqu'au \(date).") }
        return active.isTrial ? String(localized: "Premier paiement le \(date).") : String(localized: "Renouvellement le \(date).")
    }

    private static func dateLabel(_ active: ActiveSubscription) -> LocalizedStringKey {
        if !active.willRenew { return "Fin de l'accès" }
        return active.isTrial ? "Premier paiement" : "Renouvellement"
    }

    // MARK: Lignes

    private func line(_ title: LocalizedStringKey, _ value: String) -> some View {
        MarketRow(title: Text(title)) {
            Text(verbatim: value).font(Theme.text(.subheadline, .bold)).foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func action(_ title: LocalizedStringKey, glyph: ArtTile.Glyph, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            MarketRow(title: Text(title)) { ArtTile(glyph: glyph, palette: Theme.neutral) } trailing: { RowChevron() }
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier(id)
    }
}
