import Foundation

/// Astuces d'achat d'un planning (spec 027, FR-2718), par identifiant du produit d'origine. Budget serré à la
/// génération (plafond sous 1,15 × le minimum estimé sans astuce, `isTight`) : un « oui » déjà donné s'applique
/// d'office, les recettes nomment directement
/// ce qui est acheté (rien à signaler). Au-dessus : jamais d'office, la carte des courses le propose à chaque
/// planning, la réponse ne vaut que pour lui. Réglage de l'appareil (UserDefaults) : pas de champ de schéma.
public enum PlanHacks {
    public enum Use: String, Codable, Sendable {
        /// Appliquée d'office à la génération : recettes et courses nomment le produit acheté.
        case applied
        /// Acceptée sur la carte des courses : la ligne indique ce qu'elle remplace.
        case accepted
        case declined
    }

    public static let storageKey = "planHacks"

    /// Budget serré : plafond de la période sous `BudgetGuide.tightRatio` × le minimum estimé (le minimum est
    /// optimiste, mesuré le 2026-12-01 : tickets réels au-dessus du plafond même juste au-dessus du minimum).
    public static func isTight(ceilingEur: Double, minimumEur: Double) -> Bool {
        ceilingEur < minimumEur * BudgetGuide.tightRatio
    }

    public static func uses(planId: UUID, in defaults: UserDefaults = .standard) -> [String: Use] {
        let all = defaults.dictionary(forKey: storageKey) as? [String: [String: String]] ?? [:]
        return (all[planId.uuidString] ?? [:]).compactMapValues(Use.init(rawValue:))
    }

    /// Produits achetés sous leur forme moins chère pour ce planning ; aucun sans planning.
    public static func accepted(planId: UUID?, in defaults: UserDefaults = .standard) -> Set<String> {
        guard let planId else { return [] }
        return Set(uses(planId: planId, in: defaults).filter { $0.value != .declined }.keys)
    }

    public static func store(_ uses: [String: Use], planId: UUID, in defaults: UserDefaults = .standard) {
        var all = defaults.dictionary(forKey: storageKey) as? [String: [String: String]] ?? [:]
        all[planId.uuidString] = uses.isEmpty ? nil : uses.mapValues(\.rawValue)
        defaults.set(all, forKey: storageKey)
    }

    /// `nil` : de nouveau proposée.
    public static func set(_ use: Use?, for productId: String, planId: UUID, in defaults: UserDefaults = .standard) {
        var current = uses(planId: planId, in: defaults)
        current[productId] = use
        store(current, planId: planId, in: defaults)
    }

    /// Astuces d'un nouveau planning : budget serré, réponses de l'appareil aux achats malins (oui appliqué,
    /// non refusé) ; sinon, aucune.
    public static func atGeneration(
        choices: [String: Bool], tight: Bool, prices: PriceCatalog = .shared
    ) -> [String: Use] {
        guard tight else { return [:] }
        return choices.filter { prices.smartBuy(productId: $0.key) != nil }.mapValues { $0 ? .applied : .declined }
    }

    /// Astuces envoyées dans les repères de l'IA : produits faits maison acceptés sur l'appareil, achats malins
    /// appliqués à ce planning.
    public static func guideAccepted(choices: [String: Bool], uses: [String: Use], prices: PriceCatalog = .shared) -> Set<String> {
        let homemade = choices.filter { $0.value && prices.smartBuy(productId: $0.key) == nil }.keys
        return Set(homemade).union(uses.filter { $0.value == .applied }.keys)
    }
}
