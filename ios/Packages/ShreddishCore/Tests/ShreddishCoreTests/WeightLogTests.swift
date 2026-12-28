import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

/// Pesée d'un jour passé (2026-12-23, FR-016b).
@MainActor
struct WeightLogTests {
    @Test func pastWeighInKeepsTodayAndReplacesItsOwnDay() throws {
        let container = try ShreddishStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let today = LocalDay(year: 2026, month: 12, day: 23)
        let monday = today.adding(days: -2)
        #expect(WeightEntry.log(80, on: today, at: .now, in: context))
        #expect(!WeightEntry.log(81, on: monday, at: .now, in: context))
        #expect(!WeightEntry.log(80.6, on: monday, at: .now, in: context))
        try context.save()
        let entries = try context.fetch(FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.dayKey)]))
        #expect(entries.map(\.day) == [monday, today])
        #expect(entries.map(\.weightKg) == [80.6, 80])
        // Remplacer la plus récente : toujours la plus récente.
        #expect(WeightEntry.log(79.8, on: today, at: .now, in: context))
    }
}
