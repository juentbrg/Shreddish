// Lecture du fichier de cas partagés JSON : formes connues, conversions forcées voulues (échec = test rouge).
// swiftlint:disable force_cast
import Foundation
import Testing
@testable import ShreddishCore

/// Spec 033, FR-3311 : œufs entiers ajustés à l'œuf près. Cas partagés avec Android (`shared/fixtures/starch_cases.json`).
struct WholeEggTests {
    let resolver = NutritionResolver(cache: InMemoryFoodMatchCache())

    @Test func sharedClassification() throws {
        let file = try SharedRulesTests.fixture("starch_cases")
        for case let item as [String: Any] in try #require(file["egg_classification"] as? [Any]) {
            #expect(WholeEgg.isWholeEgg(RigidStarchTests.ingredient(item)) == item["expected"] as! Bool, "\(item)")
        }
    }

    @Test func sharedPlacedQuantities() throws {
        let file = try SharedRulesTests.fixture("starch_cases")
        for case let item as [String: Any] in try #require(file["egg_placed"] as? [Any]) {
            let ingredient = RigidStarchTests.ingredient(item["ingredient"] as! [String: Any])
            let result = WholeEgg.placed(ingredient, factor: item["factor"] as! Double)
            let expected = item["expected"] as! [String: Any]
            #expect(result.quantity == expected["quantity"] as! Double, "\(item["label"]!)")
            #expect(result.unit == expected["unit"] as! String, "\(item["label"]!)")
        }
    }

    /// Œufs à l'œuf près (un au moins, au plus 1,6 fois l'IA), macros exactes, jour dans les cibles.
    @Test func sharedAdjust() throws {
        let file = try SharedRulesTests.fixture("starch_cases")
        for case let item as [String: Any] in try #require(file["egg_adjust"] as? [Any]) {
            let label = item["label"] as! String
            let t = item["targets"] as! [String: Double]
            let targets = MacroTotals(kcal: t["kcal"]!, proteinG: t["protein_g"]!, carbsG: t["carbs_g"]!, fatG: t["fat_g"]!)
            let meals = (item["meals"] as! [[String: Any]]).map { meal in
                let draft = MealDTO(
                    type: MealType(rawValue: meal["type"] as! String)!, name: "Repas",
                    ingredients: (meal["ingredients"] as! [[String: Any]]).map(RigidStarchTests.ingredient), steps: [], prepMinutes: 20,
                    costEur: 0, kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, prepSessionRef: nil
                )
                return resolver.resolve(draft, keepCodes: true).meal
            }
            let adjusted = PortionAdjuster.adjust(meals, to: targets, resolver: resolver)
            let eggs = adjusted.map { $0.ingredients.compactMap(WholeEgg.count).reduce(0, +) }
            #expect(eggs == (item["expected_eggs"] as! [Double]), "\(label)")
            for (before, after) in zip(meals, adjusted) {
                for (old, new) in zip(before.ingredients, after.ingredients) {
                    guard let count = WholeEgg.count(of: new), let previous = WholeEgg.count(of: old) else {
                        // Autres pièces (banane) : toujours fixes.
                        if old.measureUnit == .piece { #expect(new.quantity == old.quantity, "\(label) \(old.name)") }
                        continue
                    }
                    #expect(count >= 1 && count == count.rounded() && count <= (previous * 1.6).rounded(), "\(label)")
                }
                let sum = after.ingredients.reduce(MacroTotals.zero) {
                    $0 + (resolver.macrosPerGram(of: $1) ?? .zero) * ($1.grams ?? 0)
                }.rounded
                #expect(after.macros == sum, "\(label)")
            }
            #expect(Totals.needsRegeneration(Totals.planned(adjusted), targets: targets) == item["regenerate"] as! Bool, "\(label)")
            // Retour chiffré des protéines : œuf entier compté comme source dense.
            if let dense = item["dense_sources"] as? [String] {
                #expect(ProteinLoad.of(meals, resolver: resolver).dense.map(\.name).sorted() == dense, "\(label)")
            }
        }
    }
}
