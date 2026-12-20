// Lecture des fichiers de référence JSON : formes connues, conversions forcées voulues (échec = test rouge).
// swiftlint:disable force_cast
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
            // Espaces insécables (texte français) autour des tirets.
            "Pâtes\u{00A0}— complètes", "Riz —\u{202F}basmati", "2\u{202F}–\u{202F}3 tranches", "Poulet\u{00A0}–\u{00A0}riz",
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
        if let v = m.prepSessionRef { item["prep_session_ref"] = v }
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

/// Validation des réponses de l'IA (spec 030) : réponses bruitées, contraintes variées, issues et résultat attendus.
struct SharedValidatorGoldenTests {
    static func issueJSON(_ issue: ValidationIssue) -> [String: Any] {
        let mirror = Mirror(reflecting: issue)
        guard let child = mirror.children.first, let name = child.label else { return ["case": "\(issue)", "args": [Any]()] }
        let payload = Mirror(reflecting: child.value)
        let values: [Any] = payload.displayStyle == .tuple ? payload.children.map(\.value) : [child.value]
        return ["case": name, "args": values]
    }

    static func resultJSON<T>(_ result: ValidationResult<T>, sanitized: Any?) -> [String: Any] {
        var item: [String: Any] = [
            "fatal": result.fatal.map(issueJSON), "corrected": result.corrected.map(issueJSON), "warnings": result.warnings.map(issueJSON),
        ]
        if let sanitized { item["sanitized"] = sanitized }
        return item
    }

    static func dayJSON(_ day: DayPlanDTO) -> [String: Any] {
        ["day_offset": day.dayOffset, "meals": day.meals.map { meal -> [String: Any] in
            var item = SharedPipelineGoldenTests.mealJSON(meal)
            if let ref = meal.prepSessionRef { item["prep_session_ref"] = ref }
            return item
        }]
    }

    /// Un cas du jeu « validation » : semaine, premier jour (`strict` : liens de session inconnus refusés), premier repas.
    static func validationCase(week: WeekPlanDTO, constraints: GenerationConstraints, strict: Bool) -> [String: Any] {
        let days = week.days
        let sessions = week.prepSessions
        let weekResult = AIOutputValidator.validate(week: week, constraints: constraints)
        let first = days[0]
        let dayResult = AIOutputValidator.validate(day: first, constraints: constraints, expectedOffset: first.dayOffset,
                                                   prepSessionIndexes: Set(sessions.map(\.index)), strictPrepRefs: strict)
        let mealResult = AIOutputValidator.validate(meal: first.meals[0], constraints: constraints, expectedType: .dinner)
        var constraintJSON: [String: Any] = [
            "targets": ["kcal": constraints.targets.kcal, "protein_g": constraints.targets.proteinG, "carbs_g": constraints.targets.carbsG,
                        "fat_g": constraints.targets.fatG],
            "meals_per_day": constraints.mealsPerDay, "max_prep_minutes": constraints.maxPrepMinutes,
            "weekly_budget_eur": constraints.weeklyBudgetEur, "budget_tolerance": constraints.budgetTolerance,
            "batch_cooking": constraints.batchCooking, "allergies": constraints.allergies, "excluded_foods": constraints.excludedFoods,
            "owned_supplements": constraints.ownedSupplements, "enforce_variety": constraints.enforceVariety,
            "diets": constraints.diets.map(\.rawValue), "day_count": constraints.dayCount,
        ]
        if let v = constraints.costLimitEur { constraintJSON["cost_limit_eur"] = v }
        if let w = constraints.eatingWindow { constraintJSON["eating_window"] = [w.startMinutes, w.endMinutes] }
        if let s = constraints.dayStructure { constraintJSON["day_structure"] = s.map { [$0.type.rawValue, $0.minutes] as [Any] } }
        return [
            "constraints": constraintJSON,
            "week": ["prep_sessions": sessions.map { ["index": $0.index, "day_offset": $0.dayOffset, "title": $0.title,
                                                      "duration_minutes": $0.durationMinutes] as [String: Any] },
                     "days": days.map(Self.dayJSON)] as [String: Any],
            "strict_prep_refs": strict,
            "week_result": Self.resultJSON(weekResult, sanitized: weekResult.sanitized.map { week in
                ["prep_sessions": week.prepSessions.map(\.index), "days": week.days.map(Self.dayJSON)] as [String: Any]
            }),
            "day_result": Self.resultJSON(dayResult, sanitized: dayResult.sanitized.map(Self.dayJSON)),
            "meal_result": Self.resultJSON(mealResult, sanitized: mealResult.sanitized.map(SharedPipelineGoldenTests.mealJSON)),
        ]
    }

