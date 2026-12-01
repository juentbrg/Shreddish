import Foundation

/// Façon de manger (spec 027, FR-2719) : routine (mêmes plats souvent), équilibré, varié. Règle les répétitions
/// tolérées, la part d'une même protéine dans les déjeuners et dîners et le nombre de sources du minimum estimé.
/// Réglage de l'appareil (UserDefaults, pas de champ de schéma) : automatique par défaut (FR-2720), selon le budget.
public enum Variety: String, Codable, Sendable, CaseIterable {
    case routine
    case balanced
    case varied

    public static let storageKey = "variety"
    /// Valeur stockée du réglage automatique.
    public static let autoRawValue = "auto"

    /// Choix de l'utilisateur ; `nil` : automatique, selon le budget.
    public static func choice(in defaults: UserDefaults = .standard) -> Variety? {
        defaults.string(forKey: storageKey).flatMap(Variety.init(rawValue:))
    }

    public static func store(_ variety: Variety?, in defaults: UserDefaults = .standard) {
        defaults.set(variety?.rawValue ?? autoRawValue, forKey: storageKey)
    }

    /// Ordre de variété : routine 0, équilibré 1, varié 2.
    public var rank: Int { Self.allCases.firstIndex(of: self) ?? 1 }

    /// Variété selon la marge du budget sur le minimum estimé (FR-2720) : serré → routine, confortable → varié,
    /// équilibré entre les deux. Le prix passe avant la variété.
    public static func adapted(budgetToMinimum ratio: Double) -> Variety {
        ratio < BudgetGuide.tightRatio ? .routine : ratio >= BudgetGuide.comfortableRatio ? .varied : .balanced
    }

    /// Même composition de déjeuner ou dîner tolérée au plus ce nombre de fois dans la semaine.
    public var maxRepeats: Int {
        switch self {
        case .routine: 3
        case .balanced: 2
        case .varied: 1
        }
    }

    /// Part maximale des déjeuners et dîners portés par une même source de protéines maigre.
    public var proteinShare: Double {
        switch self {
        case .routine: 0.5
        case .balanced: 0.35
        case .varied: 0.25
        }
    }

    /// Sources maigres les moins chères mêlées à parts égales dans le minimum estimé.
    var floorSources: Int {
        switch self {
        case .routine: 2
        case .balanced: 3
        case .varied: 4
        }
    }

    /// Repas au plus pour une même protéine sur `mainMeals` déjeuners et dîners (au moins 2).
    public func proteinCap(mainMeals: Int) -> Int {
        max(2, Int((Double(mainMeals) * proteinShare).rounded(.up)))
    }
}
