// Lecture des fichiers de référence JSON : formes connues, conversions forcées voulues (échec = test rouge).
// swiftlint:disable force_cast
import Foundation
import Testing
@testable import ShreddishCore

/// Spec 027 (FR-2703, FR-2707 à FR-2709) : repères de budget et choix des repas à remplacer, rejoués sur Android.
struct SharedBudgetGoldenTests {
    static func meal(_ o: [String: Any]) -> MealDTO {
        MealDTO(
            type: MealType(rawValue: o["type"] as! String)!, name: o["name"] as! String,
            ingredients: (o["ingredients"] as! [[String: Any]]).map(SharedShoppingGoldenTests.ingredient), steps: [],
            prepMinutes: o["prep_minutes"] as! Int, costEur: (o["cost_eur"] as! NSNumber).doubleValue,
            kcal: (o["kcal"] as! NSNumber).doubleValue, proteinG: (o["protein_g"] as! NSNumber).doubleValue,
            carbsG: (o["carbs_g"] as! NSNumber).doubleValue, fatG: (o["fat_g"] as! NSNumber).doubleValue, prepSessionRef: nil,
            time: o["time"] as? String
        )
    }

    @Test func budget() throws {
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: SharedGoldenTests.root.appending(path: "pipeline.json"))) as! [String: Any]
        let pipeline = file["days"] as! [[String: Any]]
        var guides: [[String: Any]] = []
        let targetSets = [
            MacroTotals(kcal: 2222, proteinG: 174, carbsG: 222, fatG: 69), MacroTotals(kcal: 1650, proteinG: 120, carbsG: 170, fatG: 55),
            MacroTotals(kcal: 3100, proteinG: 190, carbsG: 380, fatG: 90),
        ]
        struct Filter {
            var excluded: [String] = [], allergies: [String] = [], diets: [Diet] = [], accepted: [String] = []
        }
        let filters = [
            Filter(), Filter(excluded: ["lentilles", "thon"], accepted: ["gluten ble", "poulet filet", "soja texture"]),
            Filter(allergies: ["Lait (lait, fromage, etc.)"]), Filter(diets: [.vegetarian]),
        ]
        for (t, targets) in targetSets.enumerated() {
            for (f, filter) in filters.enumerated() where (t + f) % 2 == 0 || f == 0 {
                let guide = BudgetGuide.make(
                    targets: targets, excluded: filter.excluded, allergies: filter.allergies, diets: filter.diets,
                    accepted: Set(filter.accepted)
                )
                guides.append([
                    "targets": [targets.kcal, targets.proteinG, targets.carbsG, targets.fatG],
                    "excluded": filter.excluded, "allergies": filter.allergies, "diets": filter.diets.map(\.rawValue),
                    "accepted": filter.accepted, "cheap": guide.cheap, "pricey": guide.pricey,
                    "levels": [30.0, 55, 80, 150].map { guide.level(dailyBudgetEur: $0 / 7)?.rawValue ?? "" },
                    "proteins": guide.proteins.map { [$0.name, $0.eurPer100gProtein, $0.proteinG, $0.lean] as [Any] },
                    "floor_per_day_eur": guide.floorPerDayEur,
                    "minimum": [guide.minimumEur(days: 7), guide.minimumEur(days: 3, portions: 1.75, basis: .eaten)],
                    "ceilings": [30.0, 55, 80, 150].map { guide.proteinCeiling(dailyBudgetEur: $0 / 7) },
                ])
            }
        }
        var reductions: [[String: Any]] = []
        for start in stride(from: 0, to: pipeline.count, by: 7) {
            let days = pipeline[start..<min(start + 7, pipeline.count)].enumerated().map { offset, day in
                DayPlanDTO(dayOffset: offset, meals: (day["adjusted"] as! [[String: Any]]).map(Self.meal))
            }
            let total = ShoppingListBuilder.summary(ShoppingListBuilder.build(
                from: days.flatMap { $0.meals.flatMap(\.ingredients) }, accepted: []
            )).checkoutEur
            for (k, share) in [0.1, 0.35, 0.7].enumerated() {
                let locked: Set<String> = k == 1 ? ["0-0", "1-1"] : []
                let recipes: Set<String> = k == 2 ? Set(days.first?.meals.prefix(1).map(\.name) ?? []) : []
                let targets = BudgetReduction.targets(days, excess: total * share, locked: locked, recipeNames: recipes)
                reductions.append([
                    "days": days.map(SharedValidatorGoldenTests.dayJSON), "excess": total * share,
                    "locked": locked.sorted(), "recipes": recipes.sorted(),
                    "targets": targets.map { ["offset": $0.offset, "index": $0.index, "cost": $0.cost, "line": $0.line, "drop": $0.drop] },
                ])
            }
        }
        // Protéines adaptées au budget (FR-2717) : g/kg retenu pour des profils, plafonds et astuces.
        var proteins: [[String: Any]] = []
        let profiles = [
            ProfileInput(sex: .male, age: 30, heightCm: 188, weightKg: 86.8, activity: .moderate, goal: .cut),
            ProfileInput(sex: .female, age: 27, heightCm: 165, weightKg: 60, activity: .light, goal: .bulk),
        ]
        for (p, input) in profiles.enumerated() {
            for ceiling in [30.0, 50, 56, 60, 64, 70, 90] {
                for accepted in [[], ["poulet filet"], ["gluten ble", "poulet filet"]] {
                    let budget = BudgetProtein.Budget(weeklyCeilingEur: ceiling, accepted: Set(accepted))
                    proteins.append([
                        "profile": p, "ceiling": ceiling, "accepted": accepted,
                        "per_kg": BudgetProtein.perKg(for: input, budget: budget) ?? 0,
                    ])
                }
            }
        }
        try SharedGoldenTests.check("budget", [
            "about": "BudgetGuide, BudgetReduction, BudgetProtein (Swift).", "guides": guides, "reductions": reductions,
            "proteins": proteins,
        ])
    }
}
