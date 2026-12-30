import Foundation

/// Contraintes vérifiées localement sur chaque réponse IA (research R6).
public struct GenerationConstraints: Sendable, Equatable {
    public var targets: MacroTotals
    public var mealsPerDay: Int
    public var maxPrepMinutes: Int
    public var weeklyBudgetEur: Double
    /// Dépassement toléré du budget hebdo, 0 à 0,20 (spec 003).
    public var budgetTolerance: Double
    public var batchCooking: Bool
    public var allergies: [String]
    /// Aliments que l'utilisateur n'aime pas.
    public var excludedFoods: [String]
    /// Plafond de coût d'un jour régénéré ou d'un repas remplacé (FR-203).
    public var costLimitEur: Double?
    /// Compléments possédés : coût ramené à 0 (spec 004).
    public var ownedSupplements: [String]
    /// Même plat principal au plus 2 fois (spec 010) ; désactivé pour une semaine reconstituée jour par jour.
    public var enforceVariety = true
    /// Jeûne intermittent (spec 015) : heures des repas ramenées dans la fenêtre.
    public var eatingWindow: EatingWindow?
    /// Régimes (spec 017) : ingrédient interdit fatal, comme une allergie.
    public var diets: [Diet] = []
    /// Jours demandés à une génération de période : 7 par défaut, moins pour finir avant une date choisie.
    public var dayCount = 7
    /// Structure de la journée choisie (spec 026) : plats recalés sur ses cases (moment, heure).
    public var dayStructure: [DaySlot]?

    public init(
        targets: MacroTotals, mealsPerDay: Int, maxPrepMinutes: Int, weeklyBudgetEur: Double, budgetTolerance: Double,
        batchCooking: Bool, allergies: [String], excludedFoods: [String], costLimitEur: Double? = nil,
        ownedSupplements: [String] = []
    ) {
        self.targets = targets
        self.mealsPerDay = mealsPerDay
        self.maxPrepMinutes = maxPrepMinutes
        self.weeklyBudgetEur = weeklyBudgetEur
        self.budgetTolerance = budgetTolerance
        self.batchCooking = batchCooking
        self.allergies = allergies
        self.excludedFoods = excludedFoods
        self.costLimitEur = costLimitEur
        self.ownedSupplements = ownedSupplements
    }

    /// Budget × (1 + tolérance).
    public var budgetCeilingEur: Double { weeklyBudgetEur * (1 + budgetTolerance) }
}

/// Plafonds de coût pour une régénération partielle (FR-203).
public enum BudgetMath {
    public static func dayLimit(weeklyBudget: Double, tolerance: Double, otherDaysCost: Double) -> Double {
        max(0, weeklyBudget * (1 + tolerance) - otherDaysCost)
    }

    public static func mealLimit(dayLimit: Double, otherMealsCost: Double) -> Double {
        max(0, dayLimit - otherMealsCost)
    }

    /// Arrondi au centime, pour les messages et les comparaisons.
    public static func cents(_ value: Double) -> Double { (value * 100).rounded() / 100 }
}

