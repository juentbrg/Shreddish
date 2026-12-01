import Foundation
import Testing
@testable import ShreddishCore

struct PromptBuilderTests {
    static let preferences = PromptPreferences(
        mealsPerDay: 4, maxPrepMinutes: 20, weeklyBudgetEur: 56, budgetTolerance: 0.1,
        allergies: ["arachide"], dislikedFoods: ["thon"], likedFoods: ["poulet"], equipment: ["micro-ondes"],
        batchCooking: false, ingredientAvailability: .everywhere
    )

    static func json(_ text: String) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: Data(text.utf8))
        return try #require(object as? [String: Any])
    }

    /// Toutes les clés d'un JSON, récursivement.
    static func allKeys(_ value: Any) -> Set<String> {
        if let dict = value as? [String: Any] {
            return dict.reduce(into: Set(dict.keys)) { $0.formUnion(allKeys($1.value)) }
        }
        if let array = value as? [Any] {
            return array.reduce(into: Set<String>()) { $0.formUnion(allKeys($1)) }
        }
        return []
    }

    @Test func weekInputMatchesContract() throws {
        let input = try Self.json(PromptBuilder.weekInput(targets: referenceTargets, goal: .cut, preferences: Self.preferences))
        #expect(input["task"] as? String == "week")
        #expect(input["goal"] as? String == "cut")
        let targets = try #require(input["targets"] as? [String: Any])
        #expect(targets["kcal"] as? Int == 2207)
        #expect(targets["protein_g"] as? Int == 160)
        let preferences = try #require(input["preferences"] as? [String: Any])
        #expect(preferences["meals_per_day"] as? Int == 4)
        #expect(preferences["weekly_budget_eur"] as? Double == 56)
        #expect(preferences["budget_tolerance"] as? Double == 0.1)
        #expect(preferences["allergies"] as? [String] == ["arachide"])
        #expect(preferences["disliked_foods"] as? [String] == ["thon"])
        #expect(preferences["ingredient_availability"] as? String == "everywhere")
        #expect(preferences["store"] == nil)
        // Spec 018 : prix et formats calculés par l'application, absents du prompt.
        #expect(input["reference_prices_eur_per_kg"] == nil)
        #expect(input["pack_sizes"] == nil)
        #expect(input["cost_limit_eur"] == nil)
        #expect(preferences["batch_cooking"] as? Bool == false)
        #expect(input["day_offset"] == nil)
    }

    @Test func noPersonalDataIsSent() throws {
        let texts = [
            PromptBuilder.weekInput(targets: referenceTargets, goal: .cut, preferences: Self.preferences),
            PromptBuilder.dayInput(
                targets: referenceTargets, goal: .cut, preferences: Self.preferences, dayOffset: 2, avoidMealNames: ["A"],
                costLimitEur: 9
            ),
            PromptBuilder.replaceMealInput(
                targets: referenceTargets, goal: .cut, preferences: Self.preferences, dayOffset: 2,
                existingDayMeals: [meal(.breakfast)], mealTypeToReplace: .lunch, avoidMealNames: ["A"], costLimitEur: 3
            ),
        ]
        let allowed: Set<String> = [
            "task", "day_count", "targets", "kcal", "protein_g", "carbs_g", "fat_g", "goal", "preferences",
            "meals_per_day", "max_prep_minutes", "weekly_budget_eur", "budget_tolerance", "allergies",
            "disliked_foods", "ingredient_availability", "cost_limit_eur", "liked_foods",
            "equipment", "batch_cooking", "day_offset", "existing_day_meals", "meal_type_to_replace",
            "remaining_targets", "avoid_meal_names", "type", "name", "owned_supplements", "training_time",
            "training_sessions_per_week", "previous_attempt_feedback", "reference_prices_eur_per_kg", "pack_sizes",
            "ingredients_to_use", "quantity", "unit", "recipes_to_include", "ingredients",
            "protein_g_per_serving", "serving_g", "kind", "kcal_per_serving", "carbs_g_per_serving",
            "fat_g_per_serving", "dose", "doses_per_day", "eating_window", "diets", "language", "flavor",
            "budget_guide", "minimum_eur", "protein_ceiling_eur_per_100g_protein", "proteins", "eur_per_100g_protein", "lean",
            "budget_level", "cheap", "pricey", "variety", "main_protein_max_meals",
        ]
        for text in texts {
            let keys = Self.allKeys(try JSONSerialization.jsonObject(with: Data(text.utf8)))
            #expect(keys.isSubset(of: allowed), "Clés non autorisées : \(keys.subtracting(allowed))")
            for forbidden in ["age", "weight", "weight_kg", "sex", "height", "height_cm", "bmr", "tdee"] {
                #expect(!keys.contains(forbidden))
            }
        }
    }

    @Test func dayInputCarriesOffsetAndAvoidList() throws {
        let input = try Self.json(PromptBuilder.dayInput(
            targets: referenceTargets, goal: .cut, preferences: Self.preferences, dayOffset: 3,
            avoidMealNames: ["Poulet riz"], costLimitEur: 9.5
        ))
        #expect(input["task"] as? String == "day")
        #expect(input["cost_limit_eur"] as? Double == 9.5)
        #expect(input["day_offset"] as? Int == 3)
        #expect(input["avoid_meal_names"] as? [String] == ["Poulet riz"])
    }

    @Test func replaceMealComputesRemainingTargets() throws {
        let breakfast = meal(.breakfast, kcal: 500, protein: 30, carbs: 60, fat: 15)
        let snack = meal(.snack, kcal: 350, protein: 30, carbs: 35, fat: 9)
        let input = try Self.json(PromptBuilder.replaceMealInput(
            targets: referenceTargets, goal: .cut, preferences: Self.preferences, dayOffset: 2,
            existingDayMeals: [breakfast, snack], mealTypeToReplace: .lunch, avoidMealNames: [], costLimitEur: 3
        ))
        #expect(input["task"] as? String == "replace_meal")
        #expect(input["meal_type_to_replace"] as? String == "lunch")
        let remaining = try #require(input["remaining_targets"] as? [String: Any])
        #expect(remaining["kcal"] as? Int == 1357)     // 2207 − 850
        #expect(remaining["protein_g"] as? Int == 100) // 160 − 60
        #expect(remaining["fat_g"] as? Int == 40)      // 64 − 24
        let existing = try #require(input["existing_day_meals"] as? [[String: Any]])
        #expect(existing.count == 2)
    }

    @Test func remainingTargetsNeverNegative() throws {
        let huge = meal(.breakfast, kcal: 3000, protein: 300, carbs: 300, fat: 100)
        let input = try Self.json(PromptBuilder.replaceMealInput(
            targets: referenceTargets, goal: .cut, preferences: Self.preferences, dayOffset: 0,
            existingDayMeals: [huge], mealTypeToReplace: .dinner, avoidMealNames: [], costLimitEur: 3
        ))
        let remaining = try #require(input["remaining_targets"] as? [String: Any])
        #expect(remaining["kcal"] as? Int == 0)
    }

    @Test func systemInstructionsStateHardRules() {
        let text = PromptBuilder.systemInstructions()
        #expect(text.contains("disliked_foods"))
        #expect(text.contains("max_prep_minutes"))
        #expect(text.contains("infeasible"))
        #expect(text.contains("allergies"))
        #expect(text.contains("weekly_budget_eur"))
        #expect(text.contains("cost_limit_eur"))
        #expect(text.contains("ingredient_availability"))
        #expect(!text.contains("unit_price_eur"))
        #expect(!text.contains("cost_eur"))
        #expect(text.contains("ingredients_to_use"))
        #expect(text.contains("recipes_to_include"))
        #expect(text.contains("français"))
    }

    @Test func supplementDetailsReachThePromptByKind() throws {
        let preferences = Preferences()
        preferences.supplementList = ["Whey", "Créatine"]
        preferences.setSupplementInfo(
            SupplementInfo(servingG: 30, kcalPerServing: 118, proteinPerServingG: 24, carbsPerServingG: 2, fatPerServingG: 1.5),
            for: "whey"
        )
        preferences.setSupplementInfo(SupplementInfo(doseAmount: 5, doseUnit: .g, dosesPerDay: 1), for: "Créatine")
        let text = PromptBuilder.weekInput(targets: referenceTargets, goal: .cut, preferences: preferences.promptPreferences)
        #expect(text.contains(
            "{\"carbs_g_per_serving\":2,\"fat_g_per_serving\":1.5,\"kcal_per_serving\":118,\"kind\":\"macro\","
                + "\"name\":\"Whey\",\"protein_g_per_serving\":24,\"serving_g\":30}"
        ))
        #expect(text.contains("{\"dose\":\"5 g\",\"doses_per_day\":1,\"kind\":\"dose\",\"name\":\"Créatine\"}"))
        preferences.setSupplementInfo(SupplementInfo(), for: "Whey")
        preferences.setSupplementInfo(SupplementInfo(), for: "Créatine")
        #expect(preferences.supplementInfoData == nil)
    }

    @Test func supplementFlavorReachesWeekAndRecipe() {
        let preferences = Preferences()
        preferences.supplementList = ["Whey", "Créatine"]
        preferences.setSupplementInfo(SupplementInfo(servingG: 30, flavor: "chocolat "), for: "Whey")
        let prompt = preferences.promptPreferences
        #expect(PromptBuilder.weekInput(targets: referenceTargets, goal: .cut, preferences: prompt)
            .contains("\"flavor\":\"chocolat\""))
        let meal = MealDTO(
            type: .snack, name: "Shake", ingredients: [
                IngredientDTO(name: "Whey protéine", quantity: 30, unit: "g", aisle: .autre, costEur: 0, unitPriceEur: 0),
                IngredientDTO(name: "Lait", quantity: 250, unit: "ml", aisle: .cremerie, costEur: 0.3, unitPriceEur: 1),
            ], steps: [], prepMinutes: 2, costEur: 0.3, kcal: 230, proteinG: 30, carbsG: 14, fatG: 4, prepSessionRef: nil
        )
        let recipe = PromptBuilder.recipeInput(meal: meal, supplementDoses: [], preferences: prompt)
        #expect(recipe.contains("\"flavor\":\"chocolat\""))
        #expect(recipe.components(separatedBy: "flavor").count == 2)
    }

    @Test(arguments: [
        ("Whey", SupplementKind.macro), ("Isolat de whey", .macro), ("Caséine", .macro), ("Gainer", .macro),
        ("Barres protéinées", .macro), ("Créatine", .dose), ("Vitamine D", .dose), ("Oméga-3", .dose),
    ])
    func supplementKindIsInferred(name: String, kind: SupplementKind) {
        #expect(SupplementKind.infer(from: name) == kind)
    }
}

