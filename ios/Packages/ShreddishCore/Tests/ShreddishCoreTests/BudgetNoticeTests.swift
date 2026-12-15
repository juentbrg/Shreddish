import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

/// Budget saisi par portion, budget et plafond du foyer, bandeau du budget effaçable (2026-12-15).
@MainActor
struct BudgetNoticeTests {
    /// Seul : le budget saisi ; foyer de 2 portions : le double, au prorata des jours.
    @Test func householdBudgetFollowsPortions() {
        let preferences = Preferences()
        preferences.weeklyBudget = 60
        preferences.tolerance = 0.10
        #expect(preferences.budget(days: 7, portions: 1) == 60)
        #expect(abs(preferences.budgetCeiling(days: 7, portions: 1) - 66) < 1e-9)
        #expect(preferences.budget(days: 7, portions: 2) == 120)
        #expect(abs(preferences.budgetCeiling(days: 7, portions: 2) - 132) < 1e-9)
        #expect(abs(preferences.budgetCeiling(days: 3, portions: 2) - 132.0 * 3 / 7) < 1e-9)
        #expect(abs(preferences.budget(days: 7, portions: 2.75) - 165) < 1e-9)
        // Jamais moins d'une portion ; le réglage reste celui d'une portion.
        #expect(preferences.budget(days: 7, portions: 0) == 60)
        #expect(abs(preferences.budgetCeilingPerPortion - 66) < 1e-9)
    }

    /// Valeur des anciennes versions gardée et lue par portion ; portions du foyer depuis les membres.
    @Test func storedBudgetIsReadPerPortion() throws {
        let container = try ShreddishStore.makeContainer(inMemory: true)
        let context = container.mainContext
        let preferences = Preferences()
        preferences.weeklyBudgetEUR = 60
        context.insert(preferences)
        context.insert(HouseholdMember(name: "Léa", portion: 1))
        try context.save()
        let portions = Household.portions(in: context)
        #expect(portions == 2)
        #expect(preferences.weeklyBudget == 60)
        #expect(abs(preferences.budgetCeiling(days: 7, portions: portions) - 66 * 2) < 1e-9)
    }

    /// Constat QA : foyer de 2, 130,21 € de courses pour 60 € par portion : sous le plafond (132 €), information.
    @Test func standingOfTheQAWeek() {
        let preferences = Preferences()
        preferences.weeklyBudget = 60
        let budget = preferences.budget(days: 7, portions: 2), ceiling = preferences.budgetCeiling(days: 7, portions: 2)
        #expect(BudgetStanding.of(checkout: 130.21, eaten: 130.21, budget: budget, ceiling: ceiling) == .overBudget)
        // Seul, le même ticket dépasse le plafond (66 €) : alerte.
        let single = BudgetStanding.of(
            checkout: 130.21, eaten: 130.21, budget: preferences.budget(days: 7, portions: 1),
            ceiling: preferences.budgetCeiling(days: 7, portions: 1)
        )
        #expect(single == .overCeiling && single.isAlert)
        #expect(BudgetStanding.of(checkout: 119, eaten: 119, budget: budget, ceiling: ceiling) == .inBudget)
        #expect(BudgetStanding.of(checkout: 140, eaten: 125, budget: budget, ceiling: ceiling) == .stockOverCeiling)
        #expect(!BudgetStanding.overBudget.isAlert && !BudgetStanding.stockOverCeiling.isAlert)
    }

    /// Effacé : caché pour ce planning tant que la position ne change pas, montré de nouveau au-dessus du plafond,
    /// gardé dans les réglages (redémarrage), propre à chaque planning.
    @Test func dismissalLastsUntilTheStandingChanges() throws {
        let defaults = try #require(UserDefaults(suiteName: "budget-notice-\(UUID().uuidString)"))
        let plan = UUID(), other = UUID()
        #expect(!BudgetNotice.isShown(.inBudget, planId: plan, in: defaults))
        #expect(BudgetNotice.isShown(.overBudget, planId: plan, in: defaults))
        BudgetNotice.dismiss(.overBudget, planId: plan, in: defaults)
        #expect(!BudgetNotice.isShown(.overBudget, planId: plan, in: defaults))
        #expect(BudgetNotice.isShown(.overCeiling, planId: plan, in: defaults))
        #expect(BudgetNotice.isShown(.overBudget, planId: other, in: defaults))
        BudgetNotice.dismiss(.overCeiling, planId: plan, in: defaults)
        #expect(!BudgetNotice.isShown(.overCeiling, planId: plan, in: defaults))
        // Retour sous le plafond après l'alerte effacée : nouvelle position, de nouveau montré.
        #expect(BudgetNotice.isShown(.overBudget, planId: plan, in: defaults))
        #expect(BudgetNotice.dismissed(planId: plan, in: defaults) == .overCeiling)
    }
}
