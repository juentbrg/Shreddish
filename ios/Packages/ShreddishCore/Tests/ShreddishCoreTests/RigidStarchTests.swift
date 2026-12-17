// Lecture du fichier de cas partagés JSON : formes connues, conversions forcées voulues (échec = test rouge).
// swiftlint:disable force_cast
import Foundation
import Testing
@testable import ShreddishCore

/// Spec 033 : féculents rigides. Cas partagés avec Android (`shared/fixtures/starch_cases.json`), puis cas propres
/// au solveur.
struct RigidStarchTests {
    let resolver = NutritionResolver(cache: InMemoryFoodMatchCache())

    static func ingredient(_ item: [String: Any]) -> IngredientDTO {
        IngredientDTO(
            name: item["name"] as! String, quantity: (item["quantity"] as? Double) ?? 0, unit: (item["unit"] as? String) ?? "g",
            aisle: .epicerie, costEur: 0, pieceG: item["piece_g"] as? Double, foodCode: item["food_code"] as? Int
        )
    }

    static func kindLabel(_ kind: RigidStarch.Kind?) -> String? {
        switch kind {
        case .rice: "rice"
        case let .bread(unitG): "bread:\(Int(unitG))"
        case nil: nil
        }
    }

    @Test func sharedClassification() throws {
        let file = try SharedRulesTests.fixture("starch_cases")
        for case let item as [String: Any] in try #require(file["classification"] as? [Any]) {
            let kind = RigidStarch.kind(of: Self.ingredient(item))
            #expect(Self.kindLabel(kind) == item["expected"] as? String, "\(item)")
        }
    }

    @Test func sharedPracticalQuantities() throws {
        let file = try SharedRulesTests.fixture("starch_cases")
        for case let item as [String: Any] in try #require(file["practical"] as? [Any]) {
            let result = RigidStarch.practical(Self.ingredient(item["ingredient"] as! [String: Any]))
            let expected = item["expected"] as! [String: Any]
            #expect(result.quantity == expected["quantity"] as! Double, "\(item["label"]!)")
            #expect(result.unit == expected["unit"] as! String, "\(item["label"]!)")
        }
    }

    @Test func sharedAdjustKeepsPracticalQuantities() throws {
        let file = try SharedRulesTests.fixture("starch_cases")
        for case let item as [String: Any] in try #require(file["adjust"] as? [Any]) {
            let t = item["targets"] as! [String: Double]
            let targets = MacroTotals(kcal: t["kcal"]!, proteinG: t["protein_g"]!, carbsG: t["carbs_g"]!, fatG: t["fat_g"]!)
            let meals = (item["meals"] as! [[String: Any]]).map { meal in
                let draft = MealDTO(
                    type: MealType(rawValue: meal["type"] as! String)!, name: "Repas",
                    ingredients: (meal["ingredients"] as! [[String: Any]]).map(Self.ingredient), steps: [], prepMinutes: 20,
                    costEur: 0, kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, prepSessionRef: nil
                )
                return resolver.resolve(draft, keepCodes: true).meal
            }
            let expect = item["expect"] as! [String: Any]
            for adjusted in [PortionAdjuster.adjust(meals, to: targets, resolver: resolver),
                             PortionAdjuster.adjust(meals, to: targets, resolver: resolver, oil: nil)] {
                for meal in adjusted {
                    for ingredient in meal.ingredients {
                        if let raw = RigidStarch.rawRiceG(of: ingredient) {
                            #expect(raw >= expect["rice_min_g"] as! Double, "\(item["label"]!)")
                            #expect(raw.truncatingRemainder(dividingBy: expect["rice_step_g"] as! Double) == 0, "\(item["label"]!)")
                        }
                        if case let .bread(unitG) = RigidStarch.kind(of: ingredient) {
                            #expect(unitG == expect["bread_unit_g"] as? Double)
                            #expect(ingredient.unit == "g")
                            #expect(ingredient.quantity.truncatingRemainder(dividingBy: unitG) == 0, "\(item["label"]!)")
                        }
                    }
                    // Macros recalculées depuis les quantités finales (FR-3303).
                    let sum = meal.ingredients.reduce(MacroTotals.zero) { total, ingredient in
                        total + (resolver.macrosPerGram(of: ingredient) ?? .zero) * (ingredient.grams ?? 0)
                    }.rounded
                    #expect(meal.macros == sum, "\(item["label"]!)")
                }
            }
        }
    }

    @Test func sharedLeftovers() throws {
        let file = try SharedRulesTests.fixture("starch_cases")
        for case let item as [String: Any] in try #require(file["leftovers"] as? [Any]) {
            let days = (item["days"] as! [[String: Any]]).map { day in
                DayPlanDTO(dayOffset: day["day_offset"] as! Int, meals: (day["meals"] as! [[String: Any]]).map { meal in
                    let rice = meal["rice_g"] as! Double
                    var dto = MealDTO(
                        type: MealType(rawValue: meal["type"] as! String)!, name: "Repas",
                        ingredients: rice > 0 ? [IngredientDTO(name: "Riz basmati cru", quantity: rice, unit: "g", aisle: .epicerie,
                                                               costEur: 0, foodCode: 9119)] : [],
                        steps: [], prepMinutes: 20, costEur: 0, kcal: 0, proteinG: 0, carbsG: 0, fatG: 0,
                        prepSessionRef: meal["prep_session_ref"] as? Int
                    )
                    dto.time = meal["time"] as? String
                    return dto
                })
            }
            let found = RigidStarch.leftovers(in: days).map { pair -> [String: Any] in
                ["cook": [pair.cookDay, pair.cookIndex], "reuse": [pair.reuseDay, pair.reuseIndex], "cook_g": pair.cookRawG,
                 "reuse_g": pair.reuseRawG]
            }
            let expected = item["expected"] as! [[String: Any]]
            #expect(found.count == expected.count, "\(item["label"]!)")
            for (one, two) in zip(found, expected) {
                #expect(one["cook"] as! [Int] == two["cook"] as! [Int], "\(item["label"]!)")
                #expect(one["reuse"] as! [Int] == two["reuse"] as! [Int], "\(item["label"]!)")
                #expect(one["cook_g"] as! Double == two["cook_g"] as! Double, "\(item["label"]!)")
                #expect(one["reuse_g"] as! Double == two["reuse_g"] as! Double, "\(item["label"]!)")
            }
        }
    }

    @Test func sharedFreezeTips() throws {
        let file = try SharedRulesTests.fixture("starch_cases")
        for case let item as [String: Any] in try #require(file["freeze_tip"] as? [Any]) {
            let days = (item["uses"] as! [[String: Any]]).map { use in
                DayPlanDTO(dayOffset: use["day_offset"] as! Int, meals: [MealDTO(
                    type: .breakfast, name: "Repas", ingredients: [Self.ingredient(use)], steps: [], prepMinutes: 5, costEur: 0,
                    kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, prepSessionRef: nil
                )])
            }
            let tip = RigidStarch.freezeTip(
                lineKey: item["line_key"] as! String, leftover: item["leftover"] as! Double, keepsDays: item["keeps_days"] as! Int,
                days: days
            )
            #expect(tip?.rawValue == item["expected"] as? String, "\(item["label"]!)")
        }
    }

    // MARK: Solveur

    func meal(_ type: MealType, _ ingredients: [IngredientDTO]) -> MealDTO {
        resolver.resolve(MealDTO(
            type: type, name: "Repas", ingredients: ingredients, steps: [], prepMinutes: 20, costEur: 0, kcal: 0, proteinG: 0,
            carbsG: 0, fatG: 0, prepSessionRef: nil
        ), keepCodes: true).meal
    }

    func food(_ name: String, _ grams: Double, _ code: Int) -> IngredientDTO {
        IngredientDTO(name: name, quantity: grams, unit: "g", aisle: .epicerie, costEur: 0, foodCode: code)
    }

    /// Cas de l'utilisateur : riz midi et soir avec des pâtes, petite cible. Avant : facteur commun, riz à 20 g.
    @Test func riceNeverFallsUnderFortyGrams() {
        let meals = [
            meal(.lunch, [food("Poulet", 120, 36017), food("Riz basmati cru", 40, 9119)]),
            meal(.dinner, [food("Poulet", 120, 36017), food("Riz basmati cru", 40, 9119), food("Pâtes crues", 40, 9810)]),
        ]
        let low = MacroTotals(kcal: 900, proteinG: 80, carbsG: 50, fatG: 20)
        let adjusted = PortionAdjuster.adjust(meals, to: low, resolver: resolver, oil: nil)
        let rice = adjusted.flatMap(\.ingredients).filter { RigidStarch.kind(of: $0) == .rice }.map(\.quantity)
        #expect(rice == [40, 40])
        // Les pâtes, élastiques, portent la baisse.
        let pasta = adjusted[1].ingredients.first { $0.foodCode == 9810 }?.quantity ?? 0
        #expect(pasta < 40)
    }

    /// Riz posé par le facteur des féculents, au pas de 10 g : il suit la cible quand rien d'autre ne le peut.
    @Test func riceFollowsTargetsByTenGramSteps() {
        let meals = [meal(.lunch, [food("Poulet", 150, 36017), food("Riz basmati cru", 60, 9119)])]
        let high = MacroTotals(kcal: 650, proteinG: 40, carbsG: 75, fatG: 6)
        let adjusted = PortionAdjuster.adjust(meals, to: high, resolver: resolver, oil: nil)
        let rice = adjusted[0].ingredients.first { RigidStarch.kind(of: $0) == .rice }?.quantity ?? 0
        #expect(rice > 60)
        #expect(rice.truncatingRemainder(dividingBy: 10) == 0)
    }

    @Test func elasticStarchDetection() {
        let riceOnly = [meal(.lunch, [food("Poulet", 150, 36017), food("Riz basmati cru", 60, 9119)])]
        #expect(!PortionAdjuster.hasElasticStarch(riceOnly, resolver: resolver))
        let withPasta = riceOnly + [meal(.dinner, [food("Pâtes crues", 80, 9810)])]
        #expect(PortionAdjuster.hasElasticStarch(withPasta, resolver: resolver))
    }

    @Test func promptsCarryStarchRules() {
        let system = PromptBuilder.systemInstructions()
        #expect(system.contains("au moins 40 g cru par repas"))
        #expect(system.contains("au moins un repas avec un féculent souple"))
        #expect(system.contains("« Pain de mie | 50 g » pour"))
        #expect(PromptBuilder.recipeInstructions().contains("2 tranches de pain de mie (50 g)"))
    }
}
