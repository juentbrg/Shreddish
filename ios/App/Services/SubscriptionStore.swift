import Foundation
import Observation
import StoreKit

/// Abonnement (spec 017, FR-1715) : mensuel 7,99 €, annuel 49,99 €, essai Apple de 7 jours, seule période
/// gratuite (offre d'introduction, une fois par identifiant Apple). En build Debug, accès complet.
/// Transactions vérifiées envoyées au backend quand il est configuré (`EntitlementSync`).
@MainActor
@Observable
final class SubscriptionStore {
    static let productIDs = ["app.shreddish.yearly", "app.shreddish.monthly"]
    static let accountTokenKey = "appAccountToken"

    private(set) var products: [Product] = []
    /// Réponse de l'App Store reçue (formules éventuellement absentes : réseau, build sans configuration StoreKit).
    private(set) var productsLoaded = false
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
    private let sync: EntitlementSync?

    init(enforced: Bool, defaults: UserDefaults = .standard, sync: EntitlementSync? = nil) {
        isEnforced = enforced
        self.defaults = defaults
        serverAccessUntil = defaults.object(forKey: Self.serverAccessKey) as? Date
        self.sync = sync
        updates = Task { [weak self] in
            // Droits déjà acquis chargés dès le lancement (`Transaction.updates` ne les rejoue pas).
            await self?.refresh()
            for await update in Transaction.updates {
                if case let .verified(transaction) = update { await transaction.finish() }
                await self?.refresh()
            }
        }
    }

    /// Génération autorisée : abonné (essai compris), accès du serveur (spec 031) ou paiement non exigé.
    var hasAccess: Bool { !isEnforced || isSubscribed || hasServerAccess }

    static let serverAccessKey = "serverAccessUntil"
    /// Fin de l'accès accordé par le serveur (code d'invitation ou abonnement vu par le serveur) ; `nil` sans accès.
    private(set) var serverAccessUntil: Date?

    var hasServerAccess: Bool { serverAccessUntil.map { $0 > .now } ?? false }

    func setServerAccess(until: Date?) {
        serverAccessUntil = until
        defaults.set(until, forKey: Self.serverAccessKey)
    }

    /// Identifiant pseudonyme de l'installation joint aux achats (`appAccountToken`) : relie la transaction à
    /// l'installation dans le back-office. Créé une fois, gardé sur l'appareil.
    var accountToken: UUID {
        if let raw = defaults.string(forKey: Self.accountTokenKey), let token = UUID(uuidString: raw) { return token }
        let token = UUID()
        defaults.set(token.uuidString, forKey: Self.accountTokenKey)
        return token
    }

    func load() async {
        if products.isEmpty {
            products = ((try? await Product.products(for: Self.productIDs)) ?? [])
                .sorted { Self.productIDs.firstIndex(of: $0.id) ?? 0 < Self.productIDs.firstIndex(of: $1.id) ?? 0 }
        }
        productsLoaded = true
        if let subscription = products.first?.subscription {
            isEligibleForTrial = await subscription.isEligibleForIntroOffer
        }
        await refresh()
    }

    /// Abonnement en cours vérifié par Apple, avec sa preuve signée.
    private func currentEntitlement() async -> (Transaction?, String?) {
        var current: Transaction?
        var proof: String?
        for await entitlement in Transaction.currentEntitlements {
            if case let .verified(transaction) = entitlement, transaction.revocationDate == nil,
               Self.productIDs.contains(transaction.productID) {
                current = transaction
                proof = entitlement.jwsRepresentation
            }
        }
        return (current, proof)
    }

    /// Serveur sans trace de l'abonnement (nouvel iPhone, achat à l'instant, base restaurée) alors qu'Apple le confirme :
    /// preuve renvoyée. Vrai si le serveur l'a acceptée, l'action refusée peut alors repartir.
    func resendProof() async -> Bool {
        guard let sync else { return false }
        let (current, proof) = await currentEntitlement()
        guard let current, let proof else { return false }
        return await sync.send(jws: proof, transactionID: current.id, force: true)
    }