    /// Cas que le tirage aléatoire ne produit pas : coût absurde, complément possédé.
    static func targetedValidationCases() -> [[String: Any]] {
        func meal(_ type: MealType, _ name: String, cost: Double, ingredients: [IngredientDTO]) -> MealDTO {
            MealDTO(
                type: type, name: name, ingredients: ingredients, steps: [], prepMinutes: 15, costEur: cost,
                kcal: 4 * 40 + 4 * 60 + 9 * 15, proteinG: 40, carbsG: 60, fatG: 15, prepSessionRef: nil, time: nil
            )
        }
        let rice = IngredientDTO(name: "Riz basmati", quantity: 80, unit: "g", aisle: .epicerie, costEur: 0.3)
        let chicken = IngredientDTO(name: "Blanc de poulet", quantity: 150, unit: "g", aisle: .viandePoisson, costEur: 1.8)
        let whey = IngredientDTO(name: "Whey protéine vanille", quantity: 30, unit: "g", aisle: .epicerie, costEur: 1.2)
        let types: [MealType] = [.breakfast, .lunch, .snack, .dinner]
        func week(days: Int, cost: Double, snack: [IngredientDTO] = []) -> WeekPlanDTO {
            WeekPlanDTO(prepSessions: [], days: (0..<days).map { offset in
                DayPlanDTO(dayOffset: offset, meals: types.enumerated().map { index, type in
                    meal(type, "Plat ciblé \(offset)-\(index)", cost: cost,
                         ingredients: type == .snack && !snack.isEmpty ? snack : [rice, chicken])
                })
            })
        }
        func constraints(budget: Double, owned: [String] = []) -> GenerationConstraints {
            var c = GenerationConstraints(
                targets: MacroTotals(kcal: 2200, proteinG: 160, carbsG: 240, fatG: 60), mealsPerDay: 4, maxPrepMinutes: 45,
                weeklyBudgetEur: budget, budgetTolerance: 0.1, batchCooking: false, allergies: [], excludedFoods: [],
                costLimitEur: nil, ownedSupplements: owned
            )
            c.dayCount = 2
            c.enforceVariety = false
            return c
        }
        return [
            // Coût de la semaine plus de 3 fois au-dessus du plafond : réponse rejetée.
            validationCase(week: week(days: 2, cost: 40), constraints: constraints(budget: 30), strict: true),
            // Complément possédé dans un repas : son coût retiré.
            validationCase(week: week(days: 2, cost: 3, snack: [whey]), constraints: constraints(budget: 60, owned: ["whey"]), strict: false),
        ]
    }

    /// Avertissements de budget avec stock gardé (FR-2723) : la validation ne les produit pas seule.
    static func budgetWarningCases() -> [[String: Any]] {
        // swiftlint:disable:next large_tuple
        let inputs: [(cost: Double, budget: Double, tolerance: Double, stock: Double)] = [
            (70, 60, 0.1, 5), (70, 60, 0.1, 2), (64, 60, 0.1, 3), (55, 60, 0.1, 10), (66.01, 60, 0.1, 0.01), (80.4, 50, 0.2, 21.37),
        ]
        return inputs.map { input in
            let constraints = GenerationConstraints(
                targets: MacroTotals(kcal: 2200, proteinG: 160, carbsG: 240, fatG: 60), mealsPerDay: 4, maxPrepMinutes: 45,
                weeklyBudgetEur: input.budget, budgetTolerance: input.tolerance, batchCooking: false, allergies: [], excludedFoods: [],
                costLimitEur: nil, ownedSupplements: []
            )
            return [
                "cost_eur": input.cost, "weekly_budget_eur": input.budget, "budget_tolerance": input.tolerance, "stock_eur": input.stock,
                "warnings": AIOutputValidator.budgetWarnings(cost: input.cost, constraints: constraints, stockEur: input.stock)
                    .map(Self.issueJSON),
            ] as [String: Any]
        }
    }

