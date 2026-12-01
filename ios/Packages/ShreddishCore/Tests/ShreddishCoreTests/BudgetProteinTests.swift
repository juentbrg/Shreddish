import Foundation
import Testing
@testable import ShreddishCore

/// Spec 027, FR-2717 : protéines adaptées au budget, jamais sous 1,6 g/kg, réglage manuel jamais ajusté.
struct BudgetProteinTests {
    static let man = ProfileInput(sex: .male, age: 30, heightCm: 188, weightKg: 86.8, activity: .moderate, goal: .cut)

    @Test func comfortableBudgetKeepsTheGoalValue() {
        #expect(BudgetProtein.perKg(for: Self.man, budget: .init(weeklyCeilingEur: 200)) == nil)
    }

    @Test func tightBudgetLowersProteinButNeverBelowTheFloor() throws {
        let lowered = try #require(BudgetProtein.perKg(for: Self.man, budget: .init(weeklyCeilingEur: 62)))
        #expect(lowered < Self.man.goal.defaultProteinPerKg)
        #expect(lowered >= BudgetProtein.floorPerKg)
        #expect(BudgetProtein.perKg(for: Self.man, budget: .init(weeklyCeilingEur: 20)) == BudgetProtein.floorPerKg)
    }

    @Test func chosenValueFitsTheBudgetAndTheNextStepDoesNot() throws {
        let budget = BudgetProtein.Budget(weeklyCeilingEur: 62)
        let lowered = try #require(BudgetProtein.perKg(for: Self.man, budget: budget))
        #expect(BudgetProtein.fits(Self.man, perKg: lowered, budget: budget) == true)
        #expect(BudgetProtein.fits(Self.man, perKg: lowered + 0.1, budget: budget) == false)
    }

    @Test func manualSettingIsNeverAdjusted() {
        var input = Self.man
        input.proteinPerKg = 2.2
        #expect(BudgetProtein.perKg(for: input, budget: .init(weeklyCeilingEur: 30)) == nil)
    }

    @Test func acceptedHackLetsMoreProteinFit() throws {
        let plain = try #require(BudgetProtein.perKg(for: Self.man, budget: .init(weeklyCeilingEur: 60)))
        let hacked = BudgetProtein.perKg(for: Self.man, budget: .init(weeklyCeilingEur: 60, accepted: ["poulet filet"]))
        #expect((hacked ?? Self.man.goal.defaultProteinPerKg) > plain)
    }

    @Test func manualSettingBelowTheFloorWarnsOnlyWhenCutting() {
        #expect(BudgetProtein.risksMuscleLoss(goal: .cut, manualPerKg: 1.2))
        #expect(!BudgetProtein.risksMuscleLoss(goal: .cut, manualPerKg: 1.6))
        #expect(!BudgetProtein.risksMuscleLoss(goal: .cut, manualPerKg: nil))
        #expect(!BudgetProtein.risksMuscleLoss(goal: .bulk, manualPerKg: 1.2))
    }
}
