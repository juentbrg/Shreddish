import Foundation
import StoreKit
import StoreKitTest
import Testing
@testable import Shreddish

/// Abonnement (spec 017, FR-1715) : essai Apple seule période gratuite, abonnement exigé en Release.
@MainActor
struct SubscriptionTests {
    let defaults = UserDefaults(suiteName: "subscription-tests-\(UUID().uuidString)")!

    @Test func noFreePeriodWithoutTrialOrSubscription() {
        let store = SubscriptionStore(enforced: true, defaults: defaults)
        #expect(!store.hasAccess)
    }

    @Test func notEnforcedKeepsAccess() {
        #expect(SubscriptionStore(enforced: false, defaults: defaults).hasAccess)
    }

    @Test func accountTokenIsStable() {
        let store = SubscriptionStore(enforced: true, defaults: defaults)
        #expect(store.accountToken == store.accountToken)
        #expect(SubscriptionStore(enforced: true, defaults: defaults).accountToken == store.accountToken)
    }
}

/// « Noter Shreddish » (spec 017, FR-1719) : lien d'Apple, seulement pour une app venue de l'App Store.
struct StoreReviewTests {
    @Test func opensTheReviewPageOfThePublishedApp() {
        #expect(StoreReview.page(appID: 1_234_567_890, environment: .production)?.absoluteString
            == "https://apps.apple.com/app/id1234567890?action=write-review")
    }

    @Test func hiddenBeforeRelease() {
        for environment in [AppStore.Environment.sandbox, .xcode] {
            #expect(StoreReview.page(appID: 1_234_567_890, environment: environment) == nil)
        }
        #expect(StoreReview.page(appID: nil, environment: .production) == nil)
        #expect(StoreReview.page(appID: 0, environment: .production) == nil)
    }
}

/// Faux backend : réponses par chemin, requêtes gardées.
final class BackendStub: AITransport, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [String: [Int]]
    private(set) var requests: [URLRequest] = []

    init(_ responses: [String: [Int]]) { self.responses = responses }

    var paths: [String] { lock.withLock { requests.map { $0.url?.path ?? "" } } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let path = request.url?.path ?? ""
        let status: Int? = lock.withLock {
            requests.append(request)
            guard var queue = responses[path], !queue.isEmpty else { return nil }
            let status = queue.removeFirst()
            responses[path] = queue.isEmpty ? [status] : queue
            return status
        }
        guard let status else { throw URLError(.notConnectedToInternet) }
        let body = path == "/v1/installs" ? #"{"install_id":"x","token":"tok-\#(requests.count)"}"# : "{}"
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }
}

/// Preuves d'achat envoyées au backend (spec 028 FR-2802) : silencieuses, une fois par transaction.
struct EntitlementSyncTests {
    let defaults = "sync-tests-\(UUID().uuidString)"
    let url = URL(string: "https://api.example.test")!

