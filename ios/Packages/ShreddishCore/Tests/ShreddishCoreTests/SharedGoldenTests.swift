import Foundation
import Testing
@testable import ShreddishCore

/// Jeux de référence pour le portage Android (spec 030) : sorties du code Swift sur de nombreuses entrées,
/// écrites dans `shared/golden/` et rejouées par les tests Kotlin. Ici : le fichier doit correspondre au code.
/// `SHREDDISH_WRITE_SHARED=1 swift test --filter SharedGolden` : réécrit les fichiers.
struct SharedGoldenTests {
    static let root = SharedRulesTests.root.appending(path: "golden")

    static func check(_ name: String, _ object: Any) throws {
        var data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(0x0A)
        let file = root.appending(path: "\(name).json")
        if ProcessInfo.processInfo.environment["SHREDDISH_WRITE_SHARED"] == "1" {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try data.write(to: file)
        }
        #expect(try Data(contentsOf: file) == data, "shared/golden/\(name).json périmé : SHREDDISH_WRITE_SHARED=1 swift test --filter SharedGolden")
    }

    /// Noms Ciqual, libellés de produits et mots des règles : toutes les chaînes que la normalisation voit.
    static var normalizationInputs: [String] {
        var inputs = Set(FoodCatalog.shared.foods.map(\.name))
        inputs.formUnion(PriceCatalog.shared.productsById.values.flatMap { [$0.label, $0.id] })
        for family in Allergen.allCases {
            inputs.formUnion(family.synonyms + family.words + family.allowedMentions)
        }
        for diet in Diet.allCases { inputs.formUnion(diet.forbidden + diet.allowedMentions) }
        inputs.formUnion([
            "Œufs brouillés", "Bœuf haché 5 %", "Crème fraîche épaisse", "Pâtes — complètes", "2–3 tranches",
            "Choux-fleurs", "Ail", "Volaille", "  Beurre   d’arachides,  ", "Straße", "Ñoquis", "Çà et là", "Ærø",
            "Kiwi 🥝", "naïve", "Noël", "Häagen-Dazs", "BRIOCHÉS", "jus", "pois", "riz", "maïs", "ananas",
        ])
        return inputs.sorted()
    }

    @Test func normalization() throws {
        let cases = Self.normalizationInputs.map { input in
            [
                "input": input,
                "basic": TextNormalizer.basic(input),
                "singular": TextNormalizer.singular(input),
                "words": TextNormalizer.words(input),
                "without_dashes": TextNormalizer.withoutDashes(input),
            ] as [String: Any]
        }
        try Self.check("normalization", ["about": "TextNormalizer (Swift) : entrée → sorties attendues.", "cases": cases])
    }