public enum ValidationIssue: Equatable, Sendable {
    // Fatals : rejet + retry.
    case wrongDays
    case wrongMealCount(dayOffset: Int, count: Int)
    case incompleteMeal(meal: String)
    case invalidQuantity(ingredient: String)
    case invalidUnit(ingredient: String, unit: String)
    case negativeValue(meal: String)
    case prepTooLong(meal: String, minutes: Int)
    case excludedFood(meal: String, food: String)
    case allergen(meal: String, food: String)
    case dietViolation(meal: String, food: String, diet: String)
    case prepSessionCount(Int)
    case orphanPrepSessionRef(meal: String, ref: Int)
    /// Garde-fous (spec 010) : quantité, prix ou coût impossibles, plat trop répété.
    case implausibleQuantity(ingredient: String)
    case implausiblePrice(ingredient: String)
    case absurdCost(costEur: Double)
    case repetitiveMeal(name: String, count: Int)
    // Corrections appliquées.
    case kcalRecomputed(meal: String)
    case unitConverted(ingredient: String)
    case prepSessionRefCleared(meal: String)
    case mealTypeCorrected(meal: String)
    case supplementCostCleared(meal: String)
    case invalidTimeCleared(meal: String)
    case mealTimesFitted(dayOffset: Int)
    // Avertissements affichés. Budget : nouvel essai avec retour de coût, puis accepté (spec 004).
    case dayOffTarget(dayOffset: Int, deviation: Double)
    case weekOverBudgetWithinTolerance(costEur: Double, budgetEur: Double)
    case weekOverBudget(costEur: Double, ceilingEur: Double)
    /// Ticket au-dessus du plafond seulement à cause du stock gardé pour la suite (spec 027, FR-2723) : ce qui est
    /// mangé reste sous le plafond.
    case weekStockOverCeiling(costEur: Double, stockEur: Double, ceilingEur: Double)
    case overCostLimit(costEur: Double, limitEur: Double)
    /// Repas dont un ingrédient n'a pas été trouvé dans Ciqual : macros de l'IA (spec 010).
    case unverifiedMeals(count: Int)
    /// Semaine faite jour par jour (repli) : batch cooking demandé mais aucune session (spec 001, FR-014).
    case batchCookingSkipped
    /// Repas signalés après le rapprochement Ciqual (aliment relié laitier, produit acheté) : allergène possible,
    /// alerte sur le repas (garde-fous allergies).
    case allergyFlagged(count: Int)

    /// Écart à la cible : recalculé après les macros Ciqual et l'ajustement des portions (spec 010).
    public var isRecomputed: Bool {
        if case .dayOffTarget = self { true } else { false }
    }

    /// Avertissement de coût de la semaine, recalculé après l'ajustement des portions.
    public var isBudget: Bool {
        switch self {
        case .weekOverBudget, .weekOverBudgetWithinTolerance, .weekStockOverCeiling: true
        default: false
        }
    }
}

public struct ValidationResult<Value: Sendable>: Sendable {
    public var fatal: [ValidationIssue] = []
    public var corrected: [ValidationIssue] = []
    public var warnings: [ValidationIssue] = []
    /// Version corrigée ; `nil` si au moins une erreur fatale.
    public var sanitized: Value?

    public init() {}

    public var isValid: Bool { fatal.isEmpty }

    /// Premier dépassement de plafond (coût, plafond), le plus global en dernier.
    public var overCeiling: (costEur: Double, limitEur: Double)? {
        for issue in warnings.reversed() {
            switch issue {
            case let .weekOverBudget(cost, ceiling): return (cost, ceiling)
            case let .overCostLimit(cost, limit): return (cost, limit)
            default: continue
            }
        }
        return nil
    }
}

public enum AIOutputValidator {
    /// Écart kcal annoncées / recalculées toléré avant correction.
    static let kcalTolerance = 0.10
    /// Marge d'arrondi sur les coûts, en euros.
    static let costEpsilon = 0.005
    /// Garde-fous (spec 010).
    static let maxPiecesPerIngredient = 12.0
    static let maxGramsPerIngredient = 2000.0
    static let maxPricePerKg = 80.0
    static let maxPricePerPiece = 10.0
    static let absurdCostFactor = 3.0
    static let maxRepeats = 2

    // MARK: Semaine