    @Test func registersOnceThenSendsEachTransactionOnce() async {
        let backend = BackendStub(["/v1/installs": [201], "/v1/entitlements/verify": [200]])
        let tokens = InMemoryInstallTokenStore()
        let sync = EntitlementSync(baseURL: url, transport: backend, tokens: tokens, defaultsSuite: defaults)
        #expect(await sync.send(jws: "jws-1", transactionID: 1))
        #expect(await sync.send(jws: "jws-1", transactionID: 1))
        #expect(await sync.send(jws: "jws-2", transactionID: 2))
        #expect(backend.paths == ["/v1/installs", "/v1/entitlements/verify", "/v1/entitlements/verify"])
        let auth = backend.requests.last?.value(forHTTPHeaderField: "Authorization")
        #expect(auth == "Bearer \(tokens.read() ?? "")")
        let body = backend.requests.last?.httpBody.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) }
        #expect(body == ["proof": "jws-2"])
    }

    @Test func revokedTokenRegistersAgain() async {
        let backend = BackendStub(["/v1/installs": [201], "/v1/entitlements/verify": [401, 200]])
        let sync = EntitlementSync(
            baseURL: url, transport: backend, tokens: InMemoryInstallTokenStore(token: "old"), defaultsSuite: defaults
        )
        #expect(await sync.send(jws: "jws", transactionID: 7))
        #expect(backend.paths == ["/v1/entitlements/verify", "/v1/installs", "/v1/entitlements/verify"])
    }

    /// Nouvel iPhone restauré : préférences revenues sans le jeton (trousseau de l'appareil) ; la preuve repart.
    @Test func restoredPhoneSendsTheProofAgain() async {
        let old = BackendStub(["/v1/entitlements/verify": [200]])
        await EntitlementSync(baseURL: url, transport: old, tokens: InMemoryInstallTokenStore(token: "old"), defaultsSuite: defaults)
            .send(jws: "jws", transactionID: 5)
        let new = BackendStub(["/v1/installs": [201], "/v1/entitlements/verify": [200]])
        let sync = EntitlementSync(baseURL: url, transport: new, tokens: InMemoryInstallTokenStore(), defaultsSuite: defaults)
        #expect(await sync.send(jws: "jws", transactionID: 5))
        #expect(await sync.send(jws: "jws", transactionID: 5))
        #expect(new.paths == ["/v1/installs", "/v1/entitlements/verify"])
        #expect(await sync.send(jws: "jws", transactionID: 5, force: true))
        #expect(new.paths.count == 3)
    }

    @Test func failureIsRetriedLater() async {
        let offline = BackendStub([:])
        let tokens = InMemoryInstallTokenStore(token: "tok")
        #expect(await !EntitlementSync(baseURL: url, transport: offline, tokens: tokens, defaultsSuite: defaults)
            .send(jws: "jws", transactionID: 9))
        let limited = BackendStub(["/v1/entitlements/verify": [429]])
        #expect(await !EntitlementSync(baseURL: url, transport: limited, tokens: tokens, defaultsSuite: defaults)
            .send(jws: "jws", transactionID: 9))
        let back = BackendStub(["/v1/entitlements/verify": [200]])
        #expect(await EntitlementSync(baseURL: url, transport: back, tokens: tokens, defaultsSuite: defaults)
            .send(jws: "jws", transactionID: 9))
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
        for _ in 0..<20 where ((try? await Product.products(for: SubscriptionStore.productIDs)) ?? []).count < 2 {
            try await Task.sleep(for: .milliseconds(250))
        }
        let store = SubscriptionStore(enforced: true, defaults: defaults)
        await store.load()
        #expect(store.products.count == 2)
        #expect(store.isEligibleForTrial)
        #expect(store.active == nil)
        // Réduction calculée seulement sur des prix fiables : ceux du fichier .storekit sont mal lus en région
        // française (« 7.99 » → 7), mentions alors masquées (truncatedPriceIsNotUsedForDerivedMentions).
        let reliable = store.products.allSatisfy(SubscriptionStore.hasReliablePrice)
        #expect((store.yearlySavingsPercent != nil) == reliable)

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
        #expect(SubscriptionStore.savingsPercent(yearly: 49.99, monthly: 7.99) == 47)
        #expect(SubscriptionStore.savingsPercent(yearly: 93, monthly: 7.99) == nil)
    }

    /// QA 2026-12 : prix tronqué (49 pour « 49,99 € ») écarté, jamais « 4,08 € par mois, −41 % ».
    @Test func truncatedPriceIsNotUsedForDerivedMentions() {
        let format = Decimal.FormatStyle.Currency(code: "EUR").locale(Locale(identifier: "fr_FR"))
        #expect(SubscriptionStore.priceMatches(Decimal(string: "49.99")!, displayPrice: "49,99 €", format: format))
        #expect(!SubscriptionStore.priceMatches(49, displayPrice: "49,99 €", format: format))
        #expect(SubscriptionStore.priceMatches(Decimal(string: "7.99")!, displayPrice: "€7.99", format: format))
    }
}