extension PromptBuilderTests {
    @Test func pantryReachesThePrompt() throws {
        let pantry = [IngredientDTO(name: "Pois chiches égouttés", quantity: 150, unit: "g", aisle: .epicerie, costEur: 0)]
        let text = PromptBuilder.weekInput(targets: referenceTargets, goal: .cut, preferences: Self.preferences, pantry: pantry)
        let input = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let items = try #require(input["ingredients_to_use"] as? [[String: Any]])
        #expect(items.first?["name"] as? String == "Pois chiches égouttés")
        #expect(items.first?["quantity"] as? Double == 150)
        let empty = PromptBuilder.weekInput(targets: referenceTargets, goal: .cut, preferences: Self.preferences)
        #expect(!empty.contains("ingredients_to_use"))
    }
}

extension PromptBuilderTests {
    @Test func savedRecipesReachThePromptWithoutSteps() throws {
        var recipe = meal(.dinner)
        recipe.name = "Curry de pois chiches"
        recipe.steps = ["Faire revenir l'oignon."]
        let text = PromptBuilder.weekInput(targets: referenceTargets, goal: .cut, preferences: Self.preferences, recipes: [recipe])
        let input = try Self.json(text)
        let items = try #require(input["recipes_to_include"] as? [[String: Any]])
        #expect(items.first?["name"] as? String == "Curry de pois chiches")
        #expect(items.first?["type"] as? String == "dinner")
        #expect(items.first?["ingredients"] is [[String: Any]])
        #expect(!text.contains("Faire revenir"))
        let keys = Self.allKeys(try JSONSerialization.jsonObject(with: Data(text.utf8)))
        for forbidden in ["age", "weight", "sex", "height", "steps"] { #expect(!keys.contains(forbidden)) }
    }
}

/// Plats lus au fil de la réponse (spec 017, FR-1717).
struct LiveMealsTests {
    @Test func completeMealsAreReadFromPartialJSON() {
        let partial = #"{"days":[{"day_offset":0,"meals":[{"type":"lunch","name":"Poulet \"maison\" riz","ingredients":[{"name":"Riz"#
            + #"}]},{"type":"dinner","name":"Dahl"#
        #expect(LiveMeals.names(in: partial) == [#"Poulet "maison" riz"#])
    }

