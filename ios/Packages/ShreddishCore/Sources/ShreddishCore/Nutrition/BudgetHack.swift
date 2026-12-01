import Foundation

/// Astuce d'achat (spec 027, FR-2715) : morceau moins cher à préparer soi-même (achat malin : poulet entier à
/// découper, rôti à dégraisser) ou produit fait maison (seitan, soja texturé). Toujours proposée, jamais imposée :
/// réponse gardée dans `SmartBuyChoices`, les repas n'en utilisent qu'une fois acceptée ; achat malin appliqué
/// d'office seulement sous le minimum (`PlanHacks`, FR-2718).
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

    /// Produit acheté par un achat malin appliqué, tel que nommé dans les recettes (FR-2718).
    public static let ingredientNames: [String: String] = [
        "porc filet": "Rôti de porc dégraissé", "poulet entier": "Poulet entier découpé",
    ]

    /// Nom de recette du produit acheté par un achat malin.
    public static func ingredientName(_ smartBuy: SmartBuy) -> String {
        ingredientNames[smartBuy.productId] ?? smartBuy.product.label
    }

    /// Repas d'un planning aux achats malins appliqués d'office (FR-2718) : ingrédient du morceau d'origine ou de son
    /// équivalent nommé comme le produit acheté, rattaché au morceau d'origine (courses : achat malin, part gardée)
    /// et chiffré au kg préparé ; recettes, coût des repas et courses disent la même chose.
    public static func applied(to meal: MealDTO, hacks: Set<String>, prices: PriceCatalog = .shared) -> MealDTO {
        let swaps = hacks.compactMap { prices.smartBuy(productId: $0) }
        guard !swaps.isEmpty else { return meal }
        var meal = meal
        var changed = false
        meal.ingredients = meal.ingredients.map { ingredient in
            guard ingredient.measureUnit != .piece, let link = prices.purchase(for: ingredient),
                  let swap = swaps.first(where: { [$0.original.id, $0.productId].contains(link.product.id) }) else { return ingredient }
            var ingredient = ingredient
            ingredient.name = ingredientName(swap)
            var edibleYield = link.edibleYield
            if link.product.id != swap.original.id {
                // Équivalent nommé par l'IA : code du morceau d'origine de même part comestible (cuit ou cru).
                let codes = prices.links.filter { $0.value.product.id == swap.original.id }.sorted { $0.key < $1.key }
                guard let code = codes.first(where: { $0.value.edibleYield == link.edibleYield }) ?? codes.first else { return ingredient }
                ingredient.foodCode = code.key
                edibleYield = code.value.edibleYield
            }
            ingredient.unitPriceEur = BudgetMath.cents(swap.perKg / max(edibleYield, 0.01))
            AIOutputValidator.applyUnitPrice(&ingredient)
            changed = true
            return ingredient
        }
        if changed { meal.costEur = BudgetMath.cents(meal.ingredients.reduce(0) { $0 + $1.costEur }) }
        return meal
    }
}
