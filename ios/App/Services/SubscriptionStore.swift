import Foundation
import Observation
import StoreKit

/// Abonnement (spec 017, FR-1715) : mensuel 9,99 €, annuel 69,99 €, essai de 7 jours.
/// La première semaine est offerte avant toute demande de paiement (FR-1717). En build Debug, accès complet.
@MainActor
@Observable
final class SubscriptionStore {
    static let productIDs = ["app.shreddish.yearly", "app.shreddish.monthly"]
    static let freeWeekKey = "freeWeekUsed"

    private(set) var products: [Product] = []
    private(set) var isSubscribed = false
    /// Abonnement en cours, affiché dans les réglages ; `nil` sans abonnement.
    private(set) var active: ActiveSubscription?
    /// Essai de 7 jours encore possible pour cet identifiant Apple (offre d'introduction, une seule fois).
    /// Vrai tant que StoreKit n'a pas répondu : Apple n'applique de toute façon l'offre qu'aux éligibles.
    private(set) var isEligibleForTrial = true
    private(set) var purchaseError: String?
    private let defaults: UserDefaults
    /// Paiement exigé (Release) ; en Debug et en test, l'app reste utilisable sans abonnement.
    let isEnforced: Bool
    private var updates: Task<Void, Never>?

    init(enforced: Bool, defaults: UserDefaults = .standard) {
        isEnforced = enforced
        self.defaults = defaults
        updates = Task { [weak self] in
            // Droits déjà acquis chargés dès le lancement (`Transaction.updates` ne les rejoue pas).
            await self?.refresh()
            for await update in Transaction.updates {
                if case let .verified(transaction) = update { await transaction.finish() }
                await self?.refresh()
            }
        }
    }

    /// Première semaine générée : la suivante demandera l'abonnement.
    var freeWeekUsed: Bool {
        get { defaults.bool(forKey: Self.freeWeekKey) }
        set { defaults.set(newValue, forKey: Self.freeWeekKey) }
    }

    /// Génération autorisée : abonné, première semaine, ou paiement non exigé.
    var hasAccess: Bool { !isEnforced || isSubscribed || !freeWeekUsed }

    func load() async {
        if products.isEmpty {
            products = ((try? await Product.products(for: Self.productIDs)) ?? [])
                .sorted { Self.productIDs.firstIndex(of: $0.id) ?? 0 < Self.productIDs.firstIndex(of: $1.id) ?? 0 }
        }
        if let subscription = products.first?.subscription {
            isEligibleForTrial = await subscription.isEligibleForIntroOffer
        }
        await refresh()
    }

    func refresh() async {
        var current: Transaction?
        for await entitlement in Transaction.currentEntitlements {
            if case let .verified(transaction) = entitlement, transaction.revocationDate == nil,
               Self.productIDs.contains(transaction.productID) {
                current = transaction
            }
        }
        isSubscribed = current != nil
        guard let current else {
            active = nil
            return
        }
        var willRenew = true
        if let group = current.subscriptionGroupID,
           let statuses = try? await Product.SubscriptionInfo.status(for: group),
           let status = statuses.first(where: { status in
               if case let .verified(info) = status.transaction { info.id == current.id } else { false }
           }),
           case let .verified(renewal) = status.renewalInfo {
            willRenew = renewal.willAutoRenew
        }
        active = ActiveSubscription(
            productID: current.productID, expiresAt: current.expirationDate,
            isTrial: current.offer?.type == .introductory, willRenew: willRenew
        )
    }

    /// Réduction de l'annuel face à douze mois du mensuel, en pourcentage entier ; `nil` si non significative.
    var yearlySavingsPercent: Int? {
        guard let yearly = products.first(where: { $0.subscription?.subscriptionPeriod.unit == .year }),
              let monthly = products.first(where: { $0.subscription?.subscriptionPeriod.unit == .month }) else {
            return nil
        }
        return Self.savingsPercent(yearly: yearly.price, monthly: monthly.price)
    }

    nonisolated static func savingsPercent(yearly: Decimal, monthly: Decimal) -> Int? {
        let fullYear = (monthly * 12 as NSDecimalNumber).doubleValue
        guard fullYear > 0 else { return nil }
        let percent = Int(((1 - (yearly as NSDecimalNumber).doubleValue / fullYear) * 100).rounded(.down))
        return percent >= 5 ? percent : nil
    }

    func purchase(_ product: Product) async {
        purchaseError = nil
        do {
            switch try await product.purchase() {
            case let .success(.verified(transaction)):
                await transaction.finish()
                await refresh()
            case .success(.unverified):
                purchaseError = String(localized: "Achat non vérifié par Apple.")
            case .pending, .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            purchaseError = String(localized: "Achat impossible : réessaie plus tard.")
        }
    }

    func restore() async {
        try? await AppStore.sync()
        await refresh()
    }
}

/// Abonnement en cours (réglages → Abonnement).
struct ActiveSubscription: Equatable {
    let productID: String
    let expiresAt: Date?
    /// Pendant l'essai gratuit de 7 jours.
    let isTrial: Bool
    /// Renouvellement automatique actif ; faux après résiliation (accès jusqu'à `expiresAt`).
    let willRenew: Bool

    var isYearly: Bool { productID == "app.shreddish.yearly" }
}
