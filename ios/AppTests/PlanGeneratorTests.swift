import Foundation
import ShreddishCore
import SwiftData
import Testing
@testable import Shreddish

/// Réponses du stub UI tests selon la tâche de la requête, tâches comptées.
final class TaskCountingTransport: AITransport, @unchecked Sendable {
    private let lock = NSLock()
    private var counts: [String: Int] = [:]
    private let stub = UITestAITransport()

    var tasks: [String: Int] { lock.withLock { counts } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any]
        let input = (body?["input"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any]
        lock.withLock { counts[input?["task"] as? String ?? "?", default: 0] += 1 }
        return try await stub.send(request)
    }
}

/// Transport scripté : réponses jouées dans l'ordre, requêtes enregistrées.
final class ScriptedTransport: AITransport, @unchecked Sendable {
    enum Step {
        case output(String)
        case status(Int)
        case failure(URLError.Code)
        /// Réponse au jour demandé (`day_offset` de la requête) : requêtes parallèles servies sans dépendre de leur ordre.
        case dayOutput(@Sendable (Int) throws -> String)
        /// Réponse construite depuis l'entrée de la requête (repas à remplacer, requêtes parallèles).
        case inputOutput(@Sendable ([String: Any]) throws -> String)
    }

    private let lock = NSLock()
    private var steps: [Step]
    private(set) var requests: [URLRequest] = []

    init(_ steps: [Step]) {
        self.steps = steps
    }

    var requestCount: Int { lock.withLock { requests.count } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let step: Step = lock.withLock {
            requests.append(request)
            return steps.isEmpty ? .status(500) : steps.removeFirst()
        }
        let url = request.url ?? AIConfig.baseURL
        var resolved = step
        if case let .dayOutput(text) = step {
            resolved = .output(try text(Self.dayOffset(of: request)))
        }
        if case let .inputOutput(text) = step {
            resolved = .output(try text(Self.input(of: request)))
        }
        switch resolved {
        case .dayOutput, .inputOutput:
            throw URLError(.badServerResponse)
        case let .output(text):
            let envelope: [String: Any] = [
                "status": "completed",
                "output": [["type": "message", "content": [["type": "output_text", "text": text]]]],
            ]
            let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (try JSONSerialization.data(withJSONObject: envelope), response)
        case let .status(code):
            return (Data("{}".utf8), HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)!)
        case let .failure(code):
            throw URLError(code)
        }
    }

    static func dayOffset(of request: URLRequest) -> Int {
        input(of: request)["day_offset"] as? Int ?? 0
    }

    static func input(of request: URLRequest) -> [String: Any] {
        let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any]
        let input = (body?["input"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any]
        return input ?? [:]
    }
}

@MainActor
struct PlanGeneratorTests {
    let container: ModelContainer
    let context: ModelContext
    let profile: Profile
    let preferences: Preferences
    let clock = FixedClock(day: LocalDay(year: 2026, month: 11, day: 11), hour: 9)

    init() throws {
        container = try ShreddishStore.makeContainer(inMemory: true)
        context = container.mainContext
        let birth = clock.calendar.date(byAdding: .year, value: -30, to: clock.now)!
        profile = Profile(sex: .male, birthDate: birth, heightCm: 180, weightKg: 80, activity: .moderate, goal: .cut)
        preferences = Preferences()
        // Budget large : la semaine simulée reste sous le plafond, sauf dans les tests de budget (spec 018).
        preferences.weeklyBudgetEUR = 300
        // Variété équilibrée comme Android : en automatique, ce budget large donnerait « varié », que la semaine
        // simulée (3 protéines) ne tient pas, et chaque repas répété serait repris (FR-2720).
        Variety.store(.balanced)
        context.insert(profile)
        context.insert(preferences)
    }

    /// Réponse valide construite comme le stub UI tests, pour la cible du profil.
    func weekText() throws -> String {
        let targets = try #require(profile.targets(clock: clock))
        return try UITestAITransport.response(for: [
            "task": "week",
            "targets": ["kcal": targets.targetKcal, "protein_g": targets.proteinG, "carbs_g": targets.carbsG, "fat_g": targets.fatG],
            "preferences": ["meals_per_day": 4],
        ])
    }