    public static func validate(week: WeekPlanDTO, constraints: GenerationConstraints) -> ValidationResult<WeekPlanDTO> {
        var result = ValidationResult<WeekPlanDTO>()
        let offsets = week.days.map(\.dayOffset).sorted()
        if offsets != Array(0..<max(constraints.dayCount, 1)) {
            result.fatal.append(.wrongDays)
        }

        let sessionIndexes = Set(week.prepSessions.map(\.index))
        var sessions = week.prepSessions
        if constraints.batchCooking {
            if !(1...2).contains(sessions.count) {
                result.fatal.append(.prepSessionCount(sessions.count))
            }
        } else {
            sessions = []
        }

        var days: [DayPlanDTO] = []
        for day in week.days.sorted(by: { $0.dayOffset < $1.dayOffset }) {
            // Lien vers une session inconnue : retiré, jamais fatal (spec 025, FR-2503).
            let dayResult = validate(
                day: day, constraints: constraints, expectedOffset: day.dayOffset, prepSessionIndexes: sessionIndexes
            )
            merge(dayResult, into: &result)
            if let sanitized = dayResult.sanitized { days.append(sanitized) }
        }

        // Plat répété plus de `maxRepeats` fois : jamais un rejet de la semaine (un nouvel appel entier) ; le
        // générateur remplace les repas en trop un par un (spec 027).
        if constraints.enforceVariety, let repeated = mostRepeatedMeal(in: days), repeated.count > maxRepeats {
            result.corrected.append(.repetitiveMeal(name: repeated.name, count: repeated.count))
        }
        if result.fatal.isEmpty {
            let cost = BudgetMath.cents(days.flatMap(\.meals).reduce(0) { $0 + $1.costEur })
            if cost > constraints.budgetCeilingEur * absurdCostFactor {
                result.fatal.append(.absurdCost(costEur: cost))
            } else {
                result.warnings += budgetWarnings(cost: cost, constraints: constraints)
            }
        }
        guard result.fatal.isEmpty else { return result }
        let repaired = BatchPlan.repair(WeekPlanDTO(prepSessions: sessions, days: days))
        result.corrected += repaired.corrections
        if constraints.batchCooking, repaired.week.prepSessions.isEmpty { result.warnings.append(.batchCookingSkipped) }
        result.sanitized = repaired.week
        return result
    }

    /// Dépassement du budget de la semaine (tolérance comprise ou non). `stockEur` : restes gardés pour la suite,
    /// compris dans `cost` ; dépassement du plafond qu'ils expliquent seuls : avertissement adouci (FR-2723).
    public static func budgetWarnings(cost: Double, constraints: GenerationConstraints, stockEur: Double = 0) -> [ValidationIssue] {
        let cost = BudgetMath.cents(cost)
        let ceiling = BudgetMath.cents(constraints.budgetCeilingEur)
        if cost > constraints.budgetCeilingEur + costEpsilon {
            if stockEur > 0, cost - stockEur <= constraints.budgetCeilingEur + costEpsilon {
                return [.weekStockOverCeiling(costEur: cost, stockEur: BudgetMath.cents(stockEur), ceilingEur: ceiling)]
            }
            return [.weekOverBudget(costEur: cost, ceilingEur: ceiling)]
        }
        if cost > constraints.weeklyBudgetEur + costEpsilon {
            return [.weekOverBudgetWithinTolerance(costEur: cost, budgetEur: constraints.weeklyBudgetEur)]
        }
        return []
    }

    /// Jours à plus de 10 % de la cible kcal.
    public static func offTargetWarnings(days: [DayPlanDTO], targets: MacroTotals) -> [ValidationIssue] {
        days.compactMap { day in
            let deviation = Totals.deviation(Totals.planned(day.meals), targetKcal: targets.kcal)
            return Totals.isOffTarget(deviation) ? .dayOffTarget(dayOffset: day.dayOffset, deviation: deviation) : nil
        }
    }

    /// Plat principal le plus répété : déjeuners et dîners hors batch cooking (petit-déjeuner répété : normal).
    static func mostRepeatedMeal(in days: [DayPlanDTO]) -> (name: String, count: Int)? {
        let names = days.flatMap(\.meals)
            .filter { [.lunch, .dinner].contains($0.type) && $0.prepSessionRef == nil }
            .map { TextNormalizer.singular($0.name) }
        let counts = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
        // Égalité : premier nom dans l'ordre alphabétique (résultat stable, identique sur Android).
        return counts.max { ($0.value, $1.key) < ($1.value, $0.key) }.map { (name: $0.key, count: $0.value) }
    }

    // MARK: Jour

