import Foundation
import StoreKit
import StoreKitTest
import Testing
@testable import Shreddish

/// Abonnement (spec 017, FR-1715) : première semaine offerte, puis abonnement exigé en Release.
@MainActor
struct SubscriptionTests {
    let defaults = UserDefaults(suiteName: "subscription-tests-\(UUID().uuidString)")!

    @Test func firstWeekIsFreeThenPaywall() {
        let store = SubscriptionStore(enforced: true, defaults: defaults)
        #expect(store.hasAccess)
        store.freeWeekUsed = true
        #expect(!store.hasAccess)
    }

    @Test func notEnforcedKeepsAccess() {
        let store = SubscriptionStore(enforced: false, defaults: defaults)
        store.freeWeekUsed = true
        #expect(store.hasAccess)
    }
}

/// Essai et abonnement en cours, avec le StoreKit simulé du fichier `Shreddish.storekit`.
@MainActor
@Suite(.serialized)
struct StoreKitSubscriptionTests {
    let defaults = UserDefaults(suiteName: "storekit-tests-\(UUID().uuidString)")!

    private func session() throws -> SKTestSession {
        let url = try #require(Bundle.main.url(forResource: "Shreddish", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        return session
    }

    @Test func trialShownUntilUsedThenActiveSubscriptionIsReported() async throws {
        let session = try session()
        // Premier chargement après création de la session : parfois vide, d'où l'amorce.
        _ = try? await Product.products(for: SubscriptionStore.productIDs)
        let store = SubscriptionStore(enforced: true, defaults: defaults)
        await store.load()
        #expect(store.products.count == 2)
        #expect(store.isEligibleForTrial)
        #expect(store.active == nil)
        // Réduction calculée : prix du fichier .storekit mal lus en locale française (« 9.99 » → 9), voir
        // savingsIgnoresTinyDiscounts.
        #expect(store.yearlySavingsPercent != nil)

        try await session.buyProduct(identifier: "app.shreddish.yearly")
        await store.load()
        #expect(store.isSubscribed)
        #expect(store.active?.isYearly == true)
        #expect(store.active?.isTrial == true)
        #expect(store.active?.willRenew == true)
        // Éligibilité à l'essai non rafraîchie par la session de test dans le même processus : non vérifiée ici.
        session.clearTransactions()
    }

    @Test func savingsIgnoresTinyDiscounts() {
        #expect(SubscriptionStore.savingsPercent(yearly: 69.99, monthly: 9.99) == 41)
        #expect(SubscriptionStore.savingsPercent(yearly: 119, monthly: 9.99) == nil)
    }
}