    func dayText(_ offset: Int) throws -> String {
        let targets = try #require(profile.targets(clock: clock))
        return try UITestAITransport.response(for: [
            "task": "day", "day_offset": offset,
            "targets": ["kcal": targets.targetKcal, "protein_g": targets.proteinG, "carbs_g": targets.carbsG, "fat_g": targets.fatG],
            "preferences": ["meals_per_day": 4],
        ])
    }

    /// Prix France (facteur 1) quelle que soit la région du simulateur.
    func generator(_ transport: ScriptedTransport, key: String? = "sk-test", priceFactor: Double = 1) -> PlanGenerator {
        let generator = PlanGenerator(client: OpenAIClient(transport: transport), access: KeyAccess(keyStore: InMemoryKeyStore(key: key)), clock: clock)
        generator.priceFactor = { priceFactor }
        return generator
    }

    @Test func weekIsSavedFromToday() async throws {
        let transport = ScriptedTransport([.output(try weekText())])
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        let plan = try #require(PlanStore.currentPlan(in: context))
        #expect(plan.startDay == clock.today)
        #expect(plan.sortedDays.count == 7)
        #expect(plan.sortedDays.allSatisfy { $0.meals.count == 4 })
        #expect(!plan.shoppingItems.isEmpty)
        #expect(transport.requestCount == 1)
    }

    @Test func requestCarriesKeyAndStrictSchema() async throws {
        let transport = ScriptedTransport([.output(try weekText())])
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        let request = try #require(transport.requests.first)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")
        let body = try #require(try JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
        let format = try #require((body["text"] as? [String: Any])?["format"] as? [String: Any])
        #expect(format["strict"] as? Bool == true)
        #expect(format["name"] as? String == "WeekPlanResponse")
        #expect(body["store"] as? Bool == false)
        let input = try #require(body["input"] as? String)
        #expect(!input.contains("weight"))
        #expect(!input.contains("\"age\""))
    }

    @Test func invalidOutputIsRetriedOnce() async throws {
        let transport = ScriptedTransport([.output("{\"pas\":\"valide\"}"), .output(try weekText())])
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        #expect(transport.requestCount == 2)
        #expect(PlanStore.currentPlan(in: context) != nil)
    }

    @Test func timeoutFallsBackToSevenDayRequests() async throws {
        let days = try (0...6).map { Step.output(try dayText($0)) }
        // Les requêtes jour partent en parallèle : toutes reçoivent une réponse jour valide quel que soit
        // l'ordre ; on vérifie seulement la reconstitution des 7 jours.
        let transport = ScriptedTransport([.failure(.timedOut), .failure(.timedOut)] + days)
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        let plan = try #require(PlanStore.currentPlan(in: context))
        #expect(plan.sortedDays.count == 7)
        #expect(transport.requestCount == 9)
    }

    /// Spec 008 : semaine refusée (réponse jugée trop longue) → repli jour par jour.
    @Test func weekRefusalFallsBackToSevenDayRequests() async throws {
        let refusal = #"{"infeasible":"Format de réponse trop long pour 7 jours.","prep_sessions":[],"days":[]}"#
        let days = try (0...6).map { Step.output(try dayText($0)) }
        let transport = ScriptedTransport([.output(refusal)] + days)
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        let plan = try #require(PlanStore.currentPlan(in: context))
        #expect(plan.sortedDays.count == 7)
        #expect(transport.requestCount == 8)
    }

    typealias Step = ScriptedTransport.Step

    /// Spec 026 : structure de la journée choisie envoyée à l'IA, chaque jour recalé sur ses cases.
    @Test func chosenDayStructureShapesEveryDay() async throws {
        preferences.dayStructure = DayStructure.mealSnack
        defer { DayStructure.store(nil) }
        let transport = ScriptedTransport([.output(try weekText())])
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        let body = try #require(try JSONSerialization.jsonObject(with: transport.requests[0].httpBody ?? Data()) as? [String: Any])
        let input = try #require(body["input"] as? String)
        #expect(input.contains("\"day_structure\""))
        let plan = try #require(PlanStore.currentPlan(in: context))
        for day in plan.sortedDays {
            #expect(day.sortedMeals.map { $0.time ?? "" } == ["12:30", "16:00", "19:30", "21:30"])
            #expect(day.sortedMeals.map(\.type) == [.lunch, .snack, .dinner, .snack])
        }
    }

