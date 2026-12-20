import Foundation

/// Féculents rigides (spec 033) : riz (au moins 40 g cru, par pas de 10 g) et pain (tranches ou morceaux entiers).
/// Quantités pratiques posées avant l'ajustement des portions, puis fixes : seuls les élastiques (pâtes,
/// légumineuses, pommes de terre, semoule, quinoa, flocons…) varient.
public enum RigidStarch {
    public enum Kind: Equatable, Sendable {
        case rice
        /// Pain : poids d'une tranche ou d'un morceau en g.
        case bread(unitG: Double)
    }

    /// Riz cru le plus petit qui se cuit bien par absorption (FR-3302).
    public static let riceMinimumG = 40.0
    public static let riceStepG = 10.0
    /// Riz cuit écrit par l'IA sans produit connu : g cuits par g cru (catalogue : `cooked` 0,4).
    static let cookedRiceYield = 2.5
    public static let sliceBreadG = 25.0
    public static let baguettePieceG = 50.0
    public static let otherBreadSliceG = 40.0

    static let riceProducts: Set<String> = ["riz blanc", "riz complet"]
    static let breadProducts: Set<String> = ["pain de mie", "pain complet", "baguette"]
    static let riceExcluded = ["souffle", "lait", "cantonais", "galette", "farine", "nouille", "vermicelle", "vinaigre",
                               "creme", "boisson"]
    static let breadExcluded = ["epice", "grille", "azyme", "lait", "chocolat", "raisin", "perdu", "brioche", "bagel", "pita",
                                "panini", "burger", "hot dog", "bun", "sandwich", "croque"]

    /// Nom qui décide : Ciqual si rapproché, sinon celui de l'IA.
    static func name(of ingredient: IngredientDTO) -> String {
        ingredient.foodCode.flatMap { FoodCatalog.shared.food(code: $0)?.name } ?? ingredient.name
    }

    static func excluded(_ name: String, _ words: [String]) -> Bool {
        words.contains { TextNormalizer.containsWords(name, $0) }
    }

    /// Produit acheté rattaché au code Ciqual de l'ingrédient (`prices.json`), sans repli par nom.
    static func link(of ingredient: IngredientDTO, catalog: PriceCatalog) -> PurchaseLink? {
        ingredient.foodCode.flatMap { catalog.links[$0] }
    }

    /// Famille rigide d'un ingrédient ; `nil` : élastique ou fixe pour une autre raison.
    public static func kind(of ingredient: IngredientDTO, catalog: PriceCatalog = .shared) -> Kind? {
        let name = name(of: ingredient)
        let first = TextNormalizer.words(name).first
        // Produit par code Ciqual seulement : le rapprochement par nom est trop large (« Sandwich baguette… »).
        let product = link(of: ingredient, catalog: catalog)?.product.id
        if product.map(riceProducts.contains) == true || (first == "riz" && !excluded(name, riceExcluded)) {
            return .rice
        }
        let breadName = (first == "pain" || first == "baguette" || TextNormalizer.containsWords(name, "pain de mie"))
            && !excluded(name, breadExcluded)
        guard product.map(breadProducts.contains) == true || breadName else { return nil }
        if TextNormalizer.containsWords(name, "mie") { return .bread(unitG: sliceBreadG) }
        let baguette = product == "baguette" || ["baguette", "pain blanc", "tradition"].contains {
            TextNormalizer.containsWords(name, $0)
        }
        return .bread(unitG: baguette ? baguettePieceG : otherBreadSliceG)
    }

    public static func isRigid(_ ingredient: IngredientDTO) -> Bool { kind(of: ingredient) != nil }

    /// g écrits par g de riz cru : 1 pour le riz cru, 2,5 pour le riz cuit (part mangée du catalogue).
    static func riceYield(of ingredient: IngredientDTO, catalog: PriceCatalog = .shared) -> Double {
        if let link = link(of: ingredient, catalog: catalog), riceProducts.contains(link.product.id), link.edibleYield > 0 {
            return link.edibleYield
        }
        return TextNormalizer.containsWords(name(of: ingredient), "cuit") ? cookedRiceYield : 1
    }

    /// Riz cru équivalent en g ; `nil` si ce n'est pas du riz ou sans poids.
    public static func rawRiceG(of ingredient: IngredientDTO) -> Double? {
        guard kind(of: ingredient) == .rice, let grams = ingredient.grams else { return nil }
        return grams / riceYield(of: ingredient)
    }