    @Test func targets() throws {
        var cases: [[String: Any]] = []
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func add(_ input: ProfileInput) throws {
            var item: [String: Any] = [
                "sex": input.sex.rawValue, "age": input.age, "height_cm": input.heightCm, "weight_kg": input.weightKg,
                "activity": input.activity.rawValue, "goal": input.goal.rawValue,
                "tdee_adjustment_kcal": input.tdeeAdjustmentKcal,
            ]
            if let v = input.proteinPerKg { item["protein_per_kg"] = v }
            if let v = input.fatPerKg { item["fat_per_kg"] = v }
            if let v = input.calorieAdjustment { item["calorie_adjustment"] = v }
            if let v = input.dailyActivity { item["daily_activity"] = v.rawValue }
            if let t = input.training {
                item["training"] = ["sessions_per_week": t.sessionsPerWeek, "minutes_per_session": t.minutesPerSession,
                                    "intensity": t.intensity.rawValue]
            }
            do {
                let targets = try NutritionCalculator.targets(for: input)
                item["targets"] = try JSONSerialization.jsonObject(with: encoder.encode(targets))
            } catch {
                item["error"] = String(describing: error)
            }
            cases.append(item)
        }
        for sex in Sex.allCases {
            for age in [17, 18, 30, 55, 90, 91] {
                for height in [119.0, 150, 175.5, 200, 231] {
                    for weight in [34.0, 42, 70.3, 120, 251] {
                        for activity in ActivityLevel.allCases {
                            for goal in Goal.allCases {
                                try add(ProfileInput(sex: sex, age: age, heightCm: height, weightKg: weight, activity: activity, goal: goal))
                            }
                        }
                    }
                }
            }
        }
        // Réglages manuels, activité détaillée, entraînement, calibration, valeurs hors bornes.
        for protein in [nil, 1.2, 2.4, 3.1] as [Double?] {
            for fat in [nil, 0.6, 1.0, 1.6] as [Double?] {
                for adjustment in [nil, -0.30, -0.15, 0.2, 0.25] as [Double?] {
                    try add(ProfileInput(sex: .female, age: 28, heightCm: 163, weightKg: 58, activity: .light, goal: .cut,
                                         proteinPerKg: protein, fatPerKg: fat, calorieAdjustment: adjustment))
                }
            }
        }
        for daily in DailyActivity.allCases {
            for training in [nil, TrainingLoad(sessionsPerWeek: 0, minutesPerSession: 15, intensity: .light),
                             TrainingLoad(sessionsPerWeek: 4, minutesPerSession: 75, intensity: .intense),
                             TrainingLoad(sessionsPerWeek: 15, minutesPerSession: 60, intensity: .moderate)] {
                for calibration in [0.0, -250, 700, -900] {
                    try add(ProfileInput(sex: .male, age: 35, heightCm: 180, weightKg: 82, activity: .moderate, goal: .bulk,
                                         dailyActivity: daily, training: training, tdeeAdjustmentKcal: calibration))
                }
            }
        }
        // Très petit gabarit : plancher, lipides abaissés, glucides à zéro.
        try add(ProfileInput(sex: .female, age: 70, heightCm: 145, weightKg: 120, activity: .sedentary, goal: .cut, proteinPerKg: 3.0, fatPerKg: 1.5))
        try add(ProfileInput(sex: .female, age: 60, heightCm: 150, weightKg: 40, activity: .sedentary, goal: .cut))
        try Self.check("targets", ["about": "NutritionCalculator.targets (Swift) : profil → cibles ou erreur.", "cases": cases])
    }
}

/// Rapprochement Ciqual, prix, chaîne nutritionnelle (spec 030) : entrées et sorties attendues.
struct SharedPipelineGoldenTests {
    /// Noms d'ingrédients réalistes : produits, aliments Ciqual abrégés, réponses d'exemple, liste courante.
    static var corpus: [String] {
        var names = Set<String>()
        for product in PriceCatalog.shared.productsById.values { names.insert(product.label); names.insert(product.id) }
        for food in FoodCatalog.shared.foods where food.code % 7 == 0 {
            names.insert(food.name.split(separator: ",").prefix(2).joined(separator: " "))
        }
        names.formUnion([
            "Blanc de poulet", "Riz basmati", "Brocolis surgelés", "Flocons d'avoine", "Fromage blanc 0%", "Huile d'olive",
            "Jambon blanc", "Oeufs", "Pommes de terre", "Salade verte", "Skyr nature", "Amandes", "Banane", "Avocat",
            "Pâtes complètes", "Thon en conserve", "Saumon frais", "Lentilles corail", "Pois chiches en boîte", "Tofu ferme",
            "Steak haché 5%", "Lait demi-écrémé", "Yaourt grec", "Courgette", "Poivron rouge", "Oignon jaune", "Ail",
            "Tomates concassées en conserve", "Épinards frais", "Patate douce", "Quinoa", "Semoule", "Pain complet",
            "Beurre de cacahuète", "Miel", "Chocolat noir 70%", "Fruits rouges surgelés", "Mozzarella", "Parmesan râpé",
            "Crème fraîche légère", "Haricots verts", "Carottes râpées", "Concombre", "Kiwi", "Pomme", "Citron",
            "Riz cuit", "Poulet rôti", "Œuf dur", "Compote de pommes sans sucre ajouté", "Lait de coco", "Sauce soja",
            "Moutarde de Dijon", "Vinaigre balsamique", "Coriandre fraîche", "Curry en poudre", "Cumin", "Sel", "Poivre",
            "Whey chocolat", "Banane mûre", "Escalope de dinde", "Filet de cabillaud", "Crevettes cuites décortiquées",
        ])
        return names.filter { !$0.isEmpty }.sorted()
    }