    @Test func validation() throws {
        var random = SharedPipelineGoldenTests.Seeded(state: 7)
        let names = SharedPipelineGoldenTests.corpus
        let units = ["g", "g", "g", "kg", "cl", "L", "ml", "pièces", "pcs", "piece", "tasse", "G", "gr."]
        let types: [MealType] = [.breakfast, .lunch, .snack, .dinner]
        let dishes = ["Poulet riz brocolis", "Pâtes au thon", "Bowl saumon", "Omelette", "Salade composée", "Chili sin carne"]
        let times = ["08:00", "12:30", "16:30", "19:30", "7:30", "25:00", "midi", "13:05", nil] as [String?]
        let allergyPool = [[], [], ["Lait"], ["Gluten"], ["Fruits à coque", "Arachide"], ["Poisson"], ["Œufs"], ["kiwi"]]
        let dietPool: [[Diet]] = [[], [], [.vegetarian], [.vegan], [.kosher], [.glutenFree], [.halal, .lactoseFree], [.pescatarian]]
        var cases: [[String: Any]] = []
        for caseIndex in 0..<200 {
            // Un cas sur deux propre : semaine acceptée, budgets, répétitions et sessions vérifiés.
            let noisy = caseIndex % 2 == 1
            func noise(_ odds: UInt64) -> Bool { noisy && random.next() % odds == 0 }
            let dayCount = 1 + Int(random.next() % 7)
            let mealsPerDay = 3 + Int(random.next() % 2)
            let batch = random.next() % 4 == 0
            var days: [DayPlanDTO] = []
            for offset in 0..<dayCount {
                let count = noise(15) ? mealsPerDay + 1 : mealsPerDay
                let meals = (0..<count).map { index -> MealDTO in
                    let ingredients = (0..<(1 + Int(random.next() % 4))).map { _ -> IngredientDTO in
                        let unit = noisy ? random.pick(units) : random.pick(["g", "g", "kg", "ml", "piece"])
                        var quantity = Double(1 + random.next() % 30) * (unit == "kg" || unit == "L" ? 0.05 : unit.hasPrefix("p") ? 0.1 : 10)
                        if noise(40) { quantity = random.next() % 2 == 0 ? 0 : 5000 }
                        return IngredientDTO(
                            name: random.pick(names), quantity: quantity, unit: unit, aisle: random.pick(Aisle.allCases),
                            costEur: random.next() % 10 == 0 ? Double(random.next() % 300) / 100 : 0,
                            unitPriceEur: random.next() % 6 == 0 ? Double(random.next() % (noisy ? 1500 : 500)) / 10 : nil,
                            pieceG: unit.hasPrefix("p") ? Double(random.next() % (noisy ? 2000 : 300) + 20) : nil
                        )
                    }
                    let protein = Double(random.next() % 60)
                    let carbs = Double(random.next() % 90)
                    let fat = Double(random.next() % 35)
                    let exact = 4 * protein + 4 * carbs + 9 * fat
                    return MealDTO(
                        type: index < types.count ? types[index] : .snack,
                        name: noise(12) ? "  " : (random.next() % 3 == 0 ? random.pick(dishes) : "Plat \(caseIndex)-\(offset)-\(index)"),
                        ingredients: noise(30) ? [] : ingredients, steps: [],
                        prepMinutes: noise(20) ? 200 : Int(random.next() % 45),
                        costEur: Double(random.next() % 800) / 100, kcal: random.next() % 4 == 0 ? exact * 1.3 : exact,
                        proteinG: noise(50) ? -1 : protein, carbsG: carbs, fatG: fat,
                        prepSessionRef: batch && random.next() % 3 == 0 ? Int(random.next() % 3) : nil,
                        time: noisy ? random.pick(times) : random.pick(["08:00", "12:30", "16:30", "19:30", nil] as [String?])
                    )
                }
                days.append(DayPlanDTO(dayOffset: noise(25) ? offset + 1 : offset, meals: meals))
            }
            let sessions = batch ? (0..<(noisy ? Int(random.next() % 3) : 1 + Int(random.next() % 2))).map {
                PrepSessionDTO(index: $0, dayOffset: Int(random.next() % UInt64(dayCount)), title: "Session \($0)", durationMinutes: 90, steps: [])
            } : []
            var constraints = GenerationConstraints(
                targets: MacroTotals(kcal: Double(1500 + random.next() % 1500), proteinG: 140, carbsG: 200, fatG: 70),
                mealsPerDay: mealsPerDay, maxPrepMinutes: 45 + Int(random.next() % 60), weeklyBudgetEur: Double(30 + random.next() % 90),
                budgetTolerance: Double(random.next() % 21) / 100, batchCooking: batch, allergies: noisy ? random.pick(allergyPool) : [],
                excludedFoods: noise(4) ? [random.pick(["thon", "brocoli", "riz", "oeuf", "banane"])] : [],
                costLimitEur: random.next() % 5 == 0 ? Double(random.next() % 40) : nil,
                ownedSupplements: random.next() % 6 == 0 ? ["whey"] : []
            )
            constraints.diets = noisy ? random.pick(dietPool) : []
            constraints.dayCount = dayCount
            if random.next() % 4 == 0 { constraints.eatingWindow = EatingWindow(startMinutes: 11 * 60 + Int(random.next() % 90), endMinutes: 19 * 60) }
            if random.next() % 4 == 0 { constraints.dayStructure = DayStructure.suggested(count: mealsPerDay, window: constraints.eatingWindow) }
            if random.next() % 5 == 0 { constraints.enforceVariety = false }
            let week = WeekPlanDTO(prepSessions: sessions, days: days)
            cases.append(Self.validationCase(week: week, constraints: constraints, strict: caseIndex % 2 == 0))
        }
        cases += Self.targetedValidationCases()
        try SharedGoldenTests.check("validation", [
            "about": "AIOutputValidator (Swift) : semaine, premier jour, premier repas ; avertissements de budget avec stock.",
            "cases": cases, "budget_warning_cases": Self.budgetWarningCases(),
        ])
    }
}

/// Liste de courses (spec 030) : semaines du jeu « pipeline », restes, compléments possédés, achats malins acceptés.
struct SharedShoppingGoldenTests {
    static func ingredient(_ o: [String: Any]) -> IngredientDTO {
        IngredientDTO(
            name: o["name"] as! String, quantity: (o["quantity"] as! NSNumber).doubleValue, unit: o["unit"] as! String,
            aisle: Aisle(rawValue: o["aisle"] as! String)!, costEur: (o["cost_eur"] as! NSNumber).doubleValue,
            unitPriceEur: (o["unit_price_eur"] as? NSNumber)?.doubleValue, pieceG: (o["piece_g"] as? NSNumber)?.doubleValue,
            foodCode: o["food_code"] as? Int
        )
    }

    static func lineJSON(_ l: ShoppingLine) -> [String: Any] {
        ["key": l.key, "name": l.name, "total": l.totalQuantity, "unit": l.unit.rawValue, "aisle": l.aisle.rawValue, "cost_eur": l.costEur,
         "from_pantry": l.fromPantry]
    }