    /// Tranches ou morceaux entiers d'un pain ; `nil` sinon.
    public static func breadUnits(of ingredient: IngredientDTO) -> Double? {
        guard case let .bread(unitG) = kind(of: ingredient) else { return nil }
        switch ingredient.measureUnit {
        case .piece: return max(1, ((ingredient.grams ?? ingredient.quantity * unitG) / unitG).rounded())
        case .g, .ml: return max(1, (ingredient.quantity / unitG).rounded())
        case nil: return nil
        }
    }

    /// Quantité pratique (FR-3302) ; prix recalculé.
    public static func practical(_ ingredient: IngredientDTO) -> IngredientDTO {
        guard let kind = kind(of: ingredient), let unit = ingredient.measureUnit else { return ingredient }
        var result = ingredient
        switch (kind, unit) {
        case (.rice, .g), (.rice, .ml):
            let yield = riceYield(of: ingredient)
            let raw = max(riceMinimumG, (ingredient.quantity / yield / riceStepG).rounded() * riceStepG)
            result.quantity = (raw * yield).rounded()
        case (.rice, .piece):
            return ingredient
        case let (.bread(unitG), .g), let (.bread(unitG), .ml):
            result.quantity = max(1, (ingredient.quantity / unitG).rounded()) * unitG
        case let (.bread(unitG), .piece):
            // Pièce de poids libre (« 3 piece (120 g) ») : ramenée en g, tranches du poids repère ; sans poids, une
            // pièce = une tranche. Les courses comptent ainsi le pain au poids, jamais une pièce = un pain.
            let grams = ingredient.pieceG.map { ingredient.quantity * $0 } ?? ingredient.quantity.rounded() * unitG
            result.quantity = max(1, (grams / unitG).rounded()) * unitG
            result.unit = MeasureUnit.g.rawValue
            result.pieceG = nil
        }
        guard result != ingredient else { return ingredient }
        AIOutputValidator.applyUnitPrice(&result)
        return result
    }

    /// Repas aux féculents rigides posés à leur quantité pratique. Macros : somme Ciqual si tout le repas est
    /// rapproché (une pièce de pain sans poids le devient en g), sinon macros de l'IA corrigées de l'écart des
    /// ingrédients dont le poids était connu.
    public static func snap(_ meal: MealDTO, resolver: NutritionResolver) -> MealDTO {
        var meal = meal
        var delta = MacroTotals.zero
        var changed = false
        meal.ingredients = meal.ingredients.map { ingredient in
            let snapped = practical(ingredient)
            guard snapped != ingredient else { return ingredient }
            changed = true
            if let perGram = resolver.macrosPerGram(of: ingredient), let before = ingredient.grams {
                delta += perGram * ((snapped.grams ?? 0) - before)
            }
            return snapped
        }
        guard changed else { return meal }
        var total = MacroTotals.zero
        var complete = true
        for ingredient in meal.ingredients {
            guard let perGram = resolver.macrosPerGram(of: ingredient), let grams = ingredient.grams else {
                complete = false
                break
            }
            total += perGram * grams
        }
        meal.macros = (complete ? total : meal.macros + delta).rounded
        meal.costEur = BudgetMath.cents(meal.ingredients.reduce(0) { $0 + $1.costEur })
        return meal
    }
}

// MARK: Pain à la semaine (FR-3308)

/// Astuce de congélation d'une ligne de pain.
public enum BreadTip: String, Sendable, Equatable {
    /// Pain en tranches : du congélateur au grille-pain.
    case slices
    /// Baguette : en morceaux, quelques minutes au four.
    case baguette
}

extension RigidStarch {
    /// Ligne de courses d'un pain rigide : produit du catalogue, sinon nom de la ligne.
    public static func isBreadLine(key: String) -> Bool {
        let head = String(key.split(separator: "|").first ?? "")
        if breadProducts.contains(head) { return true }
        if case .bread = kind(of: IngredientDTO(name: head, quantity: 0, unit: "g", aisle: .autre, costEur: 0)) { return true }
        return false
    }

