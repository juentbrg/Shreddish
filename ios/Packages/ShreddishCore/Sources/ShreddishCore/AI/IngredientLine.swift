import Foundation

/// Ingrédient renvoyé par l'IA en une ligne (spec 027, réponse compacte) : « Riz basmati cru | 80 g »,
/// « Œuf | 2 piece (60 g) ». Trois fois moins de texte qu'un objet ; rayon déduit par l'application.
public enum IngredientLine {
    /// Motif imposé dans le schéma de réponse.
    public static let pattern = #"^[^|]+ \| [0-9]+([.,][0-9]+)? (g|ml|piece)( \([0-9]+([.,][0-9]+)? g\))?$"#

    private static let regex = try? NSRegularExpression(
        pattern: #"^\s*(.+?)\s*\|\s*([0-9]+(?:[.,][0-9]+)?)\s*(g|ml|pi[eè]ces?)\s*(?:\(\s*([0-9]+(?:[.,][0-9]+)?)\s*g\s*\))?\s*$"#,
        options: [.caseInsensitive]
    )

    /// Ingrédient lu, coût 0 jusqu'au calcul par l'application ; `nil` si la ligne ne suit pas le format.
    public static func parse(_ text: String, prices: PriceCatalog = .shared) -> IngredientDTO? {
        let range = NSRange(text.startIndex..., in: text)
        guard let regex, let match = regex.firstMatch(in: text, range: range), match.numberOfRanges == 5 else { return nil }
        func group(_ index: Int) -> String? {
            Range(match.range(at: index), in: text).map { String(text[$0]) }
        }
        func number(_ value: String?) -> Double? { value.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) } }
        guard let name = group(1)?.trimmingCharacters(in: .whitespaces), !name.isEmpty, let quantity = number(group(2)), let rawUnit = group(3)?.lowercased() else {
            return nil
        }
        let unit = rawUnit.hasPrefix("pi") ? MeasureUnit.piece.rawValue : rawUnit
        var ingredient = IngredientDTO(
            name: name, quantity: quantity, unit: unit, aisle: .autre, costEur: 0,
            pieceG: unit == MeasureUnit.piece.rawValue ? number(group(4)) : nil
        )
        ingredient.aisle = aisle(of: ingredient, prices: prices)
        return ingredient
    }

    /// Rayon : mot-clé certain, sinon produit du catalogue (par le nom, puis par l'aliment Ciqual reconnu), sinon
    /// « autre ».
    static func aisle(of ingredient: IngredientDTO, prices: PriceCatalog) -> Aisle {
        if let aisle = AisleClassifier.inferred(ingredient.name) ?? prices.purchase(for: ingredient)?.product.aisle { return aisle }
        guard case let .confident(food) = FoodMatcher.match(ingredient.name) else { return .autre }
        var coded = ingredient
        coded.foodCode = food.code
        return prices.purchase(for: coded)?.product.aisle ?? .autre
    }

    /// Ligne d'un ingrédient (exemples, fixtures).
    public static func format(_ ingredient: IngredientDTO) -> String {
        func number(_ value: Double) -> String {
            value == value.rounded() ? String(Int(value)) : String(value)
        }
        let piece = ingredient.unit == MeasureUnit.piece.rawValue ? ingredient.pieceG.map { " (\(number($0)) g)" } ?? "" : ""
        return "\(ingredient.name) | \(number(ingredient.quantity)) \(ingredient.unit)\(piece)"
    }
}
