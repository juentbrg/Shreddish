import Foundation
import ShreddishCore
import SwiftData
import Testing
@testable import Shreddish

/// Banc d'évaluation des féculents rigides (spec 033) : semaines réelles (facturées) sur des profils variés, plan final
/// et réponses brutes de l'IA écrits en JSON pour les mesures (riz par cuisson, pain, écart aux cibles, reprises, déroulés
/// de batch cooking et riz cuit le jour même).
/// Désactivé par défaut. Lancer avec :
/// `TEST_RUNNER_SHREDDISH_STARCH_BENCH=1 TEST_RUNNER_SHREDDISH_STARCH_OUT=/dossier xcodebuild test ...
///  -only-testing:AppTests/LiveStarchBenchTests`
/// `TEST_RUNNER_SHREDDISH_STARCH_PROFILES=seche_homme,foyer_2` : sous-ensemble.
/// `TEST_RUNNER_SHREDDISH_STARCH_REPLAY=/dossier` : rejoue les réponses enregistrées (aucun appel, solveur seul).
@MainActor
@Suite(.enabled(if: StarchBench.enabled), .serialized)
struct LiveStarchBenchTests {
    @Test(.timeLimit(.minutes(30)))
    func benchWeeks() async throws {
        AIConsent.grant()
        let env = ProcessInfo.processInfo.environment
        let out = try #require(env["SHREDDISH_STARCH_OUT"])
        try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        let wanted = env["SHREDDISH_STARCH_PROFILES"].map { Set($0.split(separator: ",").map(String.init)) }
        let profiles = StarchBench.profiles.filter { wanted?.contains($0.id) ?? true }
        let replay = env["SHREDDISH_STARCH_REPLAY"]
        // Profils en parallèle : une semaine prend 1 à 3 min.
        let tasks = profiles.map { bench in Task { await StarchBench.run(bench, out: out, replay: replay) } }
        for task in tasks { await task.value }
    }
}

/// Profil du banc.
struct StarchBenchProfile: Sendable {
    var id: String
    var sex: Sex
    var age: Int
    var heightCm: Double
    var weightKg: Double
    var activity: ActivityLevel
    var goal: Goal
    var mealsPerDay: Int
    var budget: Double
    var batch = false
    var memberPortion: Double?
    var whey = false
}

/// Transport qui enregistre les réponses (réel) ou les rejoue dans l'ordre, par type (rejeu).
final class BenchTransport: AITransport, @unchecked Sendable {
    private let base: (any AITransport)?
    private let lock = NSLock()
    private var queues: [String: [Data]]
    private(set) var kinds: [String: Int] = [:]
    private(set) var records: [[String: Any]] = []

    init(base: (any AITransport)?, replay: [[String: Any]] = []) {
        self.base = base
        var queues: [String: [Data]] = [:]
        for record in replay {
            guard let kind = record["kind"] as? String, let body = record["body"],
                  let data = try? JSONSerialization.data(withJSONObject: body) else { continue }
            queues[kind, default: []].append(data)
        }
        self.queues = queues
        for (rank, data) in (queues["DayPlanResponse"] ?? []).enumerated() {
            if let offset = Self.dayOffset(in: String(bytes: data, encoding: .utf8) ?? "") { arrival[offset] = rank }
        }
    }

    /// Réponses rejouées sans enregistrement (appels qu'un vrai essai aurait faits en plus).
    private(set) var missing: [String: Int] = [:]

    /// `day_offset` d'une requête ou d'une réponse « jour » (rejeu dans l'ordre des jours, pas de l'arrivée).
    static func dayOffset(in text: String) -> Int? {
        guard let range = text.range(of: #"day_offset\\?"\s*:\s*(\d+)"#, options: .regularExpression) else { return nil }
        return Int(text[range].filter(\.isNumber))
    }

    private func next(kind: String, request: String) -> Data? {
        guard var queue = queues[kind], !queue.isEmpty else { return nil }
        var index = 0
        if kind == "DayPlanResponse", let offset = Self.dayOffset(in: request) {
            guard let found = queue.firstIndex(where: { Self.dayOffset(in: String(bytes: $0, encoding: .utf8) ?? "") == offset })
            else { return nil }
            index = found
        }
        let data = queue.remove(at: index)
        queues[kind] = queue
        return data
    }

    /// Rang d'arrivée enregistré d'une réponse « jour » : le rejeu la rend dans le même ordre (reprises parallèles).
    private var arrival: [Int: Int] = [:]

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let kind = ((body?["text"] as? [String: Any])?["format"] as? [String: Any])?["name"] as? String ?? "?"
        lock.withLock { kinds[kind, default: 0] += 1 }
        let data: Data
        let response: HTTPURLResponse
        if let base {
            (data, response) = try await base.send(request)
        } else {
            let input = (body?["input"] as? String) ?? ""
            let arrival = lock.withLock { self.arrival }
            if kind == "DayPlanResponse", let rank = Self.dayOffset(in: input).flatMap({ arrival[$0] }) {
                try? await Task.sleep(for: .milliseconds(300 * rank))
            }
            guard let next = lock.withLock({ next(kind: kind, request: input) }) else {
                lock.withLock { missing[kind, default: 0] += 1 }
                throw URLError(.cannotConnectToHost)
            }
            data = next
            response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        }
        if response.statusCode == 200, let json = try? JSONSerialization.jsonObject(with: data) {
            lock.withLock { records.append(["kind": kind, "body": json]) }
        }
        return (data, response)
    }
}

