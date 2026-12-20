import Foundation

/// Œufs entiers (spec 033, FR-3311) : ajustés à l'œuf près, un au moins, comme les féculents rigides. Blanc d'œuf
/// (levier protéines), jaune, œuf en poudre, œufs au lait, œufs de caille et de poisson : hors champ.
public enum WholeEgg {
    /// Poids d'un œuf écrit en g (produit `oeuf` : pièce de 60 g, exemple « Œuf | 2 piece (60 g) » des consignes).
    public static let eggG = 60.0
    static let product = "oeuf"
    static let excluded = ["blanc", "jaune", "poudre", "lait", "caille", "lompe", "lump", "cabillaud", "truite", "saumon"]

    /// Œuf entier : produit `oeuf` par le code Ciqual, sinon nom (Ciqual, à défaut celui de l'IA) commençant par
    /// « œuf », hors exclusions.
    public static func isWholeEgg(_ ingredient: IngredientDTO, catalog: PriceCatalog = .shared) -> Bool {
        if let code = ingredient.foodCode, catalog.links[code]?.product.id == product { return true }
        let name = RigidStarch.name(of: ingredient)
        guard TextNormalizer.words(name).first == "oeuf" else { return false }
        return !RigidStarch.excluded(name, excluded)
    }

    /// Nombre d'œufs de la ligne (pièces, ou g divisés par `eggG`) ; `nil` si ce n'est pas un œuf entier.
    public static func count(of ingredient: IngredientDTO) -> Double? {
        guard isWholeEgg(ingredient), let unit = ingredient.measureUnit else { return nil }
        return unit == .piece ? ingredient.quantity : ingredient.quantity / eggG
    }

    /// Œufs multipliés par `factor`, ramenés à l'œuf entier le plus proche (un au moins) ; prix recalculé.
    public static func placed(_ ingredient: IngredientDTO, factor: Double) -> IngredientDTO {
        guard let count = count(of: ingredient) else { return ingredient }
        let eggs = max(1, (count * factor).rounded())
        var result = ingredient
        result.quantity = ingredient.measureUnit == .piece ? eggs : eggs * eggG
        AIOutputValidator.applyUnitPrice(&result)
        return result
    }
}