    static func codes(_ outcome: FoodMatcher.Outcome) -> [String: Any] {
        switch outcome {
        case let .confident(food): ["kind": "confident", "codes": [food.code]]
        case let .ambiguous(foods): ["kind": "ambiguous", "codes": foods.map(\.code)]
        case .notFound: ["kind": "not_found", "codes": [Int]()]
        }
    }

    static func round6(_ value: Double) -> Double { (value * 1_000_000).rounded() / 1_000_000 }

    @Test func matching() throws {
        let cases = Self.corpus.map { name in
            [
                "input": name,
                "tokens": FoodMatcher.tokens(name),
                "outcome": Self.codes(FoodMatcher.match(name)),
                "rank": FoodMatcher.rank(name).prefix(5).map { [$0.food.code, Self.round6($0.score)] as [Any] },
            ] as [String: Any]
        }
        try SharedGoldenTests.check("matching", ["about": "FoodMatcher (Swift) : nom → mots, résultat, 5 meilleurs candidats.", "cases": cases])
    }

    static func ingredientJSON(_ i: IngredientDTO) -> [String: Any] {
        var item: [String: Any] = ["name": i.name, "quantity": i.quantity, "unit": i.unit, "aisle": i.aisle.rawValue, "cost_eur": i.costEur]
        if let v = i.unitPriceEur { item["unit_price_eur"] = v }
        if let v = i.pieceG { item["piece_g"] = v }
        if let v = i.foodCode { item["food_code"] = v }
        return item
    }

    static func mealJSON(_ m: MealDTO) -> [String: Any] {
        var item: [String: Any] = [
            "type": m.type.rawValue, "name": m.name, "ingredients": m.ingredients.map(ingredientJSON), "prep_minutes": m.prepMinutes,
            "cost_eur": m.costEur, "kcal": m.kcal, "protein_g": m.proteinG, "carbs_g": m.carbsG, "fat_g": m.fatG,
        ]
        if let v = m.time { item["time"] = v }
        return item
    }

    @Test func pricing() throws {
        let prices = PriceCatalog.shared
        let cases = Self.corpus.map { name -> [String: Any] in
            var item: [String: Any] = ["input": name]
            let plain = IngredientDTO(name: name, quantity: 100, unit: "g", aisle: .epicerie, costEur: 0)
            if let link = prices.purchase(for: plain) { item["purchase"] = [link.product.id, link.edibleYield] as [Any] }
            if case let .confident(food) = FoodMatcher.match(name) {
                item["food_code"] = food.code
                var coded = plain
                coded.foodCode = food.code
                if let link = prices.purchase(for: coded) { item["purchase_coded"] = [link.product.id, link.edibleYield] as [Any] }
                if let p = prices.unitPrice(for: coded, group: food.group) { item["unit_price_g"] = p }
                var piece = coded
                piece.unit = "piece"
                piece.pieceG = 120
                if let p = prices.unitPrice(for: piece, group: food.group) { item["unit_price_piece"] = p }
            }
            if let p = prices.unitPrice(for: plain, group: nil) { item["unit_price_fallback"] = p }
            return item
        }
        let products = prices.productsById.keys.sorted().map { id -> [String: Any] in
            var item: [String: Any] = ["id": id]
            if let food = prices.purchasedFood(productId: id) { item["purchased_food"] = [food.code, food.edibleYield] as [Any] }
            if let smart = prices.smartBuy(productId: id) {
                item["smart_buy"] = ["product_id": smart.productId, "yield": smart.yield, "per_kg": smart.perKg,
                                     "original_per_kg": smart.originalPerKg, "label": smart.product.label] as [String: Any]
            }
            return item
        }
        try SharedGoldenTests.check("pricing", ["about": "PriceCatalog (Swift).", "cases": cases, "products": products])
    }