/// Clé factice du rejeu : aucun appel réseau.
struct ReplayKeyStore: APIKeyStore {
    func read() -> String? { "rejeu" }
}

@MainActor
enum StarchBench {
    nonisolated static var enabled: Bool {
        let env = ProcessInfo.processInfo.environment
        guard env["SHREDDISH_STARCH_BENCH"] == "1" else { return false }
        return env["SHREDDISH_STARCH_REPLAY"] != nil || BundledKeyStore().read() != nil
    }

    nonisolated static let profiles: [StarchBenchProfile] = [
        StarchBenchProfile(id: "seche_homme", sex: .male, age: 30, heightCm: 180, weightKg: 80, activity: .moderate, goal: .cut,
                           mealsPerDay: 4, budget: 60, whey: true),
        StarchBenchProfile(id: "maintien_femme", sex: .female, age: 34, heightCm: 165, weightKg: 60, activity: .light,
                           goal: .recomp, mealsPerDay: 4, budget: 50),
        StarchBenchProfile(id: "prise_masse", sex: .male, age: 24, heightCm: 178, weightKg: 70, activity: .active, goal: .bulk,
                           mealsPerDay: 5, budget: 80, whey: true),
        StarchBenchProfile(id: "foyer_2", sex: .male, age: 38, heightCm: 175, weightKg: 85, activity: .moderate, goal: .cut,
                           mealsPerDay: 4, budget: 55, memberPortion: 0.8),
        StarchBenchProfile(id: "budget_serre", sex: .male, age: 28, heightCm: 175, weightKg: 75, activity: .moderate,
                           goal: .recomp, mealsPerDay: 4, budget: 30),
        StarchBenchProfile(id: "batch_on", sex: .female, age: 30, heightCm: 170, weightKg: 68, activity: .moderate, goal: .cut,
                           mealsPerDay: 3, budget: 50, batch: true),
    ]

