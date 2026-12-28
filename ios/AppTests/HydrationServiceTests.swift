import Foundation
import ShreddishCore
import SwiftData
import Testing
@testable import Shreddish

/// Hydratation (spec 034) : saisies, actions des rappels pour boire, objectif.
@MainActor
struct HydrationServiceTests {
    let model = AppModel(clock: SystemClock(), keyStore: InMemoryKeyStore(key: nil), transport: UITestAITransport(), isUITest: true)
    let container: ModelContainer

    init() throws {
        container = try ShreddishStore.makeContainer(inMemory: true)
        model.notifications.attach(model: model, container: container)
        model.hydration.attach(model: model, container: container)
        let birth = Calendar.current.date(byAdding: .year, value: -30, to: .now)!
        let profile = Profile(sex: .male, birthDate: birth, heightCm: 180, weightKg: 80, activity: .moderate, goal: .cut)
        container.mainContext.insert(profile)
        try container.mainContext.save()
    }

    private var todayTotal: Int {
        model.hydration.drunk(from: model.clock.today, to: model.clock.today, in: container.mainContext)[model.clock.today] ?? 0
    }

    @Test func offByDefault() {
        #expect(model.hydration.settings.enabled == false)
        #expect(model.health.includesWater == false)
    }

    @Test func drankActionAddsAGlassAndUndoRemovesIt() async {
        model.hydration.settings.enabled = true
        model.hydration.settings.glassMl = 330
        await model.notifications.handle(action: NotificationService.drankAction, kind: "hydration", dayKey: nil, order: nil)
        await model.hydration.add(ml: 200, context: container.mainContext)
        #expect(todayTotal == 530)
        await model.hydration.undoLast(context: container.mainContext)
        #expect(todayTotal == 330)
        #expect(model.hydration.input(in: container.mainContext, clock: model.clock).drunkTodayMl == 330)
    }

    @Test func laterActionSnoozesThirtyMinutes() async throws {
        model.hydration.settings.enabled = true
        await model.notifications.handle(action: NotificationService.laterAction, kind: "hydration", dayKey: nil, order: nil)
        let until = try #require(model.hydration.input(in: container.mainContext, clock: model.clock).snoozedUntil)
        #expect(abs(until.timeIntervalSinceNow - 30 * 60) < 5)
        // Saisie : report levé, le plan reprend.
        await model.hydration.add(ml: 250, context: container.mainContext)
        #expect(model.hydration.input(in: container.mainContext, clock: model.clock).snoozedUntil == nil)
    }

    @Test func tappingAHydrationReminderOpensToday() async {
        model.selectedTab = .shopping
        await model.notifications.handle(
            action: "com.apple.UNNotificationDefaultActionIdentifier", kind: "hydration", dayKey: model.clock.today.key, order: nil
        )
        #expect(model.selectedTab == .meals)
        #expect(model.deepLink == .today)
    }

    @Test func goalFollowsLatestWeightAndManualOverride() throws {
        let context = container.mainContext
        // 80 kg, 3 séances de 60 min par défaut absentes du profil créé ici : 1 920 → 1 900 ml.
        #expect(model.hydration.goalMl(in: context) == 1900)
        context.insert(WeightEntry(day: model.clock.today, weightKg: 100, recordedAt: .now))
        try context.save()
        #expect(model.hydration.goalMl(in: context) == 2400)
        model.hydration.settings.manualGoalMl = 3000
        #expect(model.hydration.goalMl(in: context) == 3000)
        #expect(model.hydration.goalMl(in: context, manual: false) == 2400)
    }
}
