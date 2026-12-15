// Lecture du fichier de cas partagés JSON : formes connues, conversions forcées voulues (échec = test rouge).
// swiftlint:disable force_cast
import Foundation
import Testing
@testable import ShreddishCore

/// Spec 007 (FR-605, FR-606) : compléments à macros en g, posés par demi-dose ; laitages maigres dans le levier
/// protéines (spec 033). Cas partagés avec Android (`shared/fixtures/supplement_cases.json`).
struct SupplementDoseTests {
    static func whey(_ file: [String: Any], serving: Bool = true) -> OwnedSupplement {
        let item = file["supplement"] as! [String: Any]
        let info = serving
            ? SupplementInfo(
                servingG: item["serving_g"] as? Double, kcalPerServing: item["kcal"] as? Double,
                proteinPerServingG: item["protein_g"] as? Double, carbsPerServingG: item["carbs_g"] as? Double,
                fatPerServingG: item["fat_g"] as? Double
            )
            : SupplementInfo()
        return OwnedSupplement(name: item["name"] as! String, info: info)
    }

    static func resolver(_ file: [String: Any], serving: Bool = true) -> NutritionResolver {
        NutritionResolver(cache: InMemoryFoodMatchCache(), supplements: [whey(file, serving: serving)])
    }

    static func meal(_ ingredients: [IngredientDTO], type: MealType = .snack) -> MealDTO {
        MealDTO(
            type: type, name: "Collation", ingredients: ingredients, steps: [], prepMinutes: 5, costEur: 0, kcal: 0, proteinG: 0,
            carbsG: 0, fatG: 0, prepSessionRef: nil
        )
    }

    @Test func sharedNormalization() throws {
        let file = try SharedRulesTests.fixture("supplement_cases")
        for (key, serving) in [("normalize", true), ("normalize_without_serving", false)] {
            let resolver = Self.resolver(file, serving: serving)
            for case let item as [String: Any] in try #require(file[key] as? [Any]) {
                let line = try #require(IngredientLine.parse(item["line"] as! String), "\(item)")
                let result = resolver.resolve(Self.meal([line])).meal.ingredients[0]
                let expected = item["expected"] as! [String: Any]
                #expect(result.quantity == expected["quantity"] as! Double, "\(item["label"]!)")
                #expect(result.unit == expected["unit"] as! String, "\(item["label"]!)")
            }
        }
    }

    @Test func sharedHalfDoses() throws {
        let file = try SharedRulesTests.fixture("supplement_cases")
        let resolver = Self.resolver(file)
        for case let item as [String: Any] in try #require(file["doses"] as? [Any]) {
            let whey = IngredientDTO(name: "Whey", quantity: item["quantity"] as! Double, unit: "g", aisle: .autre, costEur: 0)
            let placed = PortionAdjuster.placeDoses(item["factor"] as! Double, in: Self.meal([whey]), resolver: resolver)
            #expect(placed.ingredients[0].quantity == item["expected"] as! Double, "\(item["label"]!)")
        }
    }

    @Test func sharedLeanProteinLever() throws {
        let file = try SharedRulesTests.fixture("supplement_cases")
        let resolver = NutritionResolver(cache: InMemoryFoodMatchCache())
        for case let item as [String: Any] in try #require(file["lever"] as? [Any]) {
            let code = item["food_code"] as! Int
            let ingredient = IngredientDTO(name: "Aliment", quantity: 100, unit: "g", aisle: .autre, costEur: 0, foodCode: code)
            let perGram = try #require(resolver.macrosPerGram(of: ingredient))
            let lever = PortionAdjuster.lever(of: ingredient, perGram: perGram, resolver: resolver)
            #expect((lever == .protein ? "protein" : nil) == item["expected"] as? String, "\(item["label"]!)")
        }
    }

    /// Whey écrite en doses (« 1 g ») : ramenée en g, macros comptées, puis posée par demi-dose par le solveur.
    @Test func adjustCountsAndPlacesWhey() throws {
        let file = try SharedRulesTests.fixture("supplement_cases")
        let resolver = Self.resolver(file)
        let lines = ["Whey | 1 g", "Flocons d'avoine | 60 g", "Lait demi-écrémé | 200 ml"]
        let draft = Self.meal(lines.compactMap { IngredientLine.parse($0) }, type: .breakfast)
        let resolved = resolver.resolve(draft)
        #expect(resolved.verified)
        #expect(resolved.meal.ingredients[0].quantity == 30)
        #expect(resolved.meal.proteinG >= 24)
        for protein in [20.0, 60.0] {
            let targets = MacroTotals(kcal: 500, proteinG: protein, carbsG: 55, fatG: 10)
            let adjusted = PortionAdjuster.adjust([resolved.meal], to: targets, resolver: resolver, oil: nil)[0]
            let whey = adjusted.ingredients[0].quantity
            #expect(whey >= 15 && whey.truncatingRemainder(dividingBy: 15) == 0, "\(whey)")
            let recomputed = adjusted.ingredients.reduce(MacroTotals.zero) { total, ingredient in
                total + (resolver.macrosPerGram(of: ingredient) ?? .zero) * (ingredient.grams ?? 0)
            }
            #expect(abs(recomputed.proteinG - adjusted.proteinG) < 0.6)
        }
    }

    /// Prise de masse : protéines au-dessus de la cible, glucides en dessous. Le solveur ne sacrifie plus les
    /// féculents pour les protéines qu'ils portent (spec 033, régression mesurée).
    @Test func highCarbTargetKeepsStarches() {
        let resolver = NutritionResolver(cache: InMemoryFoodMatchCache())
        let lines = [
            "Filet de poulet | 120 g", "Pâtes sèches | 120 g", "Fromage blanc 0 % | 250 g", "Huile de colza | 10 ml",
        ]
        let draft = Self.meal(lines.compactMap { IngredientLine.parse($0) }, type: .lunch)
        let meal = resolver.resolve(draft).meal
        let targets = MacroTotals(kcal: meal.kcal * 1.15, proteinG: meal.proteinG * 0.8, carbsG: meal.carbsG * 1.35, fatG: meal.fatG)
        let adjusted = PortionAdjuster.adjust([meal], to: targets, resolver: resolver, oil: nil)[0]
        let pasta = adjusted.ingredients.first { $0.name.hasPrefix("Pâtes") }?.quantity ?? 0
        #expect(pasta > 120, "\(pasta)")
        let cheese = adjusted.ingredients.first { $0.name.hasPrefix("Fromage") }?.quantity ?? 0
        #expect(cheese < 250, "\(cheese)")
    }
}
