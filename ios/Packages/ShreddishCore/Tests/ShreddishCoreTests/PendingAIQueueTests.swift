import Foundation
import Testing
@testable import ShreddishCore

/// File des actions IA hors ligne (spec 017, FR-1702).
struct PendingAIQueueTests {
    let queue: PendingAIQueue
    let suite = "pending-tests-\(UUID().uuidString)"

    init() { queue = PendingAIQueue(suite: suite) }

    @Test func keepsSeveralRequestsInOrderAcrossInstances() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let plan = UUID()
        queue.enqueue(PendingAIRequest(action: .regenerateDay(planID: plan, dayKey: 20_261_130, pantry: []), message: "Jour", queuedAt: now))
        queue.enqueue(PendingAIRequest(
            action: .replaceMeal(planID: plan, dayKey: 20_261_201, order: 1, name: "Poulet riz"), message: "Repas", queuedAt: now
        ))
        // Relancement de l'app : nouvelle instance, même file.
        let reopened = PendingAIQueue(suite: suite)
        #expect(reopened.requests.map(\.message) == ["Jour", "Repas"])
        #expect(reopened.drain(now: now).count == 2)
        #expect(reopened.isEmpty)
    }

    /// Envies d'un remplacement gardées hors ligne ; une demande enregistrée avant les envies se relit sans (FR-1411).
    @Test func replaceMealCravingsSurviveAndOldRequestsDecode() throws {
        let plan = UUID()
        let action = PendingAIAction.replaceMeal(planID: plan, dayKey: 1, order: 2, name: "Riz", cravings: [.spicy, .asian])
        let decoded = try JSONDecoder().decode(PendingAIAction.self, from: JSONEncoder().encode(action))
        #expect(decoded == action)
        let old = #"{"replaceMeal":{"planID":"\#(plan.uuidString)","dayKey":1,"order":2,"name":"Riz"}}"#
        let legacy = try JSONDecoder().decode(PendingAIAction.self, from: Data(old.utf8))
        #expect(legacy == .replaceMeal(planID: plan, dayKey: 1, order: 2, name: "Riz", cravings: nil))
    }

    @Test func sameTargetKeepsTheLatestRequest() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let plan = UUID()
        queue.enqueue(PendingAIRequest(action: .regenerateDay(planID: plan, dayKey: 1, pantry: []), message: "A", queuedAt: now))
        queue.enqueue(PendingAIRequest(
            action: .regenerateDay(planID: plan, dayKey: 1, pantry: [ingredient("Riz", 100)]), message: "B", queuedAt: now
        ))
        #expect(queue.requests.map(\.message) == ["B"])
    }

    @Test func staleRequestsAreDropped() {
        let then = Date(timeIntervalSince1970: 1_800_000_000)
        queue.enqueue(PendingAIRequest(action: .reduceCost(planID: UUID()), message: "Vieux", queuedAt: then))
        #expect(queue.drain(now: then.addingTimeInterval(4 * 24 * 3600)).isEmpty)
        #expect(queue.isEmpty)
    }

    @Test func requestStaysUntilRemovedAfterExecution() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let request = PendingAIRequest(action: .reduceCost(planID: UUID()), message: "Courses", queuedAt: now)
        queue.enqueue(request)
        #expect(queue.pruned(now: now) == [request])
        #expect(queue.requests == [request]) // toujours là tant que l'action n'a pas tourné
        queue.remove(request)
        #expect(queue.isEmpty)
    }
}