    @Test func keyOrderDoesNotMatter() {
        let partial = #"{"days":[{"meals":[{"cost_eur":1,"ingredients":[{"name":"Riz"}],"name":"Poulet riz","type":"lunch"},"#
            + #"{"carbs_g":3,"name":"Skyr"#
        #expect(LiveMeals.names(in: partial) == ["Poulet riz"])
    }

    @Test func mealsCarryTheirDayTypeAndKcal() {
        let partial = #"{"prep_sessions":[],"days":[{"day_offset":0,"meals":["#
            + #"{"type":"breakfast","kcal":495,"name":"Porridge","time":"08:00"},"#
            + #"{"name":"Poulet riz","ingredients":[{"name":"Riz","quantity":80}],"kcal":653.5,"type":"lunch"}]},"#
            + #"{"day_offset":1,"meals":[{"type":"dinner","name":"Dahl","kcal":4"#
        let meals = LiveMeals.meals(in: partial)
        #expect(meals == [
            LiveMeal(day: 0, type: .breakfast, name: "Porridge", kcal: 495, time: "08:00"),
            LiveMeal(day: 0, type: .lunch, name: "Poulet riz", kcal: 653.5),
            LiveMeal(day: 1, type: .dinner, name: "Dahl", kcal: nil),
        ])
    }

    @Test func incrementalReaderMatchesFullParse() throws {
        let text = try #require(String(data: try Fixture.data("valid_week"), encoding: .utf8)) + " "
        let reader = LiveMeals.Reader()
        var cut = text.startIndex
        var last: [LiveMeal] = []
        while cut < text.endIndex {
            cut = text.index(cut, offsetBy: 37, limitedBy: text.endIndex) ?? text.endIndex
            last = reader.read(String(text[..<cut]))
        }
        #expect(last == LiveMeals.meals(in: text))
        #expect(last.count == (try Fixture.week()).days.flatMap(\.meals).count)
    }

    @Test func fullFixtureWeekIsRead() throws {
        let text = try #require(String(data: try Fixture.data("valid_week"), encoding: .utf8))
        let meals = LiveMeals.meals(in: text)
        let week = try Fixture.week()
        #expect(meals.map(\.name) == week.days.flatMap { $0.meals.map(\.name) })
        #expect(meals.map(\.kcal) == week.days.flatMap { $0.meals.map { Optional($0.kcal) } })
        #expect(Set(meals.map(\.day)).count == week.days.count)
    }
}
