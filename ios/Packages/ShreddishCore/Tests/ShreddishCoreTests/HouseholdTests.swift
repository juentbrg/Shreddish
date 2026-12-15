import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

/// Foyer (spec 017, FR-1704).
@MainActor
struct HouseholdTests {
    struct FixedClock: AppClock {
        var now = Date(timeIntervalSince1970: 1_795_000_000)
        var calendar = Calendar(identifier: .gregorian)
    }

    @Test func portionsAddUp() {
        let members = [HouseholdMember(name: "Léa", portion: 0.75), HouseholdMember(name: "Tom", portion: 0.5)]
        #expect(Household.portions(members) == 2.25)
        #expect(Household.portions([]) == 1)
    }

    @Test func portionIsClamped() {
        #expect(HouseholdMember(name: "A", portion: 5).portion == HouseholdMember.portionRange.upperBound)
    }

    @Test func profilePortionFollowsKcal() throws {
        let member = HouseholdMember(name: "Léa")
        member.sexRaw = Sex.female.rawValue
        member.birthDate = Calendar(identifier: .gregorian).date(byAdding: .year, value: -30, to: FixedClock().now)
        member.heightCm = 165
        member.weightKg = 60
        member.activityRaw = ActivityLevel.moderate.rawValue
        member.goalRaw = Goal.recomp.rawValue
        let kcal = try #require(member.targets(clock: FixedClock())?.targetKcal)
        member.refreshPortion(mainKcal: kcal * 2, clock: FixedClock())
        #expect(abs(member.portion - 0.5) < 0.01)
    }

    @Test func scaledIngredientsMultiplyQuantityAndCost() {
        let scaled = Household.scaled([ingredient("Riz", 80, cost: 0.2)], portions: 2.5)
        #expect(scaled.first?.quantity == 200)
        #expect(scaled.first?.costEur == 0.5)
    }

    @Test func shoppingListCoversTheHousehold() throws {
        let container = try ShreddishStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let targets = try NutritionCalculator.targets(for: NutritionCalculatorTests.man)
        let riz = ingredient("Riz basmati cru", 100, cost: 0.3)
        let plan = try PlanStore.saveWeek(
            WeekPlanDTO(prepSessions: [], days: [DayPlanDTO(dayOffset: 0, meals: [meal(ingredients: [riz])])]),
            startDay: LocalDay(year: 2026, month: 11, day: 20), targets: targets, createdAt: .now, in: context
        )
        let alone = try #require(plan.shoppingItems.first).totalQuantity
        context.insert(HouseholdMember(name: "Léa", portion: 1))
        PlanStore.rebuildActiveShoppingLists(in: context)
        let item = try #require(plan.shoppingItems.first)
        #expect(abs(item.totalQuantity - alone * 2) < 0.01)
        // Ligne cochée (achat réel, FR-2727) gardée telle quelle ; le complément pour un troisième convive
        // n'est ajouté que si les paquets achetés ne suffisent pas.
        item.isChecked = true
        let bought = item.packing.bought
        context.insert(HouseholdMember(name: "Tom", portion: 1))
        PlanStore.rebuildActiveShoppingLists(in: context)
        let checked = plan.shoppingItems.filter(\.isChecked)
        #expect(checked.map(\.totalQuantity) == [alone * 2])
        let extra = plan.shoppingItems.filter { !$0.isChecked }.reduce(0) { $0 + $1.totalQuantity }
        #expect(abs(extra - max(0, alone * 3 - bought)) < 0.01)
    }
}

/// Activité d'un membre sur l'échelle de l'onboarding (QA 2026-12-14).
struct MemberActivityTests {
    @Test func rawRoundTripAndLegacy() {
        let value = MemberActivity(daily: .active, training: TrainingLoad(sessionsPerWeek: 5, minutesPerSession: 45, intensity: .light))
        #expect(MemberActivity(raw: value.raw) == value)
        #expect(MemberActivity(raw: "moderate") == nil)
        let member = HouseholdMember(name: "Léa")
        member.activityRaw = ActivityLevel.sedentary.rawValue
        #expect(member.activity == MemberActivity(legacy: .sedentary))
        member.activity = value
        #expect(member.activityRaw == value.raw)
    }

    /// Ancien membre ré-enregistré sans toucher à l'activité : valeur, kcal et portion inchangés.
    @Test func unchangedLegacyActivityIsKeptExactly() throws {
        let clock = HouseholdTests.FixedClock()
        for level in ActivityLevel.allCases {
            let member = HouseholdMember(name: "Léa")
            member.sexRaw = Sex.female.rawValue
            member.birthDate = Calendar(identifier: .gregorian).date(byAdding: .year, value: -30, to: clock.now)
            member.heightCm = 165
            member.weightKg = 60
            member.goalRaw = Goal.recomp.rawValue
            member.activityRaw = level.rawValue
            let before = try #require(member.targets(clock: clock))
            member.refreshPortion(mainKcal: 2400, clock: clock)
            let portion = member.portion
            // Formulaire : activité affichée puis réécrite telle quelle.
            let shown = try #require(member.activity)
            member.activity = shown
            #expect(member.activityRaw == level.rawValue)
            #expect(member.targets(clock: clock) == before)
            member.refreshPortion(mainKcal: 2400, clock: clock)
            #expect(member.portion == portion)
            // Activité modifiée : nouvelle valeur codée.
            var changed = shown
            changed.training.sessionsPerWeek = shown.training.sessionsPerWeek == 0 ? 1 : 0
            member.activity = changed
            #expect(member.activityRaw == changed.raw)
            #expect(MemberActivity.encode(changed, keeping: changed.raw) == changed.raw)
        }
    }

    @Test func detailedActivityFeedsTheCalculator() throws {
        let member = HouseholdMember(name: "Léa")
        member.sexRaw = Sex.female.rawValue
        member.birthDate = Calendar.current.date(byAdding: .year, value: -30, to: .now)
        member.heightCm = 165
        member.weightKg = 60
        member.goalRaw = Goal.recomp.rawValue
        member.activity = MemberActivity(daily: .light, training: TrainingLoad(sessionsPerWeek: 0, minutesPerSession: 60, intensity: .moderate))
        let calm = try #require(member.profileInput(on: .now, calendar: .current))
        #expect(calm.dailyActivity == .light)
        member.activity = MemberActivity(daily: .light, training: TrainingLoad(sessionsPerWeek: 6, minutesPerSession: 90, intensity: .intense))
        let active = try #require(member.profileInput(on: .now, calendar: .current))
        #expect(try NutritionCalculator.targets(for: active).targetKcal > NutritionCalculator.targets(for: calm).targetKcal)
    }
}
