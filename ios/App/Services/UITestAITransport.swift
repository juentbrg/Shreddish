import Foundation
import ShreddishCore
import SwiftData

// Spec 032 S-11 : jamais compilé en Release.
#if DEBUG
/// Réponses IA simulées pour les UI tests (argument `-uitest`), sur le modèle de Nowtick
/// `UITestSortTransport` : aucun appel réseau, réponses valides construites depuis la requête.
struct UITestAITransport: AITransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url ?? AIConfig.baseURL
        let ok = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        guard request.httpMethod == "POST", let body = request.httpBody,
              let root = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              let inputText = root["input"] as? String,
              let input = (try? JSONSerialization.jsonObject(with: Data(inputText.utf8))) as? [String: Any] else {
            return (Data("{}".utf8), ok)
        }
        let text = try Self.response(for: input)
        let envelope: [String: Any] = [
            "status": "completed",
            "output": [["type": "message", "content": [["type": "output_text", "text": text]]]],
        ]
        return (try JSONSerialization.data(withJSONObject: envelope), ok)
    }

    static func response(for input: [String: Any]) throws -> String {
        let task = input["task"] as? String ?? "week"
        let targets = input["targets"] as? [String: Any] ?? [:]
        let preferences = input["preferences"] as? [String: Any] ?? [:]
        let mealsPerDay = preferences["meals_per_day"] as? Int ?? 4
        let target = MacroTotals(
            kcal: Double(targets["kcal"] as? Int ?? 2000), proteinG: Double(targets["protein_g"] as? Int ?? 150),
            carbsG: Double(targets["carbs_g"] as? Int ?? 200), fatG: Double(targets["fat_g"] as? Int ?? 60)
        )
        let types = mealTypes(count: mealsPerDay)
        let encoder = AIResponseDecoder.encoder

        // Plats déjà au planning (jour régénéré, repas remplacé) : jamais redonnés.
        let avoid = Set(input["avoid_meal_names"] as? [String] ?? [])

        /// `regenerated` : autre plat que ceux à éviter, sinon le plat du jour dans la semaine.
        func day(_ offset: Int, regenerated: Bool) -> DayPlanDTO {
            let share = 1 / Double(types.count)
            var used = avoid
            return DayPlanDTO(
                dayOffset: offset,
                meals: types.enumerated().map { index, type in
                    let occurrence = types.prefix(index).filter { $0 == type }.count
                    let name = regenerated
                        ? otherDish(type, offset: offset + occurrence, avoid: used) : weekDish(type, offset: offset, occurrence: occurrence)
                    used.insert(name)
                    return meal(type: type, share: share, target: target, name: name, draft: true, combo: offset * types.count + index)
                }
            )
        }

        let object: Encodable
        switch task {
        case "recipe":
            object = RecipeEnvelope(steps: [
                "Pèse les ingrédients.", "Cuis le riz 12 min à feu doux.", "Saisis le poulet 6 min.", "Sers chaud.",
            ])
        case "food_match":
            let items = input["items"] as? [[String: Any]] ?? []
            object = FoodMatchEnvelope(matches: items.map { item in
                let first = (item["candidates"] as? [[String: Any]])?.first?["code"] as? Int
                return FoodChoice(index: item["index"] as? Int ?? 0, code: first)
            })
        case "day":
            let offset = input["day_offset"] as? Int ?? 0
            object = DayEnvelope(day: day(offset, regenerated: true))
        case "replace_meal":
            let type = MealType(rawValue: input["meal_type_to_replace"] as? String ?? "lunch") ?? .lunch
            let name = otherDish(type, offset: input["day_offset"] as? Int ?? 0, avoid: avoid)
            object = MealEnvelope(meal: meal(type: type, share: 1 / Double(types.count), target: target, name: name))
        case "prep_session":
            let meals = input["meals"] as? [[String: Any]] ?? []
            object = PrepSessionEnvelope(
                durationMinutes: 80,
                steps: ["Préchauffe le four à 200 °C.", "Cuis tout le riz en une fois.", "Rôtis le poulet 35 min.",
                        "Laisse refroidir moins de 2 h, puis mets en boîtes au réfrigérateur."],
                meals: meals.map { .init(index: $0["index"] as? Int ?? 0, steps: ["Réchauffe la boîte 2 min.", "Sers."]) }
            )
        default:
            let count = input["day_count"] as? Int ?? 7
            var envelope = WeekEnvelope(days: (0..<count).map { day($0, regenerated: false) })
            // Batch cooking (spec 025) : déjeuners et dîners des jours 0 à 2 préparés en une session, jours 3 à 5
            // en une seconde (au plus 3 jours après chaque session).
            if preferences["batch_cooking"] as? Bool == true {
                envelope.prepSessions = [
                    PrepSessionDTO(index: 0, dayOffset: 0, title: "Poulet et riz pour 3 jours", durationMinutes: 75,
                                   steps: ["Cuire le riz", "Rôtir le poulet", "Mettre en boîtes"]),
                    PrepSessionDTO(index: 1, dayOffset: 3, title: "Bœuf et pâtes pour 3 jours", durationMinutes: 70,
                                   steps: ["Cuire les pâtes", "Saisir le bœuf", "Mettre en boîtes"]),
                ].filter { $0.dayOffset < count }
                for dayIndex in envelope.days.indices where dayIndex < 6 {
                    for mealIndex in envelope.days[dayIndex].meals.indices
                    where [.lunch, .dinner].contains(envelope.days[dayIndex].meals[mealIndex].type) {
                        envelope.days[dayIndex].meals[mealIndex].prepSessionRef = dayIndex < 3 ? 0 : 1
                    }
                }
            }
            object = envelope
        }
        return String(bytes: try encoder.encode(object), encoding: .utf8) ?? "{}"
    }

    /// Premier lancement déjà passé (`-uitest-profile`) : mêmes réponses que le parcours complet, 180 cm et 80 kg.
    @MainActor
    static func seedProfile(model: AppModel, in context: ModelContext) {
        guard ProcessInfo.processInfo.arguments.contains("-uitest-profile"),
              ((try? context.fetchCount(FetchDescriptor<Profile>())) ?? 0) == 0 else { return }
        var draft = ProfileDraft(clock: model.clock)
        draft.height = "180"
        draft.weight = "80"
        guard let input = draft.input(clock: model.clock) else { return }
        draft.store(input, preferences: Preferences(), clock: model.clock, in: context)
    }

    /// Semaine simulée finie hier (`-uitest-past-week`), une seule fois : journal après coup (2026-12-20).
    @MainActor
    static func seedPastWeek(profile: Profile, model: AppModel, in context: ModelContext) {
        guard ((try? context.fetchCount(FetchDescriptor<WeeklyPlan>())) ?? 0) == 0,
              let targets = profile.targets(clock: model.clock),
              let text = try? response(for: ["task": "week", "targets": [
                  "kcal": targets.targetKcal, "protein_g": targets.proteinG, "carbs_g": targets.carbsG, "fat_g": targets.fatG,
              ]]),
              let week = try? AIResponseDecoder.decodeWeek(Data(text.utf8)) else { return }
        let start = model.today.adding(days: -7)
        _ = try? PlanStore.saveWeek(
            week, startDay: start, targets: targets, createdAt: model.clock.now.addingTimeInterval(-7 * 86_400), today: start,
            in: context
        )
    }

    static func mealTypes(count: Int) -> [MealType] {
        switch count {
        case 2: [.lunch, .dinner]
        case 3: [.breakfast, .lunch, .dinner]
        case 4: [.breakfast, .lunch, .snack, .dinner]
        default: [.breakfast, .lunch, .snack, .dinner, .snack]
        }
    }

    /// Protéine et féculent simulés, valeurs Ciqual pour 100 g (protéines, glucides, lipides).
    struct StubFood {
        let name: String
        let protein: Double
        let carbs: Double
        let fat: Double
        let price: Double
        let aisle: Aisle
    }

    static let proteins = [
        StubFood(name: "Poulet, filet sans peau cru", protein: 23.4, carbs: 0, fat: 1.5, price: 7, aisle: .viandePoisson),
        StubFood(name: "Dinde, escalope crue", protein: 23.7, carbs: 0, fat: 1.5, price: 9, aisle: .viandePoisson),
        StubFood(name: "Boeuf, steak haché 5% MG cru", protein: 21.9, carbs: 0.3, fat: 4.6, price: 9, aisle: .viandePoisson),
    ]
    static let starches = [
        StubFood(name: "Riz thaï ou basmati cru", protein: 7.1, carbs: 78.4, fat: 0.6, price: 2.5, aisle: .epicerie),
        StubFood(name: "Pâtes sèches, standard, crues", protein: 12, carbs: 72.7, fat: 1.6, price: 1.5, aisle: .epicerie),
        StubFood(name: "Semoule de blé dur, crue", protein: 11.8, carbs: 69.8, fat: 1.3, price: 1.8, aisle: .epicerie),
    ]

    /// Plats simulés, réalistes et sans suffixe : les 7 premiers pour la semaine (un par jour), les 7 suivants pour
    /// les jours régénérés, les remplacements et la seconde collation du jour. Même liste sur Android (`StubAI`).
    static let dishes: [MealType: [String]] = [
        .breakfast: [
            "Porridge au fromage blanc", "Tartines complètes et œufs brouillés", "Bol de skyr, flocons d'avoine et banane",
            "Pancakes à la banane", "Pain complet, jambon et kiwi", "Fromage blanc, muesli et pomme",
            "Omelette aux herbes et pain grillé", "Overnight oats à la pomme", "Crêpes de sarrasin et compote",
            "Yaourt grec, granola et poire", "Pain perdu à la cannelle", "Galettes de riz et fromage frais",
            "Smoothie banane et flocons d'avoine", "Tartine de ricotta et figues",
        ],
        .lunch: [
            "Poulet, riz et brocolis", "Bœuf sauté aux poivrons et nouilles", "Dinde à la provençale et semoule",
            "Pâtes bolognaise maison", "Chili con carne et riz", "Wok de poulet aux légumes", "Salade de pâtes à la dinde",
            "Couscous de poulet aux légumes", "Riz cantonais à la dinde", "Taboulé au poulet grillé", "Hachis parmentier",
            "Bœuf aux carottes et pâtes", "Poulet basquaise et riz", "Gratin de pâtes à la dinde",
        ],
        .snack: [
            "Skyr et amandes", "Yaourt grec et miel", "Fromage blanc aux fruits rouges", "Banane et noix",
            "Compote et biscuits secs", "Pomme et fromage frais", "Barre de céréales maison", "Cottage cheese et ananas",
            "Smoothie banane et lait", "Galettes de riz et chocolat noir", "Mélange de fruits secs",
            "Yaourt nature et granola", "Œuf dur et clémentine", "Riz au lait léger",
        ],
        .dinner: [
            "Omelette aux pommes de terre", "Steak haché, purée et haricots verts", "Soupe de légumes et tartine au fromage",
            "Poulet rôti et semoule aux herbes", "Curry de dinde et riz basmati", "Gratin de courgettes au bœuf",
            "Pâtes au pesto et poulet", "Quiche sans pâte aux légumes", "Boulettes de bœuf à la tomate", "Fajitas au poulet",
            "Risotto aux champignons", "Dinde aux champignons et riz", "Ratatouille et œufs au plat",
            "Poêlée de légumes et poulet",
        ],
    ]

    /// Plat de la semaine : un par jour ; second repas du même type dans la journée (collation) pris plus loin.
    static func weekDish(_ type: MealType, offset: Int, occurrence: Int = 0) -> String {
        let pool = dishes[type] ?? ["Assiette complète"]
        return pool[(offset % 7 + occurrence * 7) % pool.count]
    }

    /// Autre plat (jour régénéré, repas remplacé) : premier de la seconde moitié absent des plats à éviter.
    static func otherDish(_ type: MealType, offset: Int, avoid: Set<String>) -> String {
        let pool = dishes[type] ?? ["Assiette complète"]
        let order = (0..<pool.count).map { pool[(7 + offset + $0) % pool.count] }
        return order.first { !avoid.contains($0) } ?? order[0]
    }

    /// Repas simulé : protéine, féculent et huile dosés avec les valeurs Ciqual pour tomber sur la part de cible ;
    /// `combo` varie protéine et féculent d'un repas à l'autre (au plus 2 fois la même association).
    static func meal(
        type: MealType, share: Double, target: MacroTotals, name: String, draft: Bool = false, combo: Int = 0
    ) -> MealDTO {
        let protein = (target.proteinG * share).rounded()
        let carbs = (target.carbsG * share).rounded()
        let fat = (target.fatG * share).rounded()
        let meat = proteins[combo % proteins.count]
        let starch = starches[(combo / proteins.count) % starches.count]
        let starchG = (carbs / (starch.carbs / 100)).rounded()
        let meatG = max(0, ((protein - starchG * starch.protein / 100) / (meat.protein / 100)).rounded())
        let oil = max(0, (fat - meatG * meat.fat / 100 - starchG * starch.fat / 100).rounded())
        let times: [MealType: String] = [.breakfast: "08:00", .lunch: "12:30", .snack: "17:00", .dinner: "20:00"]
        return MealDTO(
            type: type, name: name,
            ingredients: [
                IngredientDTO(
                    name: starch.name, quantity: starchG, unit: "g", aisle: starch.aisle, costEur: 0, unitPriceEur: starch.price
                ),
                IngredientDTO(name: meat.name, quantity: meatG, unit: "g", aisle: meat.aisle, costEur: 0, unitPriceEur: meat.price),
                IngredientDTO(name: "Huile de colza", quantity: oil, unit: "ml", aisle: .epicerie, costEur: 0, unitPriceEur: 3),
            ] + breakfastBread(type: type, combo: combo),
            steps: draft ? [] : ["Cuire le féculent.", "Saisir la protéine.", "Servir."], prepMinutes: 10, costEur: 1.45,
            kcal: 4 * protein + 4 * carbs + 9 * fat, proteinG: protein, carbsG: carbs, fatG: fat, prepSessionRef: nil,
            time: times[type]
        )
    }

    /// Pain de mie au premier petit-déjeuner de la semaine : ligne de pain entamée, astuce de congélation (spec 033).
    static func breakfastBread(type: MealType, combo: Int) -> [IngredientDTO] {
        guard type == .breakfast, combo == 0 else { return [] }
        return [IngredientDTO(
            name: "Pain de mie blanc, préemballé", quantity: 50, unit: "g", aisle: .boulangerie, costEur: 0, unitPriceEur: 3.6
        )]
    }

    private struct PrepSessionEnvelope: Encodable {
        struct MealSteps: Encodable {
            var index: Int
            var steps: [String]
        }

        var durationMinutes: Int
        var steps: [String]
        var meals: [MealSteps]
    }

    private struct WeekEnvelope: Encodable {
        var infeasible: String?
        var prepSessions: [PrepSessionDTO] = []
        var days: [DayPlanDTO]

        init(days: [DayPlanDTO]) { self.days = days }
    }

    private struct DayEnvelope: Encodable {
        var infeasible: String?
        var day: DayPlanDTO
    }

    private struct RecipeEnvelope: Encodable {
        var steps: [String]
    }

    private struct FoodMatchEnvelope: Encodable {
        var matches: [FoodChoice]
    }

    private struct MealEnvelope: Encodable {
        var infeasible: String?
        var meal: MealDTO
    }
}
#endif