    /// Spec 025 : liens repas ↔ session gardés, un déroulé par session à la place des recettes des repas
    /// préparés (jamais plus d'appels qu'avant), étapes du jour J sur ces repas.
    @Test func batchCookingSessionsAreWrittenInsteadOfRecipes() async throws {
        preferences.batchCooking = true
        AIConsent.grant()
        let targets = try #require(profile.targets(clock: clock))
        let week = try UITestAITransport.response(for: [
            "task": "week",
            "targets": ["kcal": targets.targetKcal, "protein_g": targets.proteinG, "carbs_g": targets.carbsG, "fat_g": targets.fatG],
            "preferences": ["meals_per_day": 4, "batch_cooking": true],
        ])
        let transport = ScriptedTransport([.output(week)])
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        let plan = try #require(PlanStore.currentPlan(in: context))
        #expect(plan.prepSessions.map(\.index) == [0, 1])
        let linked = plan.sortedDays.flatMap(\.meals).filter { $0.prepSessionRef != nil }
        #expect(linked.count == 12)

        // Accord retiré : rien ne part, même sur un repas ouvert.
        let refused = TaskCountingTransport()
        let silent = RecipeGenerator(
            client: OpenAIClient(transport: refused), access: KeyAccess(keyStore: InMemoryKeyStore(key: "sk-test")), hasConsent: { false }
        )
        silent.fillMissing(in: context)
        if let meal = plan.sortedDays.first?.sortedMeals.first { silent.prioritize(meal, in: context) }
        await silent.waitUntilIdle()
        #expect(refused.tasks.isEmpty)

        // Réponses servies selon la tâche : déroulés et recettes partent en parallèle.
        let stub = TaskCountingTransport()
        let recipes = RecipeGenerator(client: OpenAIClient(transport: stub), access: KeyAccess(keyStore: InMemoryKeyStore(key: "sk-test")))
        recipes.fillMissing(in: context)
        await recipes.waitUntilIdle()
        // 12 repas préparés (2 sessions × 6) : 2 déroulés et 16 recettes au lieu de 28 recettes.
        #expect(stub.tasks["prep_session"] == 2)
        #expect(stub.tasks["recipe"] == 16)
        let contents = plan.prepSessions.map { BatchPlan.content(of: $0, in: plan, portions: 1) }
        let allWritten = contents.allSatisfy { content in content.isWritten }
        #expect(allWritten)
        #expect(contents.first?.session.displayDuration == 80)
        let dayOfSteps = ["Réchauffe la boîte 2 min.", "Sers."]
        #expect(linked.allSatisfy { meal in meal.steps == dayOfSteps })
        let others = plan.sortedDays.flatMap(\.meals).filter { meal in meal.prepSessionRef == nil }
        #expect(others.allSatisfy { meal in meal.steps.count == 4 })
    }

