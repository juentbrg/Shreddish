import Foundation

/// Astuce d'achat (spec 027, FR-2715) : morceau moins cher à préparer soi-même (achat malin : poulet entier à
/// découper, rôti à dégraisser) ou produit fait maison (seitan, soja texturé). Toujours proposée, jamais imposée :
/// réponse gardée dans `SmartBuyChoices`, les repas n'en utilisent qu'une fois acceptée.
public struct BudgetHack: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable {
        case cut, homemade
    }

    /// Clé de `SmartBuyChoices` : produit d'origine (achat malin) ou produit de l'astuce.
    public let id: String
    public let kind: Kind
    /// Produit acheté.
    public let label: String
    /// Préparation à la maison (clés traduites par l'application), morceaux seulement.
    public let prep: [String]

    /// Astuces du catalogue : achats malins avec préparation, puis produits faits maison.
    public static func available(prices: PriceCatalog = .shared) -> [BudgetHack] {
        let cuts = prices.smartBuys.values.filter { !$0.prep.isEmpty }.sorted { $0.original.id < $1.original.id }
            .map { BudgetHack(id: $0.original.id, kind: .cut, label: $0.product.label, prep: $0.prep) }
        let homemade = BudgetGuide.hackProducts.keys.sorted().compactMap { id in
            prices.product(id: id).map { BudgetHack(id: id, kind: .homemade, label: $0.label, prep: []) }
        }
        return cuts + homemade
    }
}