    /// Valide un jour. `prepSessionIndexes` : sessions de préparation existantes du planning ;
    /// `strictPrepRefs` : référence inconnue fatale (semaine en batch) ou effacée (régénération).
    public static func validate(
        day: DayPlanDTO, constraints: GenerationConstraints, expectedOffset: Int,
        prepSessionIndexes: Set<Int> = [], strictPrepRefs: Bool = false
    ) -> ValidationResult<DayPlanDTO> {
        var result = ValidationResult<DayPlanDTO>()
        if day.meals.count != constraints.mealsPerDay {
            result.fatal.append(.wrongMealCount(dayOffset: expectedOffset, count: day.meals.count))
        }

        var meals: [MealDTO] = []
        for meal in day.meals {
            var mealResult = validate(meal: meal, constraints: constraints)
            if var sanitized = mealResult.sanitized, let ref = sanitized.prepSessionRef {
                if !constraints.batchCooking || !prepSessionIndexes.contains(ref) {
                    if constraints.batchCooking && strictPrepRefs {
                        mealResult.fatal.append(.orphanPrepSessionRef(meal: sanitized.name, ref: ref))
                    } else {
                        sanitized.prepSessionRef = nil
                        mealResult.corrected.append(.prepSessionRefCleared(meal: sanitized.name))
                    }
                    mealResult.sanitized = sanitized
                }
            }
            merge(mealResult, into: &result)
            if mealResult.fatal.isEmpty, let sanitized = mealResult.sanitized { meals.append(sanitized) }
        }

        let timed = timed(meals, constraints: constraints)
        if timed != meals { result.corrected.append(.mealTimesFitted(dayOffset: expectedOffset)) }
        meals = timed

        let total = Totals.planned(meals)
        let deviation = Totals.deviation(total, targetKcal: constraints.targets.kcal)
        if result.fatal.isEmpty, Totals.isOffTarget(deviation) {
            result.warnings.append(.dayOffTarget(dayOffset: expectedOffset, deviation: deviation))
        }
        let cost = BudgetMath.cents(meals.reduce(0) { $0 + $1.costEur })
        if result.fatal.isEmpty, let limit = constraints.costLimitEur, cost > limit + costEpsilon {
            result.warnings.append(.overCostLimit(costEur: cost, limitEur: BudgetMath.cents(limit)))
        }

        result.sanitized = result.fatal.isEmpty ? DayPlanDTO(dayOffset: expectedOffset, meals: meals) : nil
        return result
    }

    /// Heures ramenées dans la fenêtre de jeûne (spec 015), puis recalées sur la structure de la journée choisie
    /// (spec 026), qui prime : heures choisies par l'utilisateur.
    static func timed(_ meals: [MealDTO], constraints: GenerationConstraints) -> [MealDTO] {
        var meals = meals
        if let window = constraints.eatingWindow { meals = window.fit(meals) }
        if let slots = constraints.dayStructure { meals = DayStructure.apply(slots, to: meals) }
        return meals
    }

    // MARK: Repas