    static func run(_ bench: StarchBenchProfile, out: String, replay: String?) async {
        var report: [String: Any] = ["profile": bench.id, "batch": bench.batch]
        let started = Date()
        let recorded: [[String: Any]] = replay.flatMap { dir in
            (try? Data(contentsOf: URL(fileURLWithPath: "\(dir)/\(bench.id).responses.json")))
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: Any]] }
        } ?? []
        let transport = BenchTransport(base: replay == nil ? URLSessionTransport() : nil, replay: recorded)
        do {
            let container = try ShreddishStore.makeContainer(inMemory: true)
            let context = container.mainContext
            let birth = Calendar.current.date(byAdding: .year, value: -bench.age, to: .now)!
            let profile = Profile(sex: bench.sex, birthDate: birth, heightCm: bench.heightCm, weightKg: bench.weightKg,
                                  activity: bench.activity, goal: bench.goal)
            let preferences = Preferences()
            preferences.mealsPerDay = bench.mealsPerDay
            preferences.weeklyBudgetEUR = bench.budget
            preferences.batchCooking = bench.batch
            if bench.whey {
                preferences.supplementList = ["Whey"]
                preferences.setSupplementInfo(
                    SupplementInfo(servingG: 30, kcalPerServing: 118, proteinPerServingG: 24, carbsPerServingG: 2, fatPerServingG: 1.5),
                    for: "Whey"
                )
            }
            context.insert(profile)
            context.insert(preferences)
            if let portion = bench.memberPortion { context.insert(HouseholdMember(name: "Membre", portion: portion)) }
            let keys: any APIKeyStore = replay == nil ? BundledKeyStore() : ReplayKeyStore()
            let client = OpenAIClient(transport: transport)
            let access = KeyAccess(keyStore: keys)
            let generator = PlanGenerator(client: client, access: access, clock: SystemClock())
            let warnings = try await generator.generateWeek(profile: profile, preferences: preferences, in: context)
            let plan = try #require(PlanStore.currentPlan(in: context))
            report["warnings"] = warnings.map { String(describing: $0) }
            report["portions"] = Household.portions(in: context)
            report.merge(describe(plan), uniquingKeysWith: { $1 })
            // Déroulés de session écrits comme dans l'app (FR-3313 : riz cuit le jour même hors session).
            report["sessions"] = try await writeSessions(plan, preferences: preferences, client: client, access: access, in: context)
        } catch {
            report["error"] = String(describing: error)
        }
        report["seconds"] = Int(Date().timeIntervalSince(started))
        report["requests"] = transport.kinds
        if replay != nil { report["missing"] = transport.missing }
        write(report, to: "\(out)/\(bench.id).json")
        if replay == nil { write(transport.records, to: "\(out)/\(bench.id).responses.json") }
        print("BENCH \(bench.id) \(report["error"] ?? "ok") \(transport.kinds)")
    }

    /// Déroulé de chaque session (tâche `prep_session`) : entrée envoyée, riz cuit pendant la session ou le jour même,
    /// « À préparer », étapes de la session et du jour J.
    static func writeSessions(
        _ plan: WeeklyPlan, preferences: Preferences, client: OpenAIClient, access: KeyAccess, in context: ModelContext
    ) async throws -> [[String: Any]] {
        let portions = Household.portions(in: context)
        var prompt = preferences.promptPreferences
        prompt.language = PlanGenerator.outputLanguage
        var result: [[String: Any]] = []
        for session in plan.prepSessions {
            let content = BatchPlan.content(of: session, in: plan, portions: portions)
            guard content.meals.count >= BatchPlan.minMeals else { continue }
            let input = RecipeGenerator.sessionInput(content, portions: portions, preferences: prompt)
            let data = try await client.generate(
                kind: .prepSession, instructions: PromptBuilder.prepSessionInstructions(), input: input,
                model: AIConfig.defaultModel, access: try await access.access(for: .recipe)
            )
            let response = try AIResponseDecoder.decodePrepSession(data)
            let rice = RigidStarch.sessionRice(in: plan.sortedDays.map(\.dto), session: session)
            result.append([
                "index": session.index, "day_offset": session.dayOffset,
                "input": (try? JSONSerialization.jsonObject(with: Data(input.utf8))) ?? input,
                "rice_cooked_meals": rice?.cooked.compactMap { RiceLeftoverText.label($0, in: plan) } ?? [],
                "rice_cooked_raw_g": (rice?.rawG ?? 0) * portions,
                "rice_same_day_meals": rice?.sameDay.compactMap { RiceLeftoverText.label($0, in: plan) } ?? [],
                "prep": content.ingredients.map { ["name": $0.name, "quantity": $0.totalQuantity, "unit": $0.unit.rawValue] },
                "steps": response.steps, "duration_minutes": response.durationMinutes,
                "meal_steps": response.meals.map { item -> [String: Any] in
                    let meal = content.meals.indices.contains(item.index) ? content.meals[item.index] : nil
                    return ["label": meal.flatMap { m in m.day.map { "\(Format.weekdayName($0.day)) \(RecipeGenerator.mealPart(m.type))" } } ?? "?",
                            "rice_same_day": content.riceSameDay.contains(item.index), "steps": item.steps]
                },
            ])
        }
        return result
    }

    static func describe(_ plan: WeeklyPlan) -> [String: Any] {
        var result: [String: Any] = [:]
        if let targets = plan.targets?.macros {
            result["targets"] = ["kcal": targets.kcal, "protein_g": targets.proteinG, "carbs_g": targets.carbsG, "fat_g": targets.fatG]
        }
        result["days"] = plan.sortedDays.map { day -> [String: Any] in
            let totals = day.plannedTotals
            return [
                "offset": day.offset,
                "totals": ["kcal": totals.kcal, "protein_g": totals.proteinG, "carbs_g": totals.carbsG, "fat_g": totals.fatG],
                "meals": day.sortedMeals.map { meal -> [String: Any] in
                    let dto = meal.dto
                    var item: [String: Any] = [
                        "type": dto.type.rawValue, "name": dto.name, "kcal": dto.kcal, "protein_g": dto.proteinG,
                        "carbs_g": dto.carbsG, "fat_g": dto.fatG, "steps": dto.steps,
                        "ingredients": dto.ingredients.map(ingredient),
                    ]
                    if let ref = dto.prepSessionRef { item["prep_session_ref"] = ref }
                    return item
                },
            ]
        }
        result["prep_sessions"] = plan.prepSessions.map { ["index": $0.index, "day_offset": $0.dayOffset, "title": $0.title] }
        result["shopping"] = plan.shoppingItems.sorted { $0.key < $1.key }.map { item -> [String: Any] in
            let packing = item.packing
            return [
                "key": item.key, "name": item.name, "quantity": item.totalQuantity, "unit": item.unitRaw,
                "packs": packing.packs.map { ["size": $0.size, "count": $0.count] }, "bought": packing.bought,
                "leftover": packing.leftover, "perishable": packing.perishable, "keeps_days": packing.keepsDays,
            ]
        }
        return result
    }

    static func ingredient(_ ingredient: IngredientDTO) -> [String: Any] {
        var item: [String: Any] = ["name": ingredient.name, "quantity": ingredient.quantity, "unit": ingredient.unit]
        if let pieceG = ingredient.pieceG { item["piece_g"] = pieceG }
        if let code = ingredient.foodCode {
            item["food_code"] = code
            if let food = FoodCatalog.shared.food(code: code) { item["ciqual"] = food.name }
        }
        if let grams = ingredient.grams { item["grams"] = grams }
        if let link = PriceCatalog.shared.purchase(for: ingredient) {
            item["product"] = link.product.id
            item["edible_yield"] = link.edibleYield
        }
        return item
    }

    static func write(_ object: Any, to path: String) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else { return }
        try? data.write(to: URL(fileURLWithPath: path))
    }
}
