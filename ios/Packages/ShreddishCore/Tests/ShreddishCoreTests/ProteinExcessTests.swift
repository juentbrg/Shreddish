// Lecture du fichier de cas partagés JSON : formes connues, conversions forcées voulues (échec = test rouge).
// swiftlint:disable force_cast
import Foundation
import Testing
@testable import ShreddishCore

/// Jour aux protéines en trop (spec 033, notes du 2026-12-16) : régénéré au-delà de 120 % de la cible, retour chiffré
/// et rappel de la variété. Cas partagés avec Android (`shared/fixtures/protein_excess_cases.json`).
struct ProteinExcessTests {
    static func totals(_ item: Any?) -> MacroTotals {
        let item = item as! [String: Any]
        return MacroTotals(
            kcal: item["kcal"] as! Double, proteinG: item["protein_g"] as! Double, carbsG: item["carbs_g"] as! Double,
            fatG: item["fat_g"] as! Double
        )
    }

    static func meals(_ items: Any?) -> [MealDTO] {
        (items as! [[String: Any]]).enumerated().map { index, item in
            let ingredients = (item["ingredients"] as! [[String: Any]]).map { line in
                IngredientDTO(
                    name: line["name"] as! String, quantity: line["quantity"] as! Double, unit: line["unit"] as! String,
                    aisle: .autre, costEur: 0, pieceG: line["piece_g"] as? Double, foodCode: line["food_code"] as? Int
                )
            }
            return MealDTO(
                type: MealType(rawValue: item["type"] as! String)!, name: "Repas \(index)", ingredients: ingredients, steps: [],
                prepMinutes: 10, costEur: 0, kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, prepSessionRef: nil
            )
        }
    }

    @Test func sharedRegenerationThreshold() throws {
        let file = try SharedRulesTests.fixture("protein_excess_cases")
        let targets = Self.totals(file["targets"])
        for case let item as [String: Any] in try #require(file["regeneration"] as? [Any]) {
            #expect(Totals.needsRegeneration(Self.totals(item["totals"]), targets: targets) == item["expected"] as! Bool,
                    "\(item["label"]!)")
        }
    }

    @Test func sharedProteinLoadAndFeedback() throws {
        let file = try SharedRulesTests.fixture("protein_excess_cases")
        let targets = Self.totals(file["targets"])
        let day = try #require(file["day"] as? [String: Any])
        let resolver = SupplementDoseTests.resolver(file)
        let load = ProteinLoad.of(Self.meals(day["meals"]), resolver: resolver)
        let expected = try #require(day["expected_load"] as? [String: Any])
        #expect(Int(load.starchProteinG.rounded()) == expected["starch_protein_g"] as! Int)
        let dense = load.dense.map { ["name": $0.name, "meals": $0.meals, "protein_g": Int($0.proteinG.rounded())] as [String: Any] }
        #expect(dense.map { $0["name"] as! String } == (expected["dense"] as! [[String: Any]]).map { $0["name"] as! String })
        #expect(dense.map { $0["meals"] as! Int } == (expected["dense"] as! [[String: Any]]).map { $0["meals"] as! Int })
        #expect(dense.map { $0["protein_g"] as! Int } == (expected["dense"] as! [[String: Any]]).map { $0["protein_g"] as! Int })
        #expect(load.proteinRichStarches == expected["protein_rich_starches"] as! [String])
        let feedback = PromptBuilder.proteinExcessFeedback(load, totals: Self.totals(day["totals"]), targets: targets)
        #expect(feedback == day["expected_feedback"] as? String)
        let inTarget = try #require(file["day_in_target"] as? [String: Any])
        #expect(PromptBuilder.proteinExcessFeedback(load, totals: Self.totals(inTarget["totals"]), targets: targets) == nil)
    }

    @Test func sharedDayVariety() throws {
        let file = try SharedRulesTests.fixture("protein_excess_cases")
        let item = try #require(file["variety"] as? [String: Any])
        let days = (item["days"] as! [[String: Any]]).map {
            DayPlanDTO(dayOffset: $0["day_offset"] as! Int, meals: Self.meals($0["meals"]))
        }
        let variety = try #require(Variety(rawValue: item["variety"] as! String))
        let feedback = PromptBuilder.dayVarietyFeedback(days, dayOffset: item["day_offset"] as! Int, variety: variety)
        #expect(feedback == item["expected"] as? String)
        // Variété « routine » : rien au maximum sur les autres jours, pas de rappel.
        #expect(PromptBuilder.dayVarietyFeedback(days, dayOffset: 6, variety: .routine) == nil)
    }
}
