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
        basis: BudgetBasis = .stored(), accepting extra: Set<String> = [], withCuts: Bool = true
    ) -> Double? {
        guard let profile, let targets = profile.targets(clock: clock) else { return nil }
        var prompt = preferences.promptPreferences
        prompt.variety = profile.variety(clock: clock)
        // Sans achats malins (FR-2718) : seuil sous lequel un « oui » déjà donné s'applique d'office.
        let accepted = Set(prompt.acceptedSmartBuys).union(extra).filter { withCuts || PriceCatalog.shared.smartBuy(productId: $0) == nil }
        let key = "\(targets.macros)|\(prompt.dislikedFoods)|\(prompt.allergies)|\(prompt.diets ?? [])|"
            + "\(accepted.sorted())|\(prompt.variety)"
        let guide = cache[key] ?? BudgetGuide.make(
            targets: targets.macros, excluded: prompt.dislikedFoods, allergies: prompt.allergies, diets: prompt.diets ?? [],
            accepted: accepted, variety: prompt.variety
        )
        cache = [key: guide]
        guard guide.floorPerDayEur > 0 else { return nil }
        let portions = Household.portions(in: context) * Prices.shared.level.factor
        return guide.minimumEur(days: days, portions: portions, basis: basis)
    }

    /// Minimum si le budget est serré (plafond de la période sous 1,15 × le minimum, FR-2718), sinon `nil`.
    @MainActor
    static func tight(
        days: Int, profile: Profile?, preferences: Preferences, clock: any AppClock, in context: ModelContext,
        withCuts: Bool = true
    ) -> Double? {
        guard let minimum = minimum(
            days: days, profile: profile, preferences: preferences, clock: clock, in: context, withCuts: withCuts
        ) else { return nil }
        return PlanHacks.isTight(ceilingEur: preferences.budgetCeiling * Double(days) / 7, minimumEur: minimum) ? minimum : nil
    }

    /// Minimum si le plafond de la période est en dessous, sinon `nil`.
    @MainActor
    static func shortfall(
        days: Int, profile: Profile?, preferences: Preferences, clock: any AppClock, in context: ModelContext,
        withCuts: Bool = true
    ) -> Double? {
        guard let minimum = minimum(
            days: days, profile: profile, preferences: preferences, clock: clock, in: context, withCuts: withCuts
        ) else { return nil }
        return preferences.budgetCeiling * Double(days) / 7 < minimum ? minimum : nil
    }
}