    /// Générateur pseudo-aléatoire fixe : mêmes repas à chaque export.
    struct Seeded {
        var state: UInt64
        mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state >> 33 }
        mutating func pick<T>(_ list: [T]) -> T { list[Int(next() % UInt64(list.count))] }
    }

    @Test func pipeline() throws {
        var random = Seeded(state: 42)
        let names = Self.corpus
        let units: [(String, Double?)] = [("g", nil), ("g", nil), ("g", nil), ("ml", nil), ("kg", nil), ("piece", 120), ("piece", nil)]
        let types: [MealType] = [.breakfast, .lunch, .snack, .dinner]
        var days: [[String: Any]] = []
        for dayIndex in 0..<60 {
            let meals = types.map { type -> MealDTO in
                let ingredients = (0..<(3 + Int(random.next() % 3))).map { _ -> IngredientDTO in
                    let (unit, pieceG) = random.pick(units)
                    let quantity: Double = switch unit {
                    case "kg": Double(1 + random.next() % 5) / 10
                    case "piece": Double(1 + random.next() % 3)
                    default: Double(10 + random.next() % 25 * 10)
                    }
                    return IngredientDTO(name: random.pick(names), quantity: quantity, unit: unit, aisle: random.pick(Aisle.allCases),
                                         costEur: 0, pieceG: pieceG)
                }
                return MealDTO(type: type, name: "Repas \(dayIndex)-\(type.rawValue)", ingredients: ingredients, steps: [], prepMinutes: 20,
                               costEur: 0, kcal: 500, proteinG: 30, carbsG: 50, fatG: 15, prepSessionRef: nil)
            }
            let targets = MacroTotals(kcal: Double(1600 + Int(random.next() % 1400)), proteinG: Double(100 + Int(random.next() % 90)),
                                      carbsG: Double(120 + Int(random.next() % 200)), fatG: Double(45 + Int(random.next() % 50)))
            let resolver = NutritionResolver(cache: InMemoryFoodMatchCache())
            var verified: [Bool] = []
            // Unités normalisées comme par la validation (kg → g), puis chaîne de `PlanGenerator.finish`.
            let normalized = meals.map { meal -> MealDTO in
                AIOutputValidator.validate(meal: meal, constraints: GenerationConstraints(
                    targets: targets, mealsPerDay: 4, maxPrepMinutes: 120, weeklyBudgetEur: 500, budgetTolerance: 0.1,
                    batchCooking: false, allergies: [], excludedFoods: []
                )).sanitized ?? meal
            }
            let resolved = normalized.map { meal -> MealDTO in
                let first = resolver.resolve(meal)
                let snapped = WholeProduce.snap(first.meal)
                let result = snapped.ingredients == first.meal.ingredients ? first : resolver.resolve(snapped, keepCodes: true)
                verified.append(result.verified)
                return result.meal
            }
            let adjusted = PortionAdjuster.adjust(resolved, to: targets, resolver: resolver)
            let withoutOil = PortionAdjuster.adjust(resolved, to: targets, resolver: resolver, oil: nil)
            days.append([
                "targets": ["kcal": targets.kcal, "protein_g": targets.proteinG, "carbs_g": targets.carbsG, "fat_g": targets.fatG],
                "input": normalized.map(Self.mealJSON),
                "resolved": resolved.map(Self.mealJSON),
                "verified": verified,
                "adjusted": adjusted.map(Self.mealJSON),
                "adjusted_without_oil": withoutOil.map(Self.mealJSON),
                "needs_regeneration": Totals.needsRegeneration(Totals.planned(adjusted), targets: targets),
            ])
        }
        try SharedGoldenTests.check("pipeline", ["about": "Résolution Ciqual, pièces entières, portions ajustées (Swift).", "days": days])
    }
}