    /// Astuce de congélation (FR-3308) : pain dont le reste fait au moins une tranche ou un morceau, ou dont les
    /// jours d'utilisation dépassent sa conservation entamée ; `nil` sinon.
    public static func freezeTip(
        lineKey: String, leftover: Double, keepsDays: Int, days: [DayPlanDTO], accepted: Set<String> = []
    ) -> BreadTip? {
        guard isBreadLine(key: lineKey) else { return nil }
        var unitG: Double?
        var uses: [Int] = []
        for day in days {
            for ingredient in day.meals.flatMap(\.ingredients)
            where ShoppingListBuilder.lineKey(of: ingredient, accepted: accepted) == lineKey {
                guard case let .bread(weight) = kind(of: ingredient) else { continue }
                unitG = weight
                uses.append(day.dayOffset)
            }
        }
        guard let unitG, let first = uses.min(), let last = uses.max(),
              leftover >= unitG || last - first > keepsDays else { return nil }
        return unitG == baguettePieceG ? .baguette : .slices
    }
}

// MARK: Restes prévus (FR-3307)

/// Riz cuit une fois pour deux repas qui se suivent (24 h au plus) : quantités d'une portion.
public struct RiceLeftover: Sendable, Equatable {
    /// Repas qui cuit le riz pour les deux : jour et position dans `meals`.
    public var cookDay: Int
    public var cookIndex: Int
    /// Repas qui reprend le reste.
    public var reuseDay: Int
    public var reuseIndex: Int
    /// Riz cru du repas qui cuit, et de celui qui reprend le reste (une portion).
    public var cookRawG: Double
    public var reuseRawG: Double

    public init(cookDay: Int, cookIndex: Int, reuseDay: Int, reuseIndex: Int, cookRawG: Double, reuseRawG: Double) {
        self.cookDay = cookDay
        self.cookIndex = cookIndex
        self.reuseDay = reuseDay
        self.reuseIndex = reuseIndex
        self.cookRawG = cookRawG
        self.reuseRawG = reuseRawG
    }
}

extension RigidStarch {
    /// Délai maximal entre la cuisson et le repas qui reprend le reste, en minutes.
    public static let leftoverWindowMinutes = 24 * 60

    /// Paires de repas avec du riz qui se suivent parmi les repas à riz, le second au plus 24 h après le premier, hors
    /// repas liés à une session de batch cooking ; chaque repas dans une paire au plus.
    public static func leftovers(in days: [DayPlanDTO]) -> [RiceLeftover] {
        struct Slot {
            var day: Int
            var index: Int
            var minute: Int
            var rawG: Double
        }
        let slots = days.flatMap { day in
            day.meals.enumerated().compactMap { index, meal -> Slot? in
                guard meal.prepSessionRef == nil else { return nil }
                let raw = meal.ingredients.compactMap(rawRiceG).reduce(0, +)
                guard raw > 0 else { return nil }
                let minute = day.dayOffset * 24 * 60 + MealOrder.minutes(time: meal.time, type: meal.type)
                return Slot(day: day.dayOffset, index: index, minute: minute, rawG: raw)
            }
        }.sorted { ($0.minute, $0.day, $0.index) < ($1.minute, $1.day, $1.index) }
        var result: [RiceLeftover] = []
        var position = 0
        while position + 1 < slots.count {
            let cook = slots[position]
            let reuse = slots[position + 1]
            let gap = reuse.minute - cook.minute
            if gap > 0, gap <= leftoverWindowMinutes {
                result.append(RiceLeftover(
                    cookDay: cook.day, cookIndex: cook.index, reuseDay: reuse.day, reuseIndex: reuse.index,
                    cookRawG: cook.rawG, reuseRawG: reuse.rawG
                ))
                position += 2
            } else {
                position += 1
            }
        }
        return result
    }
}

// MARK: Restes prévus dans la liste de courses et la session de batch cooking (FR-3312, FR-3313)

/// Repas d'un planning : jour et position dans `meals`.
public struct MealSlot: Sendable, Equatable, Hashable {
    public var day: Int
    public var index: Int

    public init(day: Int, index: Int) {
        self.day = day
        self.index = index
    }
}

/// Riz des repas liés à une session de batch cooking : cuit pendant la session pour les repas mangés au plus 24 h
/// après, le jour même pour les autres (le riz cuit ne se garde pas plus de 24 h).
public struct SessionRice: Sendable, Equatable {
    /// Repas dont le riz se cuit pendant la session, par heure.
    public var cooked: [MealSlot]
    /// Riz cru de ces repas, une portion.
    public var rawG: Double
    /// Repas mangés plus de 24 h après la session : riz cuit le jour même.
    public var sameDay: [MealSlot]

    public init(cooked: [MealSlot], rawG: Double, sameDay: [MealSlot]) {
        self.cooked = cooked
        self.rawG = rawG
        self.sameDay = sameDay
    }
}

