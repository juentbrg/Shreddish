import Foundation
import ShreddishCore
import SwiftData
import Testing
@testable import Shreddish

/// Apple Watch (spec 017, FR-1711) : journée envoyée et actions de la montre appliquées.
@MainActor
struct WatchBridgeTests {
    let model = AppModel(clock: SystemClock(), keyStore: InMemoryKeyStore(key: nil), transport: UITestAITransport(), isUITest: true)
    let container: ModelContainer

    init() throws {
        container = try ShreddishStore.makeContainer(inMemory: true)
        model.watch.attach(model: model, container: container)
        let birth = Calendar.current.date(byAdding: .year, value: -30, to: .now)!
        let profile = Profile(sex: .male, birthDate: birth, heightCm: 180, weightKg: 80, activity: .moderate, goal: .cut)
        container.mainContext.insert(profile)
        let targets = try #require(profile.targets(clock: SystemClock()))
        let meal = MealDTO(
            type: .lunch, name: "Poulet riz", ingredients: [], steps: ["Cuire."], prepMinutes: 15, costEur: 2,
            kcal: 600, proteinG: 45, carbsG: 60, fatG: 15, prepSessionRef: nil, time: "12:30"
        )
        try PlanStore.saveWeek(
            WeekPlanDTO(prepSessions: [], days: [DayPlanDTO(dayOffset: 0, meals: [meal])]),
            startDay: model.clock.today, targets: targets, createdAt: .now, in: container.mainContext
        )
    }

    @Test func todayIsSentWithTargetsAndMeals() {
        let day = WatchBridge.days(in: container.mainContext, clock: model.clock)
        #expect(day.meals.map(\.name) == ["Poulet riz"])
        #expect(day.meals.first?.time == "12:30")
        #expect(day.targetKcal > 0)
        #expect(day.eatenKcal == 0)
        #expect(WatchDay.decode(day.encoded()) == day)
    }

    @Test func watchActionsAreApplied() throws {
        model.watch.apply(.mealStatus(dayKey: model.clock.today.key, order: 0, status: "eaten"))
        let meal = try #require(PlanStore.currentPlan(in: container.mainContext)?.days.first?.meals.first)
        #expect(meal.status == .eaten)
        model.watch.apply(.weight(kg: 79.4))
        let weights = try container.mainContext.fetch(FetchDescriptor<WeightEntry>())
        #expect(weights.first?.weightKg == 79.4)
        let day = WatchBridge.days(in: container.mainContext, clock: model.clock)
        #expect(day.eatenKcal == 600)
        #expect(day.weighedToday)
    }

    /// Pesée faite hors de portée du téléphone, livrée le lendemain : gardée au jour de la montre.
    @Test func lateWeighInsKeepTheirDay() throws {
        let yesterday = model.clock.today.adding(days: -1)
        model.watch.apply(.weight(kg: 79.4, dayKey: yesterday.key))
        model.watch.apply(.weight(kg: 79.1, dayKey: model.clock.today.adding(days: 3).key))
        let weights = try container.mainContext.fetch(FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.dayKey)]))
        #expect(weights.map(\.dayKey) == [yesterday.key, model.clock.today.key])
        let old = try JSONDecoder().decode(WatchAction.self, from: Data(#"{"weight":{"kg":80}}"#.utf8))
        #expect(old == .weight(kg: 80))
    }

    /// Sept jours d'avance (spec 036) : le jour d'après a ses repas, un jour sans planning est envoyé vide.
    @Test func nextDaysAreSentToo() throws {
        let day = WatchBridge.days(in: container.mainContext, clock: model.clock)
        let upcoming = try #require(day.upcoming)
        #expect(upcoming.map(\.dayKey) == (1...7).map { model.clock.today.adding(days: $0).key })
        #expect(upcoming.allSatisfy { $0.meals.isEmpty && $0.eatenKcal == 0 && $0.lastWeightKg == nil })
        #expect(upcoming.first?.targetKcal == day.targetKcal)
    }

    /// Copie lue par les widgets de l'iPhone : jamais de poids (FR-3610).
    @Test func widgetCopyHasNoWeight() {
        model.watch.apply(.weight(kg: 79.4))
        let day = WatchBridge.days(in: container.mainContext, clock: model.clock)
        #expect(day.lastWeightKg == 79.4)
        #expect(day.withoutBody.lastWeightKg == nil)
        #expect(!day.withoutBody.weighedToday)
        #expect(day.withoutBody.meals == day.meals)
    }
}
