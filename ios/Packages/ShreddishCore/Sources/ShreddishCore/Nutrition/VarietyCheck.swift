import Foundation

/// Variété jugée sur la composition, pas sur le nom (spec 010) : l'IA renomme volontiers le même plat
/// (« Pâtes au thon et tomate », « Thon à la tomate avec pâtes »).
public enum VarietyCheck {

    /// Signature d'un plat : premier mot des aliments énergétiques d'au moins 30 g (protéine, féculent),
    /// légumes et matières grasses ignorés. « Poulet, riz et légumes » → ["poulet", "riz"].
    public static func signature(_ meal: MealDTO, catalog: FoodCatalog = .shared) -> [String] {
        let words = meal.ingredients.compactMap { ingredient -> String? in
            guard (ingredient.grams ?? 0) >= 30 else { return nil }
            let name: String
            if let code = ingredient.foodCode, let food = catalog.food(code: code) {
                guard food.per100g.kcal >= 60, food.per100g.fatG < 50 else { return nil }
                name = food.name
            } else {
                name = ingredient.name
            }
            return FoodMatcher.tokens(name).first
        }
        return Array(Set(words)).sorted()
    }

    /// Protéine principale d'un déjeuner ou dîner : premier mot de la source maigre qui apporte le plus de protéines
    /// (« porc », « poulet », « thon ») ; `nil` sans source maigre rapprochée (légumineuses, œufs).
    public static func mainProtein(_ meal: MealDTO, catalog: FoodCatalog = .shared) -> String? {
        let sources = meal.ingredients.compactMap { ingredient -> (word: String, protein: Double)? in
            guard let grams = ingredient.grams, grams >= 30, let code = ingredient.foodCode,
                  let food = catalog.food(code: code), food.per100g.kcal > 0,
                  food.per100g.proteinG >= minProteinG, food.per100g.proteinG * 4 / food.per100g.kcal >= leanShare,
                  let word = FoodMatcher.tokens(food.name).first else { return nil }
            return (word, food.per100g.proteinG * grams / 100)
        }
        return sources.max { ($0.protein, $1.word) < ($1.protein, $0.word) }?.word
    }

    /// Source maigre : au moins 45 % des kcal en protéines (comme `BudgetGuide`), au moins 10 g pour 100 g.
    static let leanShare = 0.45
    public static let minProteinG = 10.0
    /// Thon et poissons en conserve : au plus 2 repas sur 7 jours quel que soit le budget (consigne du prompt).
    static let cannedFish: Set<String> = ["thon", "sardine", "maquereau"]

    /// Maximum de repas pour une protéine : `cap`, 2 pour le poisson en conserve.
    public static func cap(for protein: String, cap: Int) -> Int {
        cannedFish.contains(protein) ? min(cap, 2) : cap
    }

    /// Repas à remplacer pour la santé (poisson en conserve au-delà de 2 repas) : passent avant le prix (FR-2720).
    public static func healthRepeats(_ days: [DayPlanDTO], variety: Variety = .balanced, catalog: FoodCatalog = .shared) -> Int {
        repeatedMeals(days, variety: variety, catalog: catalog).filter { $0.protein.map(cannedFish.contains) ?? false }.count
    }

    /// Déjeuners et dîners de la période.
    public static func mainMeals(_ days: [DayPlanDTO]) -> Int {
        days.flatMap(\.meals).filter { [.lunch, .dinner].contains($0.type) }.count
    }

    /// Déjeuners et dîners par protéine principale (batch cooking compris).
    public static func proteinCounts(_ days: [DayPlanDTO], catalog: FoodCatalog = .shared) -> [String: Int] {
        var counts: [String: Int] = [:]
        for meal in days.flatMap(\.meals) where [.lunch, .dinner].contains(meal.type) {
            if let protein = mainProtein(meal, catalog: catalog) { counts[protein, default: 0] += 1 }
        }
        return counts
    }

    /// Repas répété : jour, rang dans le jour, composition ; `protein` : protéine principale trop présente (le repas
    /// doit en changer), `nil` pour une composition répétée.
    public struct Repeat: Sendable, Equatable {
        public let dayOffset: Int
        public let index: Int
        public let signature: [String]
        public var protein: String?
    }

    /// Déjeuners et dîners à remplacer pour retrouver la variété (dans l'ordre des jours puis des repas ; batch
    /// cooking exclu) : composition déjà présente `variety.maxRepeats` fois, ou protéine principale déjà dans
    /// `variety.proteinCap` déjeuners et dîners, 2 pour le poisson en conserve (FR-2719). Un repas compte une fois.
    public static func repeatedMeals(
        _ days: [DayPlanDTO], variety: Variety = .balanced, catalog: FoodCatalog = .shared
    ) -> [Repeat] {
        let mains = days.sorted { $0.dayOffset < $1.dayOffset }.flatMap { day in
            day.meals.enumerated().filter { [.lunch, .dinner].contains($0.element.type) }.map { (day.dayOffset, $0.offset, $0.element) }
        }
        let cap = variety.proteinCap(mainMeals: mains.count)
        var seen: [[String]: Int] = [:]
        var proteins: [String: Int] = [:]
        var repeats: [Repeat] = []
        for (offset, index, meal) in mains where meal.prepSessionRef == nil {
            let signature = signature(meal, catalog: catalog)
            if !signature.isEmpty {
                seen[signature, default: 0] += 1
                if seen[signature, default: 0] > variety.maxRepeats {
                    repeats.append(Repeat(dayOffset: offset, index: index, signature: signature))
                    continue
                }
            }
            guard let protein = mainProtein(meal, catalog: catalog) else { continue }
            proteins[protein, default: 0] += 1
            if proteins[protein, default: 0] > Self.cap(for: protein, cap: cap) {
                repeats.append(Repeat(dayOffset: offset, index: index, signature: signature, protein: protein))
            }
        }
        return repeats
    }

    /// Jours avec un déjeuner ou un dîner à remplacer pour la variété (`repeatedMeals`), avec les compositions en
    /// cause (protéine trop présente : `[protéine]`).
    public static func repeatedDays(
        _ days: [DayPlanDTO], variety: Variety = .balanced, catalog: FoodCatalog = .shared
    ) -> [Int: [[String]]] {
        var repeated: [Int: [[String]]] = [:]
        for item in repeatedMeals(days, variety: variety, catalog: catalog) {
            repeated[item.dayOffset, default: []].append(item.protein.map { [$0] } ?? item.signature)
        }
        return repeated
    }
}
