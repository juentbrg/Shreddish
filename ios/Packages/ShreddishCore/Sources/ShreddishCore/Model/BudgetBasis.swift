import Foundation

/// Ce que couvre le budget (spec 027) : le ticket de caisse, ou ce que l'on mange dans la semaine (ticket moins
/// le stock qui se garde pour la suite). Réglage de l'appareil (UserDefaults) : pas de champ de schéma.
public enum BudgetBasis: String, Codable, Sendable, CaseIterable {
    case checkout
    case eaten

    public static let storageKey = "budgetBasis"

    /// Ticket par défaut : ce que l'on paie en caisse.
    public static func stored(in defaults: UserDefaults = .standard) -> BudgetBasis {
        defaults.string(forKey: storageKey).flatMap(BudgetBasis.init(rawValue:)) ?? .checkout
    }

    public static func store(_ basis: BudgetBasis, in defaults: UserDefaults = .standard) {
        defaults.set(basis.rawValue, forKey: storageKey)
    }
}

extension ShoppingSummary {
    /// Montant comparé au budget : ticket, ou ce qui est mangé dans la semaine.
    public func budgetCostEur(_ basis: BudgetBasis) -> Double {
        basis == .checkout ? checkoutEur : weekCostEur
    }
}