    /// Spec 010 : semaine sans étapes, recettes rédigées ensuite ; créatine dans le repas d'après séance.
    @Test func recipesAreWrittenAfterTheWeekWithDoses() async throws {
        preferences.supplementList = ["Créatine"]
        preferences.setSupplementInfo(SupplementInfo(doseAmount: 5, doseUnit: .g, dosesPerDay: 1), for: "Créatine")
        preferences.trainingTimeMinutes = 16 * 60
        let recipe = Step.output(#"{"steps":["Étape 1.","Étape 2.","Étape 3.","Étape 4."]}"#)
        let transport = ScriptedTransport([.output(try weekText())] + Array(repeating: recipe, count: 28))
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        let plan = try #require(PlanStore.currentPlan(in: context))
        #expect(plan.sortedDays.flatMap(\.meals).allSatisfy { $0.needsRecipe })

        AIConsent.grant()
        let recipes = RecipeGenerator(client: OpenAIClient(transport: transport), access: KeyAccess(keyStore: InMemoryKeyStore(key: "sk-test")))
        recipes.fillMissing(in: context)
        await recipes.waitUntilIdle()
        #expect(plan.sortedDays.flatMap(\.meals).allSatisfy { $0.steps.count == 4 })
        #expect(transport.requestCount == 29)
        let inputs = transport.requests.dropFirst().compactMap { request -> String? in
            guard let body = request.httpBody,
                  let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
            return json["input"] as? String
        }
        // Une prise par jour, sur la collation de 17 h (premier repas après 16 h).
        #expect(inputs.filter { $0.contains("Créatine : 5 g") }.count == 7)
        #expect(inputs.filter { $0.contains("Créatine : 5 g") }.allSatisfy { $0.contains("\"type\":\"snack\"") })
    }

    /// Repas simulé à la viande la moins chère (poulet), pour le moment demandé.
    nonisolated static func cheapMealText(_ input: [String: Any]) throws -> String {
        try UITestAITransport.response(for: input)
            .replacingOccurrences(of: "Boeuf, steak haché 5% MG cru", with: "Poulet, filet sans peau cru")
            .replacingOccurrences(of: "Thon, au naturel, appertisé, égoutté", with: "Poulet, filet sans peau cru")
    }

    static let maxReductionCalls = BudgetReduction.maxRounds * BudgetReduction.maxMealsPerRound

    /// Spec 027 : courses au-dessus du plafond à la génération : avertissement seulement, aucun appel de plus
    /// (la reprise passe par « Réduire le coût »).
    @Test func overBudgetWeekIsOnlyFlagged() async throws {
        preferences.weeklyBudgetEUR = 20
        let transport = ScriptedTransport([.output(try weekText())])
        let warnings = try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        #expect(transport.requestCount == 1)
        #expect(warnings.contains { if case .weekOverBudget = $0 { true } else { false } })
        #expect(PlanStore.currentPlan(in: context) != nil)
    }

    /// Spec 027 : « Réduire le coût » sur un planning enregistré ; repas déjà mangés jamais remplacés.
    @Test func reduceCostKeepsEatenMeals() async throws {
        try await generator(ScriptedTransport([.output(try weekText())]))
            .generateWeek(profile: profile, preferences: preferences, in: context)
        let plan = try #require(PlanStore.currentPlan(in: context))
        let eaten = try #require(plan.sortedDays.first?.sortedMeals.first)
        eaten.status = .eaten
        let eatenName = eaten.name
        let names = Set(plan.sortedDays.flatMap(\.meals).map(\.name))
        preferences.weeklyBudgetEUR = 20
        let meals = (0..<Self.maxReductionCalls).map { _ in Step.inputOutput(Self.cheapMealText) }
        let transport = ScriptedTransport(meals)
        try await generator(transport).reduceCost(of: plan, profile: profile, preferences: preferences, in: context)
        #expect(transport.requestCount > 0)
        #expect(plan.sortedDays.first?.sortedMeals.first?.name == eatenName)
        #expect(plan.sortedDays.flatMap(\.meals).contains { !names.contains($0.name) })
    }

    /// « Réduire le coût » deux jours plus tard : repas des jours passés jamais remplacés, même encore « prévus ».
    @Test func reduceCostKeepsPastDays() async throws {
        try await generator(ScriptedTransport([.output(try weekText())]))
            .generateWeek(profile: profile, preferences: preferences, in: context)
        let plan = try #require(PlanStore.currentPlan(in: context))
        let past = plan.sortedDays.prefix(2).map { $0.sortedMeals.map(\.name) }
        clock.set(clock.now.addingTimeInterval(2 * 24 * 3600))
        defer { clock.set(clock.now.addingTimeInterval(-2 * 24 * 3600)) }
        preferences.weeklyBudgetEUR = 20
        let meals = (0..<Self.maxReductionCalls).map { _ in Step.inputOutput(Self.cheapMealText) }
        let transport = ScriptedTransport(meals)
        try await generator(transport).reduceCost(of: plan, profile: profile, preferences: preferences, in: context)
        #expect(plan.sortedDays.prefix(2).map { $0.sortedMeals.map(\.name) } == past)
    }

    @Test func upcomingWeekStartsOnChosenDayAndKeepsCurrentWeek() async throws {
        // Spec 006 : semaine en cours puis semaine à venir dans 3 jours.
        let transport = ScriptedTransport([.output(try weekText()), .output(try weekText())])
        let generator = generator(transport)
        try await generator.generateWeek(profile: profile, preferences: preferences, in: context)
        let start = clock.today.adding(days: 3)
        try await generator.generateWeek(profile: profile, preferences: preferences, startDay: start, in: context)
        let active = PlanStore.activePlans(in: context)
        #expect(active.count == 2)
        #expect(active.map(\.startDay) == [clock.today, start])
        #expect(active[0].days.count == 3)
    }

    @Test func ownedSupplementsAndTrainingReachThePrompt() async throws {
        preferences.supplementList = ["Whey"]
        preferences.trainingTimeMinutes = 18 * 60 + 30
        let transport = ScriptedTransport([.output(try weekText())])
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        let body = try #require(try JSONSerialization.jsonObject(with: transport.requests[0].httpBody ?? Data()) as? [String: Any])
        let input = try #require(body["input"] as? String)
        #expect(input.contains("\"owned_supplements\":[{\"kind\":\"macro\",\"name\":\"Whey\"}]"))
        #expect(input.contains("\"training_time\":\"18:30\""))
        #expect(!input.contains("\"location\""))
        #expect(!input.contains("reference_prices_eur_per_kg"))
    }

    @Test func allergiesReachThePromptWithoutStore() async throws {
        preferences.storeRaw = "lidl"
        preferences.allergyList = ["arachide"]
        let transport = ScriptedTransport([.output(try weekText())])
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        let body = try #require(try JSONSerialization.jsonObject(with: transport.requests[0].httpBody ?? Data()) as? [String: Any])
        let input = try #require(body["input"] as? String)
        #expect(!input.contains("Lidl"))
        #expect(input.contains("arachide"))
        #expect(input.contains("\"weekly_budget_eur\":300"))
    }

    /// Spec 013 : ingrédients à écouler envoyés à l'IA, gardés sur le planning et déduits des courses.
    @Test func pantryReachesThePromptAndTheShoppingList() async throws {
        var rice = IngredientDTO(name: "Riz", quantity: 2000, unit: "g", aisle: .epicerie, costEur: 0)
        rice.foodCode = 9100
        let typed = IngredientDTO(name: "Huile de colza", quantity: 500, unit: "ml", aisle: .autre, costEur: 0)
        let transport = ScriptedTransport([.output(try weekText())])
        try await generator(transport).generateWeek(
            profile: profile, preferences: preferences, pantry: [rice, typed], in: context
        )
        let body = try #require(try JSONSerialization.jsonObject(with: transport.requests[0].httpBody ?? Data()) as? [String: Any])
        let input = try #require(body["input"] as? String)
        #expect(input.contains("ingredients_to_use"))
        #expect(input.contains("Huile de colza"))
        let plan = try #require(PlanStore.currentPlan(in: context))
        #expect(plan.pantry.count == 2)
        #expect(plan.pantry.allSatisfy { $0.foodCode != nil })
        let riceLine = plan.shoppingItems.first { $0.key.hasPrefix("riz blanc|") }
        #expect(riceLine.map { $0.totalQuantity == 0 && $0.costEUR == 0 } ?? true)
    }

    @Test func savedRecipesReachThePrompt() async throws {
        let recipe = MealDTO(
            type: .dinner, name: "Curry de pois chiches",
            ingredients: [IngredientDTO(name: "Pois chiches", quantity: 200, unit: "g", aisle: .epicerie, costEur: 0)],
            steps: ["Faire revenir l'oignon."], prepMinutes: 15, costEur: 1.2, kcal: 600, proteinG: 30, carbsG: 70, fatG: 15,
            prepSessionRef: nil, time: nil
        )
        let transport = ScriptedTransport([.output(try weekText())])
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, recipes: [recipe], in: context)
        let body = try #require(try JSONSerialization.jsonObject(with: transport.requests[0].httpBody ?? Data()) as? [String: Any])
        let input = try #require(body["input"] as? String)
        #expect(input.contains("recipes_to_include"))
        #expect(input.contains("Curry de pois chiches"))
        #expect(!input.contains("Faire revenir"))
    }

