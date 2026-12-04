import Foundation

/// Envie choisie au remplacement d'un repas (« Une envie particulière ? », spec 014, FR-1411) : liste fermée, jamais de
/// texte libre dans le prompt (pas d'injection). Identifiants envoyés à l'IA dans `cravings`.
public enum Craving: String, CaseIterable, Codable, Sendable {
    case spicy, quick, comforting, light, fresh, crunchy, creamy
    case noCooking = "no_cooking", onePot = "one_pot", oven, grilled
    case soup, salad, pasta, rice, potatoes, eggs, fish, chicken, beef, pork, vegetarian, legumes, cheese, sweet
    case asian, italian, mexican, indian, mediterranean, oriental, french

    /// Envies au plus par remplacement.
    public static let maxPicked = 3

    /// Nom français de l'aliment visé, pour écarter les envies interdites par un régime ou un aliment banni.
    public var food: String? {
        switch self {
        case .fish: "poisson"
        case .chicken: "poulet"
        case .beef: "bœuf"
        case .pork: "porc"
        case .eggs: "œuf"
        case .cheese: "fromage"
        case .pasta: "pâtes"
        case .rice: "riz"
        case .potatoes: "pomme de terre"
        case .legumes: "lentilles"
        default: nil
        }
    }

    /// Compatible avec les régimes et les aliments bannis (une envie « porc » n'est jamais proposée en halal).
    public func allowed(diets: [Diet], excluded: [String]) -> Bool {
        guard let food else { return true }
        let probe = MealDTO(
            type: .lunch, name: food, ingredients: [], steps: [], prepMinutes: 0, costEur: 0, kcal: 0, proteinG: 0,
            carbsG: 0, fatG: 0, prepSessionRef: nil
        )
        return Diet.violation(in: probe, diets: diets) == nil && AIOutputValidator.excludedFood(in: probe, excluded: excluded) == nil
    }
}