    public static func validate(
        meal: MealDTO, constraints: GenerationConstraints, expectedType: MealType? = nil
    ) -> ValidationResult<MealDTO> {
        var result = ValidationResult<MealDTO>()
        var meal = meal
        let name = meal.name.trimmingCharacters(in: .whitespacesAndNewlines)

        // Étapes absentes des brouillons de semaine : rédigées ensuite (spec 010).
        if name.isEmpty || meal.ingredients.isEmpty {
            result.fatal.append(.incompleteMeal(meal: meal.name))
        }
        if let expectedType, meal.type != expectedType {
            meal.type = expectedType
            result.corrected.append(.mealTypeCorrected(meal: name))
        }
        if [meal.kcal, meal.proteinG, meal.carbsG, meal.fatG, meal.costEur].contains(where: { $0 < 0 })
            || meal.prepMinutes < 0 {
            result.fatal.append(.negativeValue(meal: name))
        }
        if meal.prepMinutes > constraints.maxPrepMinutes {
            result.fatal.append(.prepTooLong(meal: name, minutes: meal.prepMinutes))
        }

        meal.ingredients = meal.ingredients.map { ingredient in
            var ingredient = normalizeUnit(ingredient, result: &result)
            ingredient.aisle = AisleClassifier.corrected(name: ingredient.name, aisle: ingredient.aisle)
            return ingredient
        }
        applyUnitPrices(&meal)

        // Allergies : familles d'allergènes, produit acheté, aliment Ciqual et étapes (AllergyGuard).
        if let conflict = AllergyGuard.conflict(in: meal, allergies: constraints.allergies) {
            result.fatal.append(.allergen(meal: name, food: conflict.food))
        }
        if let food = excludedFood(in: meal, excluded: constraints.excludedFoods) {
            result.fatal.append(.excludedFood(meal: name, food: food))
        }
        if let violation = Diet.violation(in: meal, diets: constraints.diets) {
            result.fatal.append(.dietViolation(meal: name, food: violation.food, diet: violation.diet.rawValue))
        }
        clearSupplementCosts(&meal, owned: constraints.ownedSupplements, name: name, result: &result)
        if let time = meal.time, !isValidTime(time) {
            meal.time = nil
            result.corrected.append(.invalidTimeCleared(meal: name))
        }
        // Repas remplacé seul : heure ramenée dans la fenêtre (les jours sont recalés en bloc).
        if expectedType != nil, let window = constraints.eatingWindow {
            meal.time = window.fit(time: meal.time)
        }

        let computed = meal.macros.kcalFromMacros
        if computed > 0, abs(meal.kcal - computed) / computed > kcalTolerance {
            meal.kcal = computed
            result.corrected.append(.kcalRecomputed(meal: name))
        }

        meal.name = name
        result.sanitized = result.fatal.isEmpty ? meal : nil
        return result
    }

    // MARK: Helpers

    /// Coût déterministe (spec 005) : quantité × prix unitaire, puis coût du repas = somme des ingrédients.
    static func applyUnitPrices(_ meal: inout MealDTO) {
        guard !meal.ingredients.isEmpty else { return }
        meal.ingredients = meal.ingredients.map { ingredient in
            var ingredient = ingredient
            applyUnitPrice(&ingredient)
            return ingredient
        }
        if meal.ingredients.contains(where: { $0.unitPriceEur != nil }) {
            meal.costEur = BudgetMath.cents(meal.ingredients.reduce(0) { $0 + $1.costEur })
        }
    }

    /// Coût d'un ingrédient depuis son prix unitaire (sans prix : coût de l'IA conservé).
    static func applyUnitPrice(_ ingredient: inout IngredientDTO) {
        guard let price = ingredient.unitPriceEur, price >= 0, let unit = ingredient.measureUnit else { return }
        let divisor: Double = unit == .piece ? 1 : 1000
        ingredient.costEur = BudgetMath.cents(ingredient.quantity * price / divisor)
    }

    /// Ingrédients issus d'un complément possédé : coût 0, retiré du coût du repas (FR-303).
    private static func clearSupplementCosts<T>(
        _ meal: inout MealDTO, owned: [String], name: String, result: inout ValidationResult<T>
    ) {
        var removed = 0.0
        meal.ingredients = meal.ingredients.map { ingredient in
            guard ingredient.costEur > 0, isOwnedSupplement(ingredient.name, owned: owned) else { return ingredient }
            var ingredient = ingredient
            removed += ingredient.costEur
            ingredient.costEur = 0
            return ingredient
        }
        if removed > 0 {
            meal.costEur = max(0, meal.costEur - removed)
            result.corrected.append(.supplementCostCleared(meal: name))
        }
    }

    public static func isOwnedSupplement(_ ingredient: String, owned: [String]) -> Bool {
        owned.contains { isSupplement(ingredient, named: $0) }
    }

    /// Mots avant le complément qui font de l'ingrédient un aliment ordinaire : « lait enrichi en vitamine D »,
    /// « cola sans caféine », « jus multivitaminé ».
    static let foodMarkers: Set<String> = [
        "sans", "enrichi", "enrichie", "source", "riche", "jus", "nectar", "lait", "cola", "soda", "yaourt", "cereale", "margarine",
    ]

