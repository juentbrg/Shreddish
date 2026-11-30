package app.shreddish.core

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/** File des actions IA hors ligne (spec 017, FR-1702), cas de `PendingAIQueueTests.swift`. */
class PendingAIQueueTest {
    private class Memory : PendingStorage {
        var value: String? = null
        override fun read() = value
        override fun write(value: String?) { this.value = value }
    }

    private val storage = Memory()
    private val queue = PendingAIQueue(storage)
    private val now = 1_800_000_000_000L

    @Test fun keepsSeveralRequestsInOrderAcrossInstances() {
        queue.enqueue(PendingAIRequest(PendingAIAction.RegenerateDay("p", 20_261_130, emptyList()), "Jour", now))
        queue.enqueue(PendingAIRequest(PendingAIAction.ReplaceMeal("p", 20_261_201, 1, "Poulet riz"), "Repas", now))
        val reopened = PendingAIQueue(storage)
        assertEquals(listOf("Jour", "Repas"), reopened.requests.map { it.message })
        assertEquals(PendingAIAction.ReplaceMeal("p", 20_261_201, 1, "Poulet riz"), reopened.requests[1].action)
    }

    @Test fun sameTargetKeepsTheLatestRequest() {
        queue.enqueue(PendingAIRequest(PendingAIAction.RegenerateDay("p", 1, emptyList()), "A", now))
        queue.enqueue(PendingAIRequest(PendingAIAction.RegenerateDay("p", 1, listOf(IngredientDTO("Riz", 100.0, "g", Aisle.entries.first()))), "B", now))
        assertEquals(listOf("B"), queue.requests.map { it.message })
    }

    @Test fun staleRequestsAreDropped() {
        queue.enqueue(PendingAIRequest(PendingAIAction.ReduceCost("p"), "Vieux", now))
        assertTrue(queue.pruned(now + 4L * 24 * 3600 * 1000).isEmpty())
        assertTrue(queue.isEmpty)
    }

    @Test fun requestStaysUntilRemovedAfterExecution() {
        val request = PendingAIRequest(PendingAIAction.GenerateWeek(20_261_130, 7, emptyList(), listOf("Chili")), "Semaine", now)
        queue.enqueue(request)
        assertEquals(listOf(request), queue.pruned(now))
        assertEquals(listOf(request), queue.requests)
        queue.remove(request)
        assertTrue(queue.isEmpty)
    }
}
