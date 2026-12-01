import Foundation
import Testing
@testable import ShreddishCore

/// Spec 027, FR-2718 et FR-2719 : achats malins appliqués d'office seulement sous le minimum, recettes au nom et au
/// prix du produit acheté, variété.
struct PlanHacksTests {
    static func pork(_ grams: Double, code: Int = 28204) -> IngredientDTO {
        IngredientDTO(name: "Filet mignon de porc", quantity: grams, unit: "g", aisle: .viandePoisson, costEur: 0, foodCode: code)
    }

    static func meal(_ ingredients: [IngredientDTO], type: MealType = .lunch) -> MealDTO {
        MealDTO(
            type: type, name: "Porc et riz", ingredients: ingredients, steps: [], prepMinutes: 20, costEur: 0,
            kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, prepSessionRef: nil
        )
    }

    @Test func acceptedCutAppliesOnlyUnderTheMinimum() {
        let choices = ["porc filet mignon": true, "poulet filet": false, "gluten ble": true]
        #expect(PlanHacks.atGeneration(choices: choices, tight: false).isEmpty)
        let under = PlanHacks.atGeneration(choices: choices, tight: true)
        #expect(under == ["porc filet mignon": .applied, "poulet filet": .declined])
        // Seitan accepté : toujours dans les repères ; rôti seulement appliqué.
        #expect(PlanHacks.guideAccepted(choices: choices, uses: [:]) == ["gluten ble"])
        #expect(PlanHacks.guideAccepted(choices: choices, uses: under) == ["gluten ble", "porc filet mignon"])
    }

    @Test func tightMeansUnderTheMinimumWithAMargin() {
        #expect(PlanHacks.isTight(ceilingEur: 60.5, minimumEur: 55))
        #expect(!PlanHacks.isTight(ceilingEur: 70, minimumEur: 55))
    }

    @Test func usesAreStoredPerPlan() throws {
        let defaults = try #require(UserDefaults(suiteName: "PlanHacksTests"))
        defaults.removePersistentDomain(forName: "PlanHacksTests")
        let first = UUID(), second = UUID()
        PlanHacks.store(["porc filet mignon": .applied], planId: first, in: defaults)
        PlanHacks.set(.accepted, for: "poulet filet", planId: second, in: defaults)
        PlanHacks.set(.declined, for: "porc filet mignon", planId: second, in: defaults)
        #expect(PlanHacks.accepted(planId: first, in: defaults) == ["porc filet mignon"])
        #expect(PlanHacks.accepted(planId: second, in: defaults) == ["poulet filet"])
        #expect(PlanHacks.accepted(planId: nil, in: defaults).isEmpty)
    }

    @Test func appliedHackNamesAndPricesWhatIsBought() throws {
        let swap = try #require(PriceCatalog.shared.smartBuy(productId: "porc filet mignon"))
        var original = Self.meal([Self.pork(200)])
        AIOutputValidator.applyUnitPrices(&original)
        let meal = BudgetHack.applied(to: Self.meal([NutritionResolver(cache: InMemoryFoodMatchCache()).priced(Self.pork(200))]),
                                      hacks: ["porc filet mignon"])
        let line = try #require(meal.ingredients.first)
        #expect(line.name == "Rôti de porc dégraissé")
        #expect(line.foodCode == 28204)
        #expect(abs(line.costEur - 0.2 * swap.perKg) < 0.02)
        #expect(meal.costEur == line.costEur)
        // Courses : rôti acheté sous l'identifiant d'origine, quantité de la part gardée, même prix que le repas.
        let shopping = try #require(ShoppingListBuilder.build(from: meal.ingredients, accepted: ["porc filet mignon"]).first)
        #expect(shopping.name == swap.product.label)
        #expect(abs(shopping.totalQuantity - 200 / swap.yield) < 1)
        // Sans astuce : repas inchangé.
        #expect(BudgetHack.applied(to: original, hacks: []) == original)
    }

    @Test func equivalentNamedByTheAIIsRoutedToTheSmartBuy() throws {
        // « Rôti de porc » rapproché d'un code du rôti : rattaché au filet mignon pour passer par l'achat malin.
        let roast = IngredientDTO(name: "Rôti de porc", quantity: 150, unit: "g", aisle: .viandePoisson, costEur: 0, foodCode: 28009)
        let line = try #require(BudgetHack.applied(to: Self.meal([roast]), hacks: ["porc filet mignon"]).ingredients.first)
        #expect(line.name == "Rôti de porc dégraissé")
        #expect(PriceCatalog.shared.purchase(for: line)?.product.id == "porc filet mignon")
    }