    func refresh() async {
        let (current, proof) = await currentEntitlement()
        isSubscribed = current != nil
        if isSubscribed { isPurchasePending = false }
        guard let current else {
            active = nil
            return
        }
        if let sync, let proof {
            let id = current.id
            Task.detached { await sync.send(jws: proof, transactionID: id) }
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

    /// Réduction de l'annuel face à douze mois du mensuel, en pourcentage entier ; `nil` si non significative ou si
    /// un prix est douteux (`hasReliablePrice`).
    var yearlySavingsPercent: Int? {
        guard let yearly = products.first(where: { $0.subscription?.subscriptionPeriod.unit == .year }),
              let monthly = products.first(where: { $0.subscription?.subscriptionPeriod.unit == .month }),
              Self.hasReliablePrice(yearly), Self.hasReliablePrice(monthly) else {
            return nil
        }
        return Self.savingsPercent(yearly: yearly.price, monthly: monthly.price)
    }

    /// Calcul en `Decimal` (aucun arrondi binaire), arrondi vers le bas : la réduction annoncée n'est jamais plus forte
    /// que la réelle (49,99 € contre 12 × 7,99 € = 95,88 € : 47,86 % → « −47 % »).
    nonisolated static func savingsPercent(yearly: Decimal, monthly: Decimal) -> Int? {
        let fullYear = monthly * 12
        guard fullYear > 0, yearly > 0 else { return nil }
        var exact = (1 - yearly / fullYear) * 100
        var floored = Decimal()
        NSDecimalRound(&floored, &exact, 0, .down)
        let percent = NSDecimalNumber(decimal: floored).intValue
        return percent >= 5 ? percent : nil
    }

    /// Prix numérique cohérent avec le prix affiché : les mentions qui en sont calculées (réduction, équivalent
    /// mensuel) ne contredisent jamais le prix facturé. Le fichier .storekit lu en région française tronque « 49.99 »
    /// en 49 (QA 2026-12 : « 4,08 € par mois, −41 % » pour 49,99 € et 7,99 €) ; l'App Store, lui, donne le bon prix.
    nonisolated static func hasReliablePrice(_ product: Product) -> Bool {
        priceMatches(product.price, displayPrice: product.displayPrice, format: product.priceFormatStyle)
    }

    /// Mêmes chiffres une fois formaté (symbole, espaces et séparateurs ignorés).
    nonisolated static func priceMatches(
        _ price: Decimal, displayPrice: String, format: Decimal.FormatStyle.Currency
    ) -> Bool {
        let digits = { (text: String) in text.filter(\.isNumber) }
        return !digits(displayPrice).isEmpty && digits(price.formatted(format)) == digits(displayPrice)
    }

    /// Achat soumis à l'accord d'un parent (« Demander l'autorisation d'acheter ») ou à une vérification de la banque.
    private(set) var isPurchasePending = false

    func purchase(_ product: Product) async {
        purchaseError = nil
        isPurchasePending = false
        do {
            switch try await product.purchase(options: [.appAccountToken(accountToken)]) {
            case let .success(.verified(transaction)):
                await transaction.finish()
                await refresh()
            case .success(.unverified):
                purchaseError = String(localized: "Achat non vérifié par Apple.")
            case .pending:
                isPurchasePending = true
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            purchaseError = String(localized: "Achat impossible : réessaie plus tard.")
        }
    }

    /// Message à afficher si rien n'est retrouvé ; `nil` : abonnement retrouvé, ou demande annulée par l'utilisateur.
    func restore() async -> String? {
        var failure: String?
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            await refresh()
            return nil
        } catch {
            failure = String(localized: "Restauration impossible : vérifie ta connexion et réessaie.")
        }
        await refresh()
        return isSubscribed ? nil : failure ?? String(localized: "Aucun abonnement à restaurer.")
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
