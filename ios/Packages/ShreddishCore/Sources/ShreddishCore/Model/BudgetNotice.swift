import Foundation

/// Position des courses d'un planning face au budget et au plafond du foyer (spec 027 ; 2026-12-15), mêmes cas que la
/// pastille de la carte des courses. Montants dans la même devise ; `checkout` : ticket, `eaten` : ticket sans le stock
/// gardé pour la suite (FR-2723).
public enum BudgetStanding: String, Codable, Sendable, CaseIterable {
    case inBudget
    /// Au-dessus du budget, sous le plafond : information, pas une alerte.
    case overBudget
    /// Ticket au-dessus du plafond seulement à cause du stock gardé pour la suite : information.
    case stockOverCeiling
    /// Ce qui est mangé dépasse le plafond : alerte, « Réduire le coût » proposé.
    case overCeiling

    public static let epsilon = 0.005

    public static func of(checkout: Double, eaten: Double, budget: Double, ceiling: Double) -> BudgetStanding {
        if checkout <= budget + epsilon { return .inBudget }
        if checkout <= ceiling + epsilon { return .overBudget }
        return eaten <= ceiling + epsilon ? .stockOverCeiling : .overCeiling
    }

    public var isAlert: Bool { self == .overCeiling }
}

/// Bandeau du budget d'un planning, effaçable (2026-12-15). Effacé pour une position : caché tant que le planning
/// reste dans cette position ; montré de nouveau quand elle change (au-dessus du plafond après avoir été dessous,
/// par exemple), puis effaçable à nouveau. Réglage de l'appareil (UserDefaults), par planning : survit au redémarrage.
public enum BudgetNotice {
    public static let storageKey = "budgetNoticeDismissed"

    /// Position pour laquelle le bandeau de ce planning a été effacé.
    public static func dismissed(planId: UUID, in defaults: UserDefaults = .standard) -> BudgetStanding? {
        let all = defaults.dictionary(forKey: storageKey) as? [String: String] ?? [:]
        return all[planId.uuidString].flatMap(BudgetStanding.init(rawValue:))
    }

    public static func dismiss(_ standing: BudgetStanding, planId: UUID, in defaults: UserDefaults = .standard) {
        var all = defaults.dictionary(forKey: storageKey) as? [String: String] ?? [:]
        all[planId.uuidString] = standing.rawValue
        defaults.set(all, forKey: storageKey)
    }

    /// Bandeau montré : hors budget et pas effacé pour cette même position.
    public static func isShown(_ standing: BudgetStanding, planId: UUID, in defaults: UserDefaults = .standard) -> Bool {
        standing != .inBudget && dismissed(planId: planId, in: defaults) != standing
    }
}