    @Test func shopping() throws {
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: SharedGoldenTests.root.appending(path: "pipeline.json"))) as! [String: Any]
        let days = file["days"] as! [[String: Any]]
        let prices = PriceCatalog.shared
        let smart = prices.productsById.keys.filter { prices.smartBuy(productId: $0) != nil }.sorted()
        var weeks: [[String: Any]] = []
        for start in stride(from: 0, to: days.count, by: 6) {
            let ingredients = days[start..<min(start + 6, days.count)].flatMap { day in
                (day["adjusted"] as! [[String: Any]]).flatMap { ($0["ingredients"] as! [[String: Any]]).map(Self.ingredient) }
            }
            let owned = start % 12 == 0 ? ["whey", "huile"] : []
            let first = ShoppingListBuilder.build(from: ingredients, owned: owned, accepted: [])
            let pantry = ShoppingListBuilder.leftovers(first).prefix(4).map { $0 }
            let accepted = Set(smart.enumerated().filter { $0.offset % 2 == start / 6 % 2 }.map(\.element))
            let lines = ShoppingListBuilder.build(from: ingredients, owned: owned, pantry: pantry, accepted: accepted)
            let summary = ShoppingListBuilder.summary(lines)
            // Stock suivant (FR-2722) : stock reporté non utilisé plus restes des lignes cochées (une sur deux).
            // Conservation (FR-2723) : stock reçu acheté 7 jours plus tôt, stock suivant gardé jusqu'à 6, 13 et 30 jours.
            let stock = ShoppingListBuilder.stockAfter(
                lines: lines, bought: lines.enumerated().filter { $0.offset % 2 == 0 }.map(\.element),
                carried: pantry.map { StockItem(ingredient: $0, boughtDay: 93) }, declared: Array(pantry.prefix(1)),
                boughtDay: 100, accepted: accepted
            )
            weeks.append([
                "stock_after": stock.map { ["ingredient": SharedPipelineGoldenTests.ingredientJSON($0.ingredient), "bought_day": $0.boughtDay] },
                "usable": [106, 113, 130].map { last in
                    ShoppingListBuilder.usable(stock, through: last, accepted: accepted).map(\.ingredient.name)
                },
                "keeps": lines.map {
                    ShoppingListBuilder.packing(key: $0.key, quantity: $0.totalQuantity, unit: $0.unit, accepted: accepted).keepsDays
                },
                "ingredients": ingredients.map(SharedPipelineGoldenTests.ingredientJSON), "owned": owned,
                "accepted": accepted.sorted(), "pantry": pantry.map(SharedPipelineGoldenTests.ingredientJSON),
                "first": first.map(Self.lineJSON),
                "lines": lines.map(Self.lineJSON),
                "packings": lines.map { line -> [String: Any] in
                    let p = ShoppingListBuilder.packing(key: line.key, quantity: line.totalQuantity, unit: line.unit, accepted: accepted)
                    return ["packs": p.packs.map { [$0.size, $0.count] as [Any] }, "bought": p.bought, "leftover": p.leftover,
                            "perishable": p.perishable, "leftover_value": p.leftoverValue,
                            "loose_pieces": p.loosePieces.map { $0 as Any } ?? NSNull(), "cost": p.costEur.map { $0 as Any } ?? NSNull()]
                },
                "summary": ["checkout": summary.checkoutEur, "kept": summary.keptEur, "wasted": summary.wastedEur],
            ])
        }
        try SharedGoldenTests.check("shopping", ["about": "ShoppingListBuilder (Swift).", "weeks": weeks])
    }
}

/// Messages envoyés à l'IA (spec 030) : arguments et sorties de `PromptBuilder` sur des préférences variées.
struct SharedPromptsGoldenTests {
    static func json(_ text: String) -> Any { (try? JSONSerialization.jsonObject(with: Data(text.utf8))) ?? text }

    static func encoded(_ value: some Encodable) -> Any {
        json(String(data: (try? AIResponseDecoder.encoder.encode(value)) ?? Data(), encoding: .utf8) ?? "{}")
    }

