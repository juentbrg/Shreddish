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
        let generator = PlanGenerator(client: OpenAIClient(transport: transport), keyStore: InMemoryKeyStore(key: key), clock: clock)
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

        // Réponses servies selon la tâche : déroulés et recettes partent en parallèle.
        let stub = TaskCountingTransport()
        let recipes = RecipeGenerator(client: OpenAIClient(transport: stub), keyStore: InMemoryKeyStore(key: "sk-test"))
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
        let recipes = RecipeGenerator(client: OpenAIClient(transport: transport), keyStore: InMemoryKeyStore(key: "sk-test"))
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

    /// Jours simulés à la viande la moins chère (poulet) : moins chers que bœuf et thon aux prix de la table.
    func cheapDayText(_ offset: Int) throws -> String {
        try dayText(offset).replacingOccurrences(of: "Boeuf, steak haché 5% MG cru", with: "Poulet, filet sans peau cru")
            .replacingOccurrences(of: "Thon, au naturel, appertisé, égoutté", with: "Poulet, filet sans peau cru")
    }

    static func beefAndTuna(_ plan: WeeklyPlan) -> Int {
        plan.sortedDays.flatMap(\.meals).flatMap(\.ingredients).filter { $0.name.hasPrefix("Boeuf") || $0.name.hasPrefix("Thon") }.count
    }

    /// Repas simulé à la viande la moins chère (poulet), pour le moment demandé.
    nonisolated static func cheapMealText(_ input: [String: Any]) throws -> String {
        try UITestAITransport.response(for: input)
            .replacingOccurrences(of: "Boeuf, steak haché 5% MG cru", with: "Poulet, filet sans peau cru")
            .replacingOccurrences(of: "Thon, au naturel, appertisé, égoutté", with: "Poulet, filet sans peau cru")
    }

    static let maxReductionCalls = BudgetReduction.maxRounds * BudgetReduction.maxMealsPerRound

    /// Spec 027 : courses au-dessus du plafond : repas les plus chers renvoyés à l'IA avec le total des courses,
    /// gardés s'ils font baisser la semaine.
    @Test func overBudgetMealsAreReplacedCheaper() async throws {
        preferences.weeklyBudgetEUR = 20
        let meals = (0..<Self.maxReductionCalls).map { _ in Step.inputOutput(Self.cheapMealText) }
        let transport = ScriptedTransport([.output(try weekText())] + meals)
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        #expect((2...1 + Self.maxReductionCalls).contains(transport.requestCount))
        let input = ScriptedTransport.input(of: transport.requests[1])
        #expect(input["task"] as? String == "replace_meal")
        let feedback = try #require(input["previous_attempt_feedback"] as? String)
        #expect(feedback.contains("Courses de la semaine"))
        #expect(feedback.contains("déjà achetés"))
        let plan = try #require(PlanStore.currentPlan(in: context))
        let week = try weekText()
        let reference = week.components(separatedBy: "Boeuf, steak").count + week.components(separatedBy: "Thon, au").count - 2
        #expect(Self.beefAndTuna(plan) < reference)
    }

    /// Spec 027 : « Réduire le coût » sur un planning enregistré ; repas déjà mangés jamais remplacés.
    @Test func reduceCostKeepsEatenMeals() async throws {
        try await generator(ScriptedTransport([.output(try weekText())]))
            .generateWeek(profile: profile, preferences: preferences, in: context)
        let plan = try #require(PlanStore.currentPlan(in: context))
        let eaten = try #require(plan.sortedDays.first?.sortedMeals.first)
        eaten.status = .eaten
        let eatenName = eaten.name
        preferences.weeklyBudgetEUR = 20
        let meals = (0..<Self.maxReductionCalls).map { _ in Step.inputOutput(Self.cheapMealText) }
        let transport = ScriptedTransport(meals)
        try await generator(transport).reduceCost(of: plan, profile: profile, preferences: preferences, in: context)
        #expect(transport.requestCount > 0)
        #expect(plan.sortedDays.first?.sortedMeals.first?.name == eatenName)
        #expect(plan.sortedDays.flatMap(\.meals).contains { $0.name.contains("remplacé") })
    }

    @Test func weekStillAboveCeilingIsKeptWithWarning() async throws {
        // Régénération pas moins chère : semaine gardée et signalée, pas d'échec.
        preferences.weeklyBudgetEUR = 20
        let days = try (0..<7).map { Step.output(try dayText($0)) }
        let transport = ScriptedTransport([.output(try weekText())] + days)
        let warnings = try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        #expect(transport.requestCount > 1)
        #expect(warnings.contains { if case .weekOverBudget = $0 { true } else { false } })
        #expect(PlanStore.currentPlan(in: context) != nil)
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

    /// Foyer (spec 017) : l'IA prévoit une portion avec la part du budget, les courses couvrent le foyer.
    @Test func householdSplitsTheBudgetAndScalesShopping() async throws {
        preferences.weeklyBudgetEUR = 100
        context.insert(HouseholdMember(name: "Léa", portion: 1))
        let transport = ScriptedTransport([.output(try weekText())])
        try await generator(transport).generateWeek(profile: profile, preferences: preferences, in: context)
        let body = try #require(try JSONSerialization.jsonObject(with: transport.requests[0].httpBody ?? Data()) as? [String: Any])
        let input = try #require(body["input"] as? String)
        #expect(input.contains("\"weekly_budget_eur\":50"))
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
        let lunch = try #require(day.sortedMeals.first { $0.type == .lunch })
        let targets = try #require(profile.targets(clock: clock))
        let mealText = try UITestAITransport.response(for: [
            "task": "replace_meal", "meal_type_to_replace": "lunch",
            "targets": ["kcal": targets.targetKcal, "protein_g": targets.proteinG, "carbs_g": targets.carbsG, "fat_g": targets.fatG],
            "preferences": ["meals_per_day": 4],
        ])
        try await generator(ScriptedTransport([.output(mealText)]))
            .replaceMeal(lunch, profile: profile, preferences: preferences, in: context)
        let after = day.sortedMeals.map(\.name)
        #expect(after.count == 4)
        #expect(after[1] != before[1])
        #expect(after[0] == before[0] && after[2] == before[2] && after[3] == before[3])
        #expect(plan.sortedDays[3].sortedMeals.map(\.name).allSatisfy { !$0.contains("remplacé") })
    }
}