    /// L'ingrédient est le complément `supplement` (« Whey vanille » pour « Whey »), pas un aliment qui le mentionne.
    static func isSupplement(_ ingredient: String, named supplement: String) -> Bool {
        let haystack = TextNormalizer.singular(ingredient), needle = TextNormalizer.singular(supplement)
        guard !needle.isEmpty, let found = haystack.range(of: needle) else { return false }
        let before = TextNormalizer.words(String(haystack[..<found.lowerBound]))
        // « Protéines végétales texturées » : aliment, pas la poudre « Protéine végétale ».
        let after = TextNormalizer.words(String(haystack[found.upperBound...]))
        return foodMarkers.isDisjoint(with: before) && after.first != "texturee"
    }

    /// « HH:mm » 00:00 à 23:59 (« 7:30 » accepté).
    static func isValidTime(_ text: String) -> Bool {
        let parts = text.split(separator: ":")
        guard parts.count == 2, parts[1].count == 2, (1...2).contains(parts[0].count),
              let hours = Int(parts[0]), let minutes = Int(parts[1]) else { return false }
        return (0...23).contains(hours) && (0...59).contains(minutes)
    }

    // swiftlint:disable:next cyclomatic_complexity
    private static func normalizeUnit<T>(_ ingredient: IngredientDTO, result: inout ValidationResult<T>) -> IngredientDTO {
        var ingredient = ingredient
        guard ingredient.quantity > 0, ingredient.costEur >= 0 else {
            result.fatal.append(.invalidQuantity(ingredient: ingredient.name))
            return ingredient
        }
        let raw = TextNormalizer.basic(ingredient.unit).replacingOccurrences(of: ".", with: "")
        let conversion: (MeasureUnit, Double)? = switch raw {
        case "g", "gr", "gramme", "grammes": (.g, 1)
        case "kg", "kilo", "kilos", "kilogramme", "kilogrammes": (.g, 1000)
        case "ml", "millilitre", "millilitres": (.ml, 1)
        case "cl", "centilitre", "centilitres": (.ml, 10)
        case "l", "litre", "litres": (.ml, 1000)
        case "piece", "pieces", "pc", "pcs", "unite", "unites": (.piece, 1)
        default: nil
        }
        guard let (unit, factor) = conversion else {
            result.fatal.append(.invalidUnit(ingredient: ingredient.name, unit: ingredient.unit))
            return ingredient
        }
        if factor != 1 || ingredient.unit != unit.rawValue {
            if factor != 1 { result.corrected.append(.unitConverted(ingredient: ingredient.name)) }
            ingredient.quantity *= factor
            ingredient.unit = unit.rawValue
        }
        let maxQuantity = unit == .piece ? maxPiecesPerIngredient : maxGramsPerIngredient
        if ingredient.quantity > maxQuantity {
            result.fatal.append(.implausibleQuantity(ingredient: ingredient.name))
        }
        if let price = ingredient.unitPriceEur, price > (unit == .piece ? maxPricePerPiece : maxPricePerKg) {
            result.fatal.append(.implausiblePrice(ingredient: ingredient.name))
        }
        if let piece = ingredient.pieceG, piece <= 0 || piece > 1500 { ingredient.pieceG = nil }
        return ingredient
    }

    /// Premier aliment exclu présent dans le nom du repas ou d'un ingrédient (forme d'origine).
    public static func excludedFood(in meal: MealDTO, excluded: [String]) -> String? {
        // Libellé du produit acheté en plus du nom Ciqual : un article banni depuis la liste de courses
        // (« Steak haché 5 % ») retrouve l'ingrédient « Boeuf, steak haché 5% MG cru ».
        let labels = meal.ingredients.compactMap { PriceCatalog.shared.purchase(for: $0)?.product.label }
        // Mots entiers : « lait » n'exclut pas la laitue, « ail » pas la volaille.
        let haystacks = [meal.name] + meal.ingredients.map(\.name) + labels
        return excluded.first { food in
            haystacks.contains { TextNormalizer.containsWords($0, food) }
        }
    }

    private static func merge<A, B>(_ source: ValidationResult<A>, into target: inout ValidationResult<B>) {
        target.fatal.append(contentsOf: source.fatal)
        target.corrected.append(contentsOf: source.corrected)
        target.warnings.append(contentsOf: source.warnings)
    }
}
