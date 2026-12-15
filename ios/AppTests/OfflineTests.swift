import Foundation
import ShreddishCore
import Testing
@testable import Shreddish

/// Hors ligne (spec 017, FR-1702) : action IA mise en attente puis relancée.
@MainActor
struct OfflineTests {
    @Test func offlineActionIsKeptAndResumed() async throws {
        AIConsent.grant()
        let model = AppModel(clock: SystemClock(), keyStore: InMemoryKeyStore(key: "sk"), transport: UITestAITransport(), isUITest: true)
        var calls = 0
        let action: () async throws(AIError) -> [ValidationIssue] = {
            calls += 1
            if calls == 1 { throw AIError.offline }
            return []
        }
        model.network.isOnline = false
        await model.run("Préparation de ta semaine…", action)
        #expect(model.errorMessage == nil)
        #expect(model.pending != nil)
        #expect(model.warningMessage?.contains("Hors ligne") == true)
        model.network.isOnline = true
        let container = try ModelContainerFactory.make(inMemory: true)
        await model.resumePending(in: container.mainContext)
        #expect(calls == 2)
        #expect(model.pending == nil)
    }

    /// Action décrite : gardée dans la file persistante, rejouée au retour, abandonnée si sa cible a disparu.
    @Test func describedOfflineActionSurvivesAndIsDroppedWhenItsTargetIsGone() async throws {
        AIConsent.grant()
        let model = AppModel(clock: SystemClock(), keyStore: InMemoryKeyStore(key: "sk"), transport: UITestAITransport(), isUITest: true)
        model.pendingQueue.removeAll()
        let queued = PendingAIAction.regenerateDay(planID: UUID(), dayKey: model.today.key, pantry: [])
        model.network.isOnline = false
        await model.run("Nouvelle journée en préparation…", queued: queued) { () async throws(AIError) -> [ValidationIssue] in
            throw AIError.offline
        }
        #expect(model.pending == nil)
        #expect(PendingAIQueue(suite: "uitest-pending").requests.map(\.action) == [queued])
        model.network.isOnline = true
        let container = try ModelContainerFactory.make(inMemory: true)
        await model.resumePending(in: container.mainContext)
        #expect(model.pendingQueue.isEmpty)
        #expect(model.errorMessage == nil)
    }

    @Test func otherErrorsAreShown() async {
        AIConsent.grant()
        let model = AppModel(clock: SystemClock(), keyStore: InMemoryKeyStore(key: "sk"), transport: UITestAITransport(), isUITest: true)
        await model.run("Test") { () async throws(AIError) -> [ValidationIssue] in throw AIError.rateLimited }
        #expect(model.errorMessage != nil)
        #expect(model.pending == nil)
    }

    /// Serveur injoignable avec le réseau en ligne : panne du service, message affiché, rien en file.
    @Test func unreachableServerWhileOnlineIsNotQueued() async {
        AIConsent.grant()
        let model = AppModel(clock: SystemClock(), keyStore: InMemoryKeyStore(key: "sk"), transport: UITestAITransport(), isUITest: true)
        model.pendingQueue.removeAll()
        let queued = PendingAIAction.reduceCost(planID: UUID())
        await model.run("Courses allégées en préparation…", queued: queued) { () async throws(AIError) -> [ValidationIssue] in
            throw AIError.offline
        }
        #expect(model.pendingQueue.isEmpty)
        #expect(model.pending == nil)
        #expect(model.errorMessage == AIError.serviceUnavailable.userMessage)
        #expect(model.warningMessage == nil)
    }

    /// Deux actions lancées coup sur coup (attente des droits entre les deux) : une seule part.
    @Test func secondActionWaitsForTheFirst() async {
        AIConsent.grant()
        let model = AppModel(clock: SystemClock(), keyStore: InMemoryKeyStore(key: "sk"), transport: UITestAITransport(), isUITest: true)
        let counter = CallCounter()
        let first = Task { await model.run("A") { () async throws(AIError) -> [ValidationIssue] in await counter.call() } }
        let second = Task { await model.run("B") { () async throws(AIError) -> [ValidationIssue] in await counter.call() } }
        let outcomes = [await first.value, await second.value]
        #expect(counter.calls == 1)
        #expect(outcomes.filter { $0 == .deferred }.count == 1)
    }

    /// Avertissement rattaché au planning visé par l'action.
    @Test func warningBelongsToTheActionPlan() async {
        AIConsent.grant()
        let model = AppModel(clock: SystemClock(), keyStore: InMemoryKeyStore(key: "sk"), transport: UITestAITransport(), isUITest: true)
        let plan = UUID()
        await model.run("Courses allégées en préparation…", queued: .reduceCost(planID: plan)) { () async throws(AIError) -> [ValidationIssue] in
            [.weekOverBudget(costEur: 90, ceilingEur: 60)]
        }
        #expect(model.warningPlanID == plan)
        // Au-dessus du plafond : planning montré ; « Réduire le coût » dans le bandeau du budget (2026-12-15).
        #expect(model.alertPlanID == plan)
    }
}

/// Appels d'une action simulée qui dure un peu.
@MainActor
final class CallCounter {
    var calls = 0

    func call() async -> [ValidationIssue] {
        calls += 1
        try? await Task.sleep(for: .milliseconds(200))
        return []
    }
}