    @Test func prompts() throws {
        var random = SharedPipelineGoldenTests.Seeded(state: 99)
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: SharedGoldenTests.root.appending(path: "pipeline.json"))) as! [String: Any]
        let pipelineDays = file["days"] as! [[String: Any]]
        let supplements = [
            OwnedSupplement(name: "Whey", info: SupplementInfo(servingG: 30, kcalPerServing: 120, proteinPerServingG: 24, carbsPerServingG: 3, fatPerServingG: 1.5, flavor: "chocolat")),
            OwnedSupplement(name: "Créatine", info: SupplementInfo(doseAmount: 5, doseUnit: .g, dosesPerDay: 1)),
            OwnedSupplement(name: "Oméga-3", info: SupplementInfo(doseAmount: 2.5, doseUnit: .gelule)),
        ]
        var cases: [[String: Any]] = []
        for index in 0..<40 {
            let day = pipelineDays[index % pipelineDays.count]
            let meals = (day["adjusted"] as! [[String: Any]]).map { o -> MealDTO in
                MealDTO(
                    type: MealType(rawValue: o["type"] as! String)!, name: o["name"] as! String,
                    ingredients: (o["ingredients"] as! [[String: Any]]).map(SharedShoppingGoldenTests.ingredient), steps: [],
                    prepMinutes: o["prep_minutes"] as! Int, costEur: (o["cost_eur"] as! NSNumber).doubleValue,
                    kcal: (o["kcal"] as! NSNumber).doubleValue, proteinG: (o["protein_g"] as! NSNumber).doubleValue,
                    carbsG: (o["carbs_g"] as! NSNumber).doubleValue, fatG: (o["fat_g"] as! NSNumber).doubleValue, prepSessionRef: nil,
                    time: o["time"] as? String
                )
            }
            var preferences = PromptPreferences(
                mealsPerDay: 3 + Int(random.next() % 3), maxPrepMinutes: 20 + Int(random.next() % 40), weeklyBudgetEur: Double(40 + random.next() % 60) + 0.5,
                budgetTolerance: Double(random.next() % 21) / 100, allergies: index % 3 == 0 ? ["Lait (lait, fromage, etc.)"] : [],
                dislikedFoods: index % 4 == 0 ? ["thon"] : [], likedFoods: ["poulet", "riz"], equipment: index % 2 == 0 ? ["Four", "Airfryer"] : [],
                batchCooking: index % 5 == 0, ingredientAvailability: IngredientAvailability.allCases[index % 3],
                ownedSupplements: index % 2 == 0 ? supplements : []
            )
            if index % 3 == 1 { preferences.trainingTime = "18:30"; preferences.trainingSessionsPerWeek = 4 }
            if index % 4 == 2 { preferences.eatingWindow = "12:00-20:00" }
            if index % 5 == 3 { preferences.diets = [.vegetarian, .glutenFree] }
            if index % 6 == 4 { preferences.language = "en" }
            if index % 7 == 5 { preferences.dayStructure = DayStructure.classic.map { PromptSlot(type: $0.type, time: $0.time) } }
            let targets = MacroTotals(kcal: Double(1600 + random.next() % 1200) + 0.5, proteinG: 150.5, carbsG: 210.4, fatG: 70.6)
            let goal = Goal.allCases[index % 3]
            let feedback = PromptBuilder.overBudgetFeedback(
                costEur: 71.4 + Double(index), ceilingEur: 61.6, expensive: Array(meals.flatMap(\.ingredients).sorted { $0.costEur > $1.costEur }.prefix(3))
            )
            let pantry = Array(meals.first?.ingredients.prefix(2) ?? [])
            let session = PrepSessionDTO(index: 0, dayOffset: 1, title: "Session", durationMinutes: 90, steps: ["Cuire", "Refroidir"])
            cases.append([
                "preferences": Self.encoded(preferences),
                "targets": ["kcal": targets.kcal, "protein_g": targets.proteinG, "carbs_g": targets.carbsG, "fat_g": targets.fatG],
                "goal": goal.rawValue,
                "meals": meals.map(SharedPipelineGoldenTests.mealJSON),
                "week": Self.json(PromptBuilder.weekInput(targets: targets, goal: goal, preferences: preferences, feedback: index % 2 == 0 ? feedback : nil,
                                                          pantry: pantry, recipes: Array(meals.prefix(index % 3)), dayCount: 1 + index % 7)),
                "day": Self.json(PromptBuilder.dayInput(targets: targets, goal: goal, preferences: preferences, dayOffset: index % 7,
                                                        avoidMealNames: meals.map(\.name), costLimitEur: 9.004 + Double(index),
                                                        feedback: PromptBuilder.budgetRefusalFeedback(reason: "Budget serré"), pantry: pantry,
                                                        recipes: Array(meals.prefix(1)))),
                "replace": Self.json(PromptBuilder.replaceMealInput(targets: targets, goal: goal, preferences: preferences, dayOffset: 2,
                                                                    existingDayMeals: meals, mealTypeToReplace: .lunch, avoidMealNames: ["Riz au thon"],
                                                                    costLimitEur: 3.333, feedback: feedback,
                                                                    cravings: index % 2 == 0 ? [.spicy, .noCooking] : [])),
                "recipe": Self.json(PromptBuilder.recipeInput(meal: meals[index % meals.count], supplementDoses: ["Créatine : 5 g"], preferences: preferences)),
                "prep_session": Self.json(PromptBuilder.prepSessionInput(
                    session: session,
                    // Second repas : riz cuit le jour J (FR-3313).
                    meals: meals.prefix(2).enumerated().map {
                        .init(dayOffset: 1 + $0.offset, label: "jour \($0.offset)", meal: $0.element, riceSameDay: $0.offset == 1)
                    },
                    householdPortions: 1.75, preferences: preferences
                )),
                "off_target_feedback": PromptBuilder.offTargetFeedback(totals: Totals.planned(meals), targets: targets),
                "over_budget_feedback": feedback,
                "variety_feedback": PromptBuilder.varietyFeedback([["poulet", "riz"], ["thon", "pâtes"]]),
                "week_over_budget_feedback": PromptBuilder.weekOverBudgetFeedback(
                    weekCostEur: 88.456, budgetEur: 60, mealCostEur: 7.1,
                    drop: meals.flatMap(\.ingredients).prefix(2).map(\.name), weekIngredients: meals.flatMap(\.ingredients).map(\.name)
                ),
            ])
        }
        let questions = [FoodQuestion(index: 0, name: "Riz basmati", candidates: [.init(code: 9100, name: "Riz basmati, cru")])]
        try SharedGoldenTests.check("prompts", [
            "about": "PromptBuilder (Swift) : arguments et entrées JSON / retours attendus.", "cases": cases,
            "food_match": ["questions": [["index": 0, "name": "Riz basmati", "candidates": [["code": 9100, "name": "Riz basmati, cru"]]]],
                           "input": Self.json(PromptBuilder.foodMatchInput(questions))],
        ])
    }
}

/// Lecture des réponses de l'IA (spec 030) : `AIResponseDecoder` et `LiveMeals` sur les fixtures et leurs variantes.
struct SharedDecodingGoldenTests {
    static func outcome<T: Encodable>(_ body: () throws(AIError) -> T) -> [String: Any] {
        do {
            return ["ok": SharedPromptsGoldenTests.encoded(try body())]
        } catch let .infeasible(reason) {
            return ["infeasible": reason]
        } catch {
            return ["error": "invalid_output"]
        }
    }

    static func liveJSON(_ meal: LiveMeal) -> [String: Any] {
        var item: [String: Any] = ["day": meal.day, "name": meal.name]
        if let v = meal.type { item["type"] = v.rawValue }
        if let v = meal.kcal { item["kcal"] = v }
        if let v = meal.time { item["time"] = v }
        return item
    }

