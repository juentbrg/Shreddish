import Foundation
import ShreddishCore
import SwiftData

/// Coût minimum estimé d'une période pour le profil (spec 027, FR-2709), dans la devise et pour le foyer :
/// montré avant de générer quand le plafond est en dessous.
enum BudgetFloor {
    /// Dernier guide calculé (le corps des vues est recalculé à chaque glissement du curseur).
    @MainActor private static var cache: [String: BudgetGuide] = [:]

    /// Minimum de `days` jours, `nil` sans profil valide ou sans repères de prix.
    @MainActor
    static func minimum(
        days: Int, profile: Profile?, preferences: Preferences, clock: any AppClock, in context: ModelContext,
        basis: BudgetBasis = .stored(), accepting extra: Set<String> = []
    ) -> Double? {
        guard let profile, let targets = profile.targets(clock: clock) else { return nil }
        let prompt = preferences.promptPreferences
        let key = "\(targets.macros)|\(prompt.dislikedFoods)|\(prompt.allergies)|\(prompt.diets ?? [])|"
            + "\(prompt.acceptedSmartBuys)|\(extra.sorted())"
        let guide = cache[key] ?? BudgetGuide.make(
            targets: targets.macros, excluded: prompt.dislikedFoods, allergies: prompt.allergies, diets: prompt.diets ?? [],
            accepted: Set(prompt.acceptedSmartBuys).union(extra)
        )
        cache = [key: guide]
        guard guide.floorPerDayEur > 0 else { return nil }
        let portions = Household.portions(in: context) * Prices.shared.level.factor
        return guide.minimumEur(days: days, portions: portions, basis: basis)
    }

    /// Minimum si le plafond de la période est en dessous, sinon `nil`.
    @MainActor
    static func shortfall(days: Int, profile: Profile?, preferences: Preferences, clock: any AppClock, in context: ModelContext) -> Double? {
        guard let minimum = minimum(days: days, profile: profile, preferences: preferences, clock: clock, in: context) else { return nil }
        return preferences.budgetCeiling * Double(days) / 7 < minimum ? minimum : nil
    }
}
