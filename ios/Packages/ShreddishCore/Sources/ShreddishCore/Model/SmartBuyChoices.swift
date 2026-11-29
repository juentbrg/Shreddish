import Foundation

/// Réponses aux achats malins proposés (spec 027), par identifiant du produit d'origine : acceptée (oui), refusée
/// (non), pas encore proposée (absente). Réglage de l'appareil (UserDefaults) : pas de champ de schéma.
public enum SmartBuyChoices {
    public static let storageKey = "smartBuyChoices"

    public static func all(in defaults: UserDefaults = .standard) -> [String: Bool] {
        defaults.dictionary(forKey: storageKey) as? [String: Bool] ?? [:]
    }

    /// Produits achetés sous leur forme moins chère.
    public static func accepted(in defaults: UserDefaults = .standard) -> Set<String> {
        Set(all(in: defaults).filter(\.value).keys)
    }

    public static func decision(for productId: String, in defaults: UserDefaults = .standard) -> Bool? {
        all(in: defaults)[productId]
    }

    /// `nil` : de nouveau proposé.
    public static func set(_ accepted: Bool?, for productId: String, in defaults: UserDefaults = .standard) {
        var choices = all(in: defaults)
        choices[productId] = accepted
        defaults.set(choices, forKey: storageKey)
    }
}