    /// Foyer (spec 017) : l'IA prévoit une portion avec le budget saisi, qui vaut pour une portion (2026-12-15) ;
    /// les courses et le budget couvrent le foyer.
    @Test func householdKeepsTheBudgetPerPortionAndScalesShopping() async throws {
        preferences.weeklyBudgetEUR = 100
        context.insert(HouseholdMember(name: "Léa", portion: 1))
        let transport = ScriptedTransport([.output(try weekText())])
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        let body = try #require(try JSONSerialization.jsonObject(with: transport.requests[0].httpBody ?? Data()) as? [String: Any])
        let input = try #require(body["input"] as? String)
        #expect(input.contains("\"weekly_budget_eur\":100"))
        #expect(PlanGenerator.periodBudget(preferences, plan: try #require(PlanStore.currentPlan(in: context)), in: context) == 200)
        let plan = try #require(PlanStore.currentPlan(in: context))
        let perPortion = plan.days.flatMap(\.meals).reduce(0) { $0 + $1.costEUR }
        #expect(plan.shoppingSummary.checkoutEur > perPortion * 1.5)
    }

    /// Spec 024 : budget saisi en francs suisses, envoyé à l'IA et contrôlé en euros France.
    @Test func localBudgetIsConvertedToFrancePrices() async throws {
        preferences.weeklyBudgetEUR = 137
        let transport = ScriptedTransport([.output(try weekText())])
        try await generator(transport, priceFactor: 1.37).generateWeek(profile: profile, preferences: preferences, in: context)
        let body = try #require(try JSONSerialization.jsonObject(with: transport.requests[0].httpBody ?? Data()) as? [String: Any])
        let input = try #require(body["input"] as? String)
        #expect(input.contains("\"weekly_budget_eur\":100"))
    }