extension RigidStarch {
    /// Ligne de courses d'un riz rigide : produit du catalogue, sinon nom de la ligne.
    public static func isRiceLine(key: String) -> Bool {
        let head = String(key.split(separator: "|").first ?? "")
        return riceProducts.contains(head)
            || kind(of: IngredientDTO(name: head, quantity: 0, unit: "g", aisle: .autre, costEur: 0)) == .rice
    }

    /// Paires de restes prévus (FR-3307) dont un repas contient du riz de cette ligne de courses (FR-3312).
    public static func leftovers(lineKey: String, in days: [DayPlanDTO], accepted: Set<String> = []) -> [RiceLeftover] {
        func uses(_ day: Int, _ index: Int) -> Bool {
            guard let meals = days.first(where: { $0.dayOffset == day })?.meals, meals.indices.contains(index) else { return false }
            return meals[index].ingredients.contains {
                kind(of: $0) == .rice && ShoppingListBuilder.lineKey(of: $0, accepted: accepted) == lineKey
            }
        }
        return leftovers(in: days).filter { uses($0.cookDay, $0.cookIndex) || uses($0.reuseDay, $0.reuseIndex) }
    }

    /// Riz des repas liés à la session (FR-3313) ; `nil` sans riz. La session est comptée à l'heure du premier repas
    /// lié du jour de la session, sinon à l'heure habituelle du dîner ce jour-là.
    public static func sessionRice(in days: [DayPlanDTO], session: PrepSessionDTO) -> SessionRice? {
        struct Linked {
            var slot: MealSlot
            var minute: Int
            var rawG: Double
        }
        var linked: [Linked] = []
        for day in days {
            for (index, meal) in day.meals.enumerated() where meal.prepSessionRef == session.index {
                linked.append(Linked(
                    slot: MealSlot(day: day.dayOffset, index: index),
                    minute: day.dayOffset * 24 * 60 + MealOrder.minutes(time: meal.time, type: meal.type),
                    rawG: meal.ingredients.compactMap(rawRiceG).reduce(0, +)
                ))
            }
        }
        let start = linked.map(\.minute).filter { $0 / (24 * 60) == session.dayOffset }.min()
            ?? session.dayOffset * 24 * 60 + MealType.dinner.typicalMinutes
        let rice = linked.filter { $0.rawG > 0 }
            .sorted { ($0.minute, $0.slot.day, $0.slot.index) < ($1.minute, $1.slot.day, $1.slot.index) }
        guard !rice.isEmpty else { return nil }
        let cooked = rice.filter { $0.minute - start <= leftoverWindowMinutes }
        return SessionRice(
            cooked: cooked.map(\.slot), rawG: cooked.map(\.rawG).reduce(0, +),
            sameDay: rice.filter { $0.minute - start > leftoverWindowMinutes }.map(\.slot)
        )
    }

    /// Repas liés à la session, par jour puis rang, avec ce qui se cuisine pendant la session : tout, sauf le riz des
    /// repas mangés plus de 24 h après, cuit le jour même (FR-3313, note du 2026-12-20).
    public static func sessionPrep(in days: [DayPlanDTO], session: PrepSessionDTO) -> [SessionPrepMeal] {
        let sameDay = Set(sessionRice(in: days, session: session)?.sameDay ?? [])
        return days.flatMap { day in
            day.meals.enumerated().compactMap { index, meal -> SessionPrepMeal? in
                guard meal.prepSessionRef == session.index else { return nil }
                let slot = MealSlot(day: day.dayOffset, index: index)
                guard sameDay.contains(slot) else { return SessionPrepMeal(slot: slot, ingredients: meal.ingredients, sameDayRice: []) }
                return SessionPrepMeal(
                    slot: slot, ingredients: meal.ingredients.filter { rawRiceG(of: $0) == nil },
                    sameDayRice: meal.ingredients.filter { rawRiceG(of: $0) != nil }
                )
            }
        }
    }
}

/// Repas lié à une session de batch cooking : ingrédients cuisinés pendant la session, riz cuit le jour même à part.
public struct SessionPrepMeal: Sendable, Equatable {
    public var slot: MealSlot
    public var ingredients: [IngredientDTO]
    /// Riz du repas, cuit le jour même (repas mangé plus de 24 h après la session) ; vide sinon.
    public var sameDayRice: [IngredientDTO]

    public init(slot: MealSlot, ingredients: [IngredientDTO], sameDayRice: [IngredientDTO]) {
        self.slot = slot
        self.ingredients = ingredients
        self.sameDayRice = sameDayRice
    }
}