    @Test func decoding() throws {
        func fixture(_ name: String) throws -> String { String(decoding: try Fixture.data(name), as: UTF8.self) }
        // Fixture compactée sur une ligne (« , » suivie d'une espace) pour que les variantes ci-dessous s'appliquent.
        let week = try fixture("valid_week").replacingOccurrences(of: #",\n\s*"#, with: ", ", options: .regularExpression)
            .replacingOccurrences(of: #"\n\s*"#, with: "", options: .regularExpression)
        let day = try fixture("valid_day"), meal = try fixture("valid_meal")
        var inputs: [(String, String)] = []
        for name in ["valid_week", "infeasible_week", "missing_field_week", "truncated_week", "unknown_enum_week"] {
            inputs.append(("week", try fixture(name)))
        }
        inputs += [
            ("day", day), ("meal", meal),
            ("week", week.replacingOccurrences(of: "Porridge", with: "Porridge — maison 2–3 min")),
            ("week", week.replacingOccurrences(of: #""infeasible": null"#, with: #""infeasible": "  ""#)),
            ("week", week.replacingOccurrences(of: #""infeasible": null"#, with: #""infeasible": " Trop cher — vraiment ""#)),
            ("week", week.replacingOccurrences(of: #""infeasible": null, "#, with: #""extra": {"a": [1, 2]}, "#)),
            ("week", week.replacingOccurrences(of: #""prep_minutes": 5"#, with: #""prep_minutes": 5.0"#)),
            ("week", week.replacingOccurrences(of: #", "cost_eur": 1.25"#, with: "")),
            ("week", week.replacingOccurrences(of: #""cost_eur": 1.25"#, with: #""cost_eur": null"#)),
            ("week", week.replacingOccurrences(of: #""steps": ["Préparer les ingrédients.", "Assembler et servir."], "#, with: "")),
            ("week", week.replacingOccurrences(of: #""steps": ["Préparer les ingrédients.", "Assembler et servir."]"#, with: #""steps": null"#)),
            ("week", week.replacingOccurrences(of: #""unit": "piece", "aisle": "fruits_legumes", "cost_eur": 0.25"#,
                                               with: #""unit": "piece", "aisle": "fruits_legumes", "piece_g": 120, "food_code": 13005, "unit_price_eur": 0.3"#)),
            ("week", week.replacingOccurrences(of: #""prep_sessions": []"#,
                                               with: #""prep_sessions": [{"index": 0, "day_offset": 0, "title": "Batch — dimanche", "duration_minutes": 90, "steps": ["Cuire le riz"]}]"#)),
            ("week", week.replacingOccurrences(of: #""prep_sessions": []"#,
                                               with: #""prep_sessions": [{"index": 0, "day_offset": 0, "title": "Batch", "duration_minutes": 90}]"#)),
            ("week", week.replacingOccurrences(of: #""prep_sessions": [], "#, with: "")),
            ("week", week.replacingOccurrences(of: #""kcal": 495"#, with: #""kcal": "495""#)),
            ("week", week.replacingOccurrences(of: #""type": "breakfast""#, with: #""type": null"#)),
            ("week", "{}"), ("week", ""), ("week", "pas du json"),
            // Réponse compacte : ingrédients en lignes « nom | quantité unité » (rayon déduit).
            ("meal", #"{"infeasible": null, "meal": {"type": "lunch", "name": "Poulet riz", "ingredients": ["#
                + #""Blanc de poulet cru | 150 g", "Riz basmati cru | 80,5 g", "Œuf | 2 piece (60 g)", "Banane | 1 pièce", "#
                + #""Lait demi-écrémé | 200 ml", "Haricots verts surgelés | 150 g"], "prep_minutes": 15, "kcal": 700, "#
                + #""protein_g": 50, "carbs_g": 70, "fat_g": 15, "prep_session_ref": null, "time": "12:30"}}"#),
            ("meal", #"{"infeasible": null, "meal": {"type": "lunch", "name": "Poulet", "ingredients": ["Poulet 150 g"], "#
                + #""prep_minutes": 15, "kcal": 700, "protein_g": 50, "carbs_g": 70, "fat_g": 15, "prep_session_ref": null, "time": null}}"#),
            ("day", #"{"infeasible": "Aucun repas possible", "day": null}"#),
            ("day", #"{"infeasible": null, "day": {"day_offset": 2, "meals": []}}"#),
            ("meal", #"{"infeasible": "Allergie"}"#),
            ("recipe", #"{"steps": ["  Couper — finement ", "", "   ", "Cuire 2–3 min"]}"#),
            ("recipe", #"{"steps": ["", "  "]}"#),
            ("recipe", #"{"steps": []}"#),
            ("recipe", #"{"infeasible": "Impossible", "steps": ["a"]}"#),
            ("prep_session", #"{"duration_minutes": 75, "steps": [" Cuire ", ""], "meals": [{"index": 0, "steps": ["  Portionner", ""]}, {"index": 1, "steps": []}]}"#),
            ("prep_session", #"{"duration_minutes": 75, "steps": [" "], "meals": []}"#),
            ("prep_session", #"{"duration_minutes": 75, "steps": ["a"]}"#),
            ("food_choices", #"{"matches": [{"index": 0, "code": 13005}, {"index": 1, "code": null}, {"index": 2}]}"#),
            ("food_choices", #"{"matches": []}"#),
            ("food_choices", #"{"matches": [{"code": 1}]}"#),
        ]
        for (offset, input) in inputs.enumerated() where input.0 == "week" && offset > 7 && input.1.count > 100 {
            #expect(input.1 != week, "variante \(offset) sans effet")
        }
        let cases: [[String: Any]] = inputs.map { kind, text in
            let data = Data(text.utf8)
            let result: [String: Any] = switch kind {
            case "week": Self.outcome { () throws(AIError) in try AIResponseDecoder.decodeWeek(data) }
            case "day": Self.outcome { () throws(AIError) in try AIResponseDecoder.decodeDay(data) }
            case "meal": Self.outcome { () throws(AIError) in try AIResponseDecoder.decodeMeal(data) }
            case "recipe": Self.outcome { () throws(AIError) in try AIResponseDecoder.decodeRecipe(data) }
            case "prep_session": Self.outcome { () throws(AIError) in
                let r = try AIResponseDecoder.decodePrepSession(data)
                return PrepSessionEcho(durationMinutes: r.durationMinutes, steps: r.steps, meals: r.meals.map { .init(index: $0.index, steps: $0.steps) })
            }
            default: Self.outcome { () throws(AIError) in try AIResponseDecoder.decodeFoodChoices(data) }
            }
            return ["kind": kind, "input": text, "result": result]
        }

        // Flux : texte entier, préfixes, et lecture incrémentale par morceaux de tailles variées.
        let streams = [
            week, day, week.replacingOccurrences(of: "Porridge", with: "Pörridge 🥣 \\\"maison\\\" é"),
            #"{"prep_sessions":[],"days":[{"day_offset":0,"meals":[{"type":"breakfast","kcal":495,"name":"Porridge","time":"08:00"},"#
                + #"{"name":"Poulet riz","ingredients":[{"name":"Riz","quantity":80}],"kcal":653.5,"type":"lunch"}]},"#
                + #"{"day_offset":1,"meals":[{"type":"dinner","name":"Dahl","kcal":-4.5e2,"time":"20:00"},{"type":"snack","name":"Skyr"#,
            #"{"infeasible":null,"prep_sessions":[],"days":[{"day_offset":0,"meals":[{"type":"lunch","name":"Poulet riz","#
                + #""ingredients":["Riz basmati cru | 80 g","Œuf | 2 piece (60 g)"],"prep_minutes":15,"kcal":650,"time":"12:30"},"#
                + #"{"type":"dinner","name":"Dahl [maison]","ingredients":["Lentilles | 70 g","Riz | 6"#,
        ]
        var live: [[String: Any]] = []
        for text in streams {
            var prefixes: [[String: Any]] = []
            for fraction in [0.1, 0.33, 0.5, 0.77, 1.0] {
                let prefix = String(text.prefix(Int(Double(text.count) * fraction)))
                prefixes.append(["length": prefix.unicodeScalars.count, "meals": LiveMeals.meals(in: prefix).map(Self.liveJSON)])
            }
            var reads: [[String: Any]] = []
            for size in [1, 7, 37, 211] {
                let reader = LiveMeals.Reader()
                var cut = text.startIndex
                var counts: [Int] = []
                var last: [LiveMeal] = []
                while cut < text.endIndex {
                    cut = text.index(cut, offsetBy: size, limitedBy: text.endIndex) ?? text.endIndex
                    last = reader.read(String(text[..<cut]))
                    counts.append(last.count)
                }
                reads.append(["chunk": size, "counts": counts, "meals": last.map(Self.liveJSON)])
            }
            live.append(["text": text, "prefixes": prefixes, "reads": reads])
        }
        try SharedGoldenTests.check("decoding", ["about": "AIResponseDecoder et LiveMeals (Swift). Préfixes en scalaires Unicode ; lectures par morceaux de caractères.",
                                                "cases": cases, "live": live])
    }
}

private struct PrepSessionEcho: Encodable {
    struct Meal: Encodable { var index: Int; var steps: [String] }
    var durationMinutes: Int
    var steps: [String]
    var meals: [Meal]
}

/// Aides de la génération (spec 030) : `VarietyCheck`, `RecipeConsistency`, `SavedRecipeMatcher`.
struct SharedGenerationGoldenTests {
    /** Allergies saisies : familles, synonymes, fruits de mer, aliment hors des 14, saisie vide. */
    static let allergyInputs = Allergen.allCases.flatMap { [$0.synonyms.first ?? "", $0.words.first ?? ""] } + [
        "Lait (lait, fromage, etc.)", "fruits de mer", "Fruits à coque", "noix de coco", "fraise", "", "Arachides et gluten",
    ]

    static func meals(_ day: [String: Any], key: String = "adjusted") -> [MealDTO] {
        (day[key] as! [[String: Any]]).map { o in
            MealDTO(
                type: MealType(rawValue: o["type"] as! String)!, name: o["name"] as! String,
                ingredients: (o["ingredients"] as! [[String: Any]]).map(SharedShoppingGoldenTests.ingredient), steps: [],
                prepMinutes: o["prep_minutes"] as! Int, costEur: (o["cost_eur"] as! NSNumber).doubleValue,
                kcal: (o["kcal"] as! NSNumber).doubleValue, proteinG: (o["protein_g"] as! NSNumber).doubleValue,
                carbsG: (o["carbs_g"] as! NSNumber).doubleValue, fatG: (o["fat_g"] as! NSNumber).doubleValue,
                prepSessionRef: o["prep_session_ref"] as? Int, time: o["time"] as? String
            )
        }
    }

    static func mealJSON(_ m: MealDTO) -> [String: Any] {
        var item = SharedPipelineGoldenTests.mealJSON(m)
        item["steps"] = m.steps
        return item
    }

    /// Semaine et ses répétitions : jours répétés (équilibré), repas à remplacer selon la variété (FR-2719).
    static func varietyWeek(_ week: [DayPlanDTO]) -> [String: Any] {
        let repeated = VarietyCheck.repeatedDays(week)
        let byVariety = Dictionary(uniqueKeysWithValues: Variety.allCases.map { variety in
            (variety.rawValue, VarietyCheck.repeatedMeals(week, variety: variety).map {
                ["day_offset": $0.dayOffset, "index": $0.index, "signature": $0.signature, "protein": $0.protein ?? ""] as [String: Any]
            })
        })
        return [
            "days": week.map { ["day_offset": $0.dayOffset, "meals": $0.meals.map(SharedPipelineGoldenTests.mealJSON)] },
            "repeated": Dictionary(uniqueKeysWithValues: repeated.map { (String($0.key), $0.value) }),
            "repeats": byVariety,
        ]
    }

    @Test func generation() throws {
        var random = SharedPipelineGoldenTests.Seeded(state: 2026)
        let file = try JSONSerialization.jsonObject(with: Data(contentsOf: SharedGoldenTests.root.appending(path: "pipeline.json"))) as! [String: Any]
        let days = (file["days"] as! [[String: Any]]).map { Self.meals($0) }

        // Signatures et cohérence des étapes : étapes exactes, une quantité décalée, quantités écrites « 52,5 » ou « 52.5g ».
        var meals: [[String: Any]] = []
        for (index, meal) in days.flatMap(\.self).enumerated() {
            var variants: [[String]] = []
            let quantities = meal.ingredients.map { i -> String in
                let spellings = RecipeConsistency.spellings(i.quantity)
                let unit = i.unit == "ml" ? "ml" : "g"
                return "\(spellings[index % spellings.count])\(index % 3 == 0 ? "" : "\u{202F}")\(unit) de \(i.name)"
            }
            variants.append(["Mélanger " + quantities.joined(separator: ", ") + "."])
            if let first = meal.ingredients.firstIndex(where: { $0.measureUnit != .piece && $0.quantity >= 5 }) {
                var shifted = quantities
                shifted[first] = "\(Int(meal.ingredients[first].quantity) + 1) g de \(meal.ingredients[first].name)"
                variants.append(["Cuire " + shifted.joined(separator: " puis ")])
            }
            variants.append([])
            meals.append([
                "meal": SharedPipelineGoldenTests.mealJSON(meal), "signature": VarietyCheck.signature(meal),
                "main_protein": VarietyCheck.mainProtein(meal) ?? "",
                "steps": variants.map { steps -> [String: Any] in
                    var m = meal
                    m.steps = steps
                    return ["steps": steps, "match": RecipeConsistency.stepsMatch(m)]
                },
            ])
        }

        // Variété sur des semaines tirées au hasard (jours répétés, repas de session).
        var weeks: [[String: Any]] = []
        for _ in 0..<20 {
            let pool = (0..<3).map { _ in random.pick(days) }
            let week = (0..<7).map { offset -> DayPlanDTO in
                var meals = random.next() % 3 == 0 ? random.pick(days) : random.pick(pool)
                if random.next() % 5 == 0, !meals.isEmpty { meals[Int(random.next() % UInt64(meals.count))].prepSessionRef = 0 }
                return DayPlanDTO(dayOffset: offset, meals: meals)
            }
            // Ordre mélangé (tirage maison : `shuffled` de la bibliothèque standard peut changer d'une version à l'autre).
            .map { (random.next(), $0) }.sorted { $0.0 < $1.0 }.map(\.1)
            weeks.append(Self.varietyWeek(week))
        }
        // Semaines où une protéine domine (FR-2719) : déjeuners et dîners pris parmi les repas de cette protéine.
        let all = days.flatMap(\.self)
        for protein in ["porc", "poulet", "thon"] {
            let pool = all.filter { VarietyCheck.mainProtein($0) == protein }
            guard !pool.isEmpty else { continue }
            weeks.append(Self.varietyWeek((0..<7).map { offset in
                DayPlanDTO(dayOffset: offset, meals: [MealType.lunch, .dinner].enumerated().map { slot, type in
                    var meal = pool[(offset * 2 + slot) % pool.count]
                    meal.type = type
                    meal.prepSessionRef = nil
                    return meal
                })
            }))
        }

        // Recettes sauvegardées replacées : nom au pluriel, quantités à ±10 % ou plus, étapes déjà écrites.
        var restores: [[String: Any]] = []
        for index in 0..<20 {
            let source = days[index % days.count]
            let recipes = source.prefix(2).map { m -> MealDTO in
                var m = m
                m.steps = ["Étape \(m.name)", "Servir"]
                return m
            }
            let scale = [1.0, 1.05, 0.91, 1.2, 0.85][index % 5]
            let planned = source.enumerated().map { offset, m -> MealDTO in
                var m = m
                if index % 4 == 1 { m.name += "s" }
                if index % 4 == 2 { m.name = m.name.uppercased() }
                m.ingredients = m.ingredients.map { var i = $0; i.quantity *= scale; return i }
                if index % 6 == 3, offset == 0 { m.ingredients.removeLast() }
                if index % 7 == 4, offset == 1 { m.steps = ["Déjà écrit"] }
                return m
            }
            let restored = SavedRecipeMatcher.restoreSteps([DayPlanDTO(dayOffset: 0, meals: planned)], recipes: index % 9 == 8 ? [] : recipes)
            restores.append([
                "recipes": index % 9 == 8 ? [] : recipes.map(Self.mealJSON), "planned": planned.map(Self.mealJSON),
                "steps": restored[0].meals.map(\.steps),
            ])
        }
        var perDay: [[String: Any]] = []
        for count in [0, 1, 3, 7, 9] {
            for dayCount in [1, 3, 7] {
                let recipes = (0..<count).map { i in MealDTO(type: .lunch, name: "R\(i)", ingredients: [], steps: [], prepMinutes: 0, costEur: 0,
                                                             kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, prepSessionRef: nil) }
                perDay.append(["count": count, "day_count": dayCount,
                               "days": (0..<dayCount).map { SavedRecipeMatcher.recipes(recipes, forDay: $0, dayCount: dayCount).map(\.name) }])
            }
        }
        let spellings = [70, 52.5, 33.333333, 0.1, 1234567.0, 12.25, 5, 7.0001, 1e-5, 999999.5].map { ["quantity": $0, "spellings": RecipeConsistency.spellings($0)] }
        try SharedGoldenTests.check("generation", ["about": "VarietyCheck, RecipeConsistency, SavedRecipeMatcher (Swift).", "meals": meals,
                                                  "weeks": weeks, "restores": restores, "recipes_per_day": perDay, "spellings": spellings,
                                                  "prompt_allergies": Self.allergyInputs.map { ["allergy": $0, "prompt": AllergyGuard.promptAllergies([$0])[0]] }])
    }
}