    @Test func missingKeyThrowsWithoutNetwork() async throws {
        let transport = ScriptedTransport([])
        await #expect(throws: AIError.missingKey) {
            try await generator(transport, key: nil).generateWeek(profile: profile, preferences: preferences, in: context)
        }
        #expect(transport.requestCount == 0)
    }

    @Test func invalidKeyIsNotRetried() async throws {
        let transport = ScriptedTransport([.status(401)])
        await #expect(throws: AIError.invalidKey) {
            try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        }
        #expect(transport.requestCount == 1)
    }

    @Test func offlineKeepsExistingPlan() async throws {
        try await generator(ScriptedTransport([.output(try weekText())]))
            .generateWeek(profile: profile, preferences: preferences, in: context)
        let existing = try #require(PlanStore.currentPlan(in: context))
        await #expect(throws: AIError.offline) {
            try await generator(ScriptedTransport([.failure(.notConnectedToInternet)]))
                .generateWeek(profile: profile, preferences: preferences, in: context)
        }
        #expect(PlanStore.currentPlan(in: context)?.id == existing.id)
    }

    @Test func infeasibleReasonIsSurfaced() async throws {
        let reason = "Allergies et temps de préparation incompatibles."
        let text = #"{"infeasible":"\#(reason)","prep_sessions":[],"days":[]}"#
        let dayRefusal = Step.output(#"{"infeasible":"\#(reason)","day":null}"#)
        await #expect(throws: AIError.infeasible(reason)) {
            try await generator(ScriptedTransport([.output(text)] + Array(repeating: dayRefusal, count: 7)))
                .generateWeek(profile: profile, preferences: preferences, in: context)
        }
    }

    /// Spec 008 : un refus pour budget n'est jamais bloquant.
    @Test func budgetRefusalIsRetriedWithFeedback() async throws {
        let refusal = #"{"infeasible":"Budget de 60 € insuffisant.","prep_sessions":[],"days":[]}"#
        let transport = ScriptedTransport([.output(refusal), .output(try weekText())])
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        #expect(PlanStore.currentPlan(in: context) != nil)
        #expect(transport.requestCount == 2)
        let body = String(bytes: transport.requests[1].httpBody ?? Data(), encoding: .utf8) ?? ""
        #expect(body.contains("jamais un motif de refus"))
    }

    @Test func repeatedBudgetRefusalAnnouncesLargerBudget() async throws {
        let refusal = #"{"infeasible":"Prix trop élevés pour ce budget.","prep_sessions":[],"days":[]}"#
        let transport = ScriptedTransport([.output(refusal), .output(refusal), .output(try weekText())])
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        #expect(PlanStore.currentPlan(in: context) != nil)
        #expect(transport.requestCount == 3)
        let body = String(bytes: transport.requests[2].httpBody ?? Data(), encoding: .utf8) ?? ""
        #expect(body.contains(#"weekly_budget_eur\":600"#))
    }

    @Test func replaceMealChangesOnlyThatMeal() async throws {
        try await generator(ScriptedTransport([.output(try weekText())]))
            .generateWeek(profile: profile, preferences: preferences, in: context)
        let plan = try #require(PlanStore.currentPlan(in: context))
        let day = plan.sortedDays[2]
        let before = day.sortedMeals.map(\.name)
        let otherDay = plan.sortedDays[3].sortedMeals.map(\.name)
        let lunch = try #require(day.sortedMeals.first { $0.type == .lunch })
        let targets = try #require(profile.targets(clock: clock))
        let mealText = try UITestAITransport.response(for: [
            "task": "replace_meal", "meal_type_to_replace": "lunch",
            "targets": ["kcal": targets.targetKcal, "protein_g": targets.proteinG, "carbs_g": targets.carbsG, "fat_g": targets.fatG],
            "preferences": ["meals_per_day": 4],
        ])
        let transport = ScriptedTransport([.output(mealText)])
        try await generator(transport)
            .replaceMeal(lunch, profile: profile, preferences: preferences, cravings: [.spicy, .asian], in: context)
        // Envies envoyées comme identifiants d'une liste fermée (FR-1411).
        #expect(transport.requests.last.map { ScriptedTransport.input(of: $0)["cravings"] as? [String] } == ["spicy", "asian"])
        let after = day.sortedMeals.map(\.name)
        #expect(after.count == 4)
        #expect(after[1] != before[1])
        #expect(after[0] == before[0] && after[2] == before[2] && after[3] == before[3])
        #expect(plan.sortedDays[3].sortedMeals.map(\.name) == otherDay)
    }

    /// « Une envie particulière ? » (spec 014, FR-1410) : recette sauvegardée placée sans IA ni clé, case gardée.
    @Test func savedRecipeReplacesAMealWithoutAI() async throws {
        try await generator(ScriptedTransport([.output(try weekText())]))
            .generateWeek(profile: profile, preferences: preferences, in: context)
        let plan = try #require(PlanStore.currentPlan(in: context))
        let day = plan.sortedDays[2]
        let before = day.sortedMeals.map(\.name)
        let lunch = try #require(day.sortedMeals.first { $0.type == .lunch })
        let slotTime = lunch.time
        var recipe = try #require(plan.sortedDays[4].sortedMeals.first { $0.type == .dinner }).dto
        recipe.name = "Recette sauvegardée"
        recipe.costEur = 99
        try generator(ScriptedTransport([]), key: nil).placeRecipe(recipe, replacing: lunch, profile: profile, preferences: preferences, in: context)
        let after = day.sortedMeals
        #expect(after.count == 4)
        #expect(after[1].name == "Recette sauvegardée")
        #expect(after[1].type == .lunch)
        #expect(after[1].time == slotTime)
        #expect(after[1].costEUR > 0 && after[1].costEUR < 99)
        #expect(after[0].name == before[0] && after[2].name == before[2] && after[3].name == before[3])
    }

    /// Repas remplacé (QA 2026-12) : courses de toute la semaine face au plafond, jamais le coût du seul repas face à
    /// la part du budget restante (« Courses estimées à 2,16 €, au-dessus du plafond de 0,00 € »).
    @Test func replacedMealReportsTheWeekAgainstTheCeiling() async throws {
        try await generator(ScriptedTransport([.output(try weekText())]))
            .generateWeek(profile: profile, preferences: preferences, in: context)
        let plan = try #require(PlanStore.currentPlan(in: context))
        let lunch = try #require(plan.sortedDays[2].sortedMeals.first { $0.type == .lunch })
        let recipe = try #require(plan.sortedDays[4].sortedMeals.first { $0.type == .dinner }).dto
        // Budget large : rien à signaler.
        let roomy = try generator(ScriptedTransport([]), key: nil)
            .placeRecipe(recipe, replacing: lunch, profile: profile, preferences: preferences, in: context)
        #expect(!roomy.contains { if case .overCostLimit = $0 { true } else { $0.isBudget } })
        // Budget épuisé : la semaine entière au-dessus du plafond, pas le repas seul.
        preferences.weeklyBudgetEUR = 5
        let lunchAgain = try #require(plan.sortedDays[2].sortedMeals.first { $0.type == .lunch })
        let warnings = try generator(ScriptedTransport([]), key: nil)
            .placeRecipe(recipe, replacing: lunchAgain, profile: profile, preferences: preferences, in: context)
        #expect(!warnings.contains { if case .overCostLimit = $0 { true } else { false } })
        let over = try #require(warnings.compactMap { warning -> (Double, Double)? in
            if case let .weekOverBudget(cost, ceiling) = warning { (cost, ceiling) } else { nil }
        }.first)
        #expect(over.0 > plan.sortedDays[2].sortedMeals[1].costEUR)
        #expect(over.1 > 0)
        #expect(AppModel.describe([.overCostLimit(costEur: 2.16, limitEur: 0)]) == nil)
    }

    /// Stock (FR-2725) proposé à l'IA comme ingrédients à utiliser, à la place des ingrédients à écouler.
    @Test func stockReachesThePrompt() async throws {
        let suite = "stock-prompt-\(UUID().uuidString)"
        let label = try #require(PriceCatalog.shared.product(id: "riz blanc")?.label)
        try await ManualStock.$suiteName.withValue(suite) {
            ManualStock.save([ManualStockItem(productId: "riz blanc", quantity: 1000, addedDay: clock.today.julianDayNumber, estimated: true)])
            let transport = ScriptedTransport([.output(try weekText())])
            try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
            let input = try #require(transport.requests.first.map(ScriptedTransport.input(of:)))
            let names = (input["ingredients_to_use"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
            #expect(names.contains(label))
        }
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

}

/// Stock et jour régénéré, hors du corps de la suite (déjà long).
extension PlanGeneratorTests {
    /// Jour régénéré : stock envoyé à l'IA comme à la génération (FR-2725), comme sur Android.
    @Test func stockReachesTheRegeneratedDayPrompt() async throws {
        let suite = "stock-day-\(UUID().uuidString)"
        let label = try #require(PriceCatalog.shared.product(id: "riz blanc")?.label)
        try await ManualStock.$suiteName.withValue(suite) {
            try await generator(ScriptedTransport([.output(try weekText())]))
                .generateWeek(profile: profile, preferences: preferences, in: context)
            ManualStock.save([
                ManualStockItem(productId: "riz blanc", quantity: 1000, addedDay: clock.today.julianDayNumber, estimated: true),
            ])
            let day = try #require(PlanStore.currentPlan(in: context)?.sortedDays.last)
            let transport = ScriptedTransport([.output(try dayText(day.offset))])
            try await generator(transport).regenerateDay(day, profile: profile, preferences: preferences, in: context)
            let input = try #require(transport.requests.first.map(ScriptedTransport.input(of:)))
            let names = (input["ingredients_to_use"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
            #expect(names.contains(label))
        }
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }
}