    @Test func varietySetsRepeatsProteinCapAndFloorSources() {
        #expect(Variety.routine.maxRepeats > Variety.balanced.maxRepeats)
        #expect(Variety.balanced.maxRepeats > Variety.varied.maxRepeats)
        #expect(Variety.routine.proteinCap(mainMeals: 14) == 7)
        #expect(Variety.balanced.proteinCap(mainMeals: 14) == 5)
        #expect(Variety.varied.proteinCap(mainMeals: 14) == 4)
        let targets = MacroTotals(kcal: 2200, proteinG: 170, carbsG: 220, fatG: 70)
        let routine = BudgetGuide.make(targets: targets, variety: .routine).floorPerDayEur
        let balanced = BudgetGuide.make(targets: targets).floorPerDayEur
        let varied = BudgetGuide.make(targets: targets, variety: .varied).floorPerDayEur
        #expect(routine <= balanced && balanced <= varied)
    }

    @Test func sameProteinEveryMainMealIsReplacedBeyondTheCap() {
        // 7 féculents différents, porc à chaque déjeuner et dîner : chaque composition 2 fois, porc 14 fois.
        let starches = [9119, 4008, 9810, 9610, 20585, 20501, 9340].map {
            IngredientDTO(name: "Féculent", quantity: 80, unit: "g", aisle: .epicerie, costEur: 0, foodCode: $0)
        }
        let days = (0..<7).map { offset in
            DayPlanDTO(dayOffset: offset, meals: [
                Self.meal([Self.pork(190), starches[offset]], type: .lunch),
                Self.meal([Self.pork(190, code: 28009), starches[(offset + 1) % 7]], type: .dinner),
            ])
        }
        #expect(VarietyCheck.mainProtein(days[0].meals[0]) == "porc")
        func repeats(_ variety: Variety) -> (dishes: Int, protein: Int) {
            let all = VarietyCheck.repeatedMeals(days, variety: variety)
            return (all.filter { $0.protein == nil }.count, all.filter { $0.protein == "porc" }.count)
        }
        #expect(repeats(.routine) == (0, 14 - 7))
        #expect(repeats(.balanced) == (0, 14 - 5))
        // Varié : seconde occurrence de chaque composition, puis porc au-delà de 4 parmi les 7 restants.
        #expect(repeats(.varied) == (7, 3))
    }

    @Test func varietyFeedbackNamesFullProteinsAndRemainingOptions() throws {
        let rice = IngredientDTO(name: "Riz basmati cru", quantity: 80, unit: "g", aisle: .epicerie, costEur: 0, foodCode: 9119)
        let days = (0..<7).map { offset in
            DayPlanDTO(dayOffset: offset, meals: [
                Self.meal([Self.pork(190), rice], type: .lunch), Self.meal([Self.pork(190, code: 28009), rice], type: .dinner),
            ])
        }
        let repeated = try #require(VarietyCheck.repeatedMeals(days, variety: .balanced).first)
        let guide = BudgetGuide.make(targets: MacroTotals(kcal: 2200, proteinG: 170, carbsG: 220, fatG: 70))
        let text = PromptBuilder.varietyFeedback(repeated, days: days, variety: .balanced, guide: guide)
        #expect(text.contains("Déjà au maximum, à éviter : porc."))
        #expect(text.contains("Prends plutôt : "))
        #expect(!text.contains("porc (encore"))
        #expect(VarietyCheck.proteinCounts(days) == ["porc": 14])
    }

    @Test func autoVarietyFollowsTheBudget() {
        let man = BudgetProteinTests.man
        #expect(BudgetProtein.adaptedVariety(for: man, budget: .init(weeklyCeilingEur: 50)) == .routine)
        #expect(BudgetProtein.adaptedVariety(for: man, budget: .init(weeklyCeilingEur: 95)) == .balanced)
        #expect(BudgetProtein.adaptedVariety(for: man, budget: .init(weeklyCeilingEur: 200)) == .varied)
        // Choix manuel gardé ; automatique : adaptée.
        #expect(BudgetProtein.variety(for: man, budget: .init(weeklyCeilingEur: 50, variety: .varied)) == .varied)
        #expect(BudgetProtein.variety(for: man, budget: .init(weeklyCeilingEur: 50, variety: .varied, autoVariety: true)) == .routine)
        #expect(Variety.adapted(budgetToMinimum: 1.0) == .routine && Variety.adapted(budgetToMinimum: 2) == .varied)
    }

    @Test func cannedFishIsCappedAtTwoMainMeals() {
        let tuna = IngredientDTO(name: "Thon au naturel", quantity: 140, unit: "g", aisle: .epicerie, costEur: 0, foodCode: 26039)
        let starches = [9119, 4008, 9810].map {
            IngredientDTO(name: "Féculent", quantity: 80, unit: "g", aisle: .epicerie, costEur: 0, foodCode: $0)
        }
        let days = (0..<3).map { DayPlanDTO(dayOffset: $0, meals: [Self.meal([tuna, starches[$0]], type: .lunch)]) }
        #expect(VarietyCheck.mainProtein(days[0].meals[0]) == "thon")
        #expect(VarietyCheck.repeatedMeals(days, variety: .routine).map(\.protein) == ["thon"])
        #expect(VarietyCheck.healthRepeats(days, variety: .routine) == 1)
    }
}
