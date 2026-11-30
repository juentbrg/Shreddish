import Foundation

/// Repères de budget tirés du catalogue de prix (spec 027, FR-2707 à FR-2709) : sources de protéines avec leur prix
/// (envoyées à l'IA), prix plafond des protéines pour un budget, coût minimum estimé d'une période pour des cibles
/// données (montré avant de générer). Prix moyens France, euros, une portion ; produits interdits par les exclusions,
/// allergies ou régimes écartés.
public struct BudgetGuide: Sendable, Equatable {
    /// Source de protéines : prix pour 100 g de protéines mangées, protéines pour 100 g, source maigre (assez
    /// dense pour porter seule la protéine d'un repas en gardant les kcal).
    public struct Protein: Codable, Sendable, Equatable {
        public var name: String
        public var eurPer100gProtein: Double
        public var proteinG: Double
        public var lean: Bool
    }

    /// Toutes les sources, de la moins chère à la plus chère.
    public var proteins: [Protein]
    /// Coût d'un jour au plus bas pour les cibles (€ France, une portion), hors paquets ; 0 si inconnu.
    public var floorPerDayEur: Double
    /// Part du minimum hors protéines (féculents, fruits et légumes), par jour.
    var otherPerDayEur: Double
    /// Prix moyen des sources maigres les moins chères, € pour 100 g de protéines.
    var cheapestEurPer100gProtein: Double
    var proteinTargetG: Double

    /// Protéines : au moins 7 g pour 100 g (fromage blanc) et un quart des kcal (pâtes et pain écartés).
    static let minProtein = 7.0
    /// Groupes Ciqual écartés : boissons (café) et aides culinaires (épices, bouillon).
    static let ignoredGroups: Set<Int> = [6, 10]
    static let minProteinShare = 0.25
    /// Source maigre : au moins 45 % des kcal en protéines (poulet, porc maigre, fromage blanc, thon ; pas les
    /// légumineuses, fromages affinés ni œufs, gardés en complément).
    static let leanProteinShare = 0.45
    /// Minimum : protéines par les 3 sources maigres les moins chères.
    static let floorSources = 3
    /// Fruits et légumes comptés au plus bas : 400 g par jour.
    static let produceGramsPerDay = 400.0
    /// Paquets entiers sur le ticket (mesuré : ticket ≈ +20 à +30 % du mangé) ; paquets entamés au détail sinon.
    static func packagingMargin(_ basis: BudgetBasis) -> Double { basis == .checkout ? 1.3 : 1.1 }
    /// Le plafond des protéines est une moyenne visée : marge pour en mêler de plus chères.
    static let ceilingHeadroom = 1.5

    /// Repères pour `targets` (une portion, un jour), hors produits exclus.
    public static func make(
        targets: MacroTotals, excluded: [String] = [], allergies: [String] = [], diets: [Diet] = [],
        prices: PriceCatalog = .shared, foods: FoodCatalog = .shared
    ) -> BudgetGuide {
        let items = candidates(prices: prices, foods: foods).filter { item in
            let probe = MealDTO(
                type: .lunch, name: "", ingredients: [IngredientDTO(name: item.name, quantity: 100, unit: "g", aisle: item.aisle, costEur: 0)],
                steps: [], prepMinutes: 0, costEur: 0, kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, prepSessionRef: nil
            )
            return AIOutputValidator.excludedFood(in: probe, excluded: excluded) == nil
                && AllergyGuard.conflict(in: probe, allergies: allergies) == nil
                && Diet.violation(in: probe, diets: diets) == nil
        }
        let proteins = items.filter { $0.per100g.proteinG >= minProtein && $0.proteinShare >= minProteinShare }
            .sorted { ($0.eurPer100gProtein, $0.name) < ($1.eurPer100gProtein, $1.name) }
        let picks = proteins.filter { $0.proteinShare >= leanProteinShare }.prefix(floorSources)
        guard !picks.isEmpty, targets.kcal > 0 else {
            return BudgetGuide(proteins: [], floorPerDayEur: 0, otherPerDayEur: 0, cheapestEurPer100gProtein: 0, proteinTargetG: 0)
        }
        // Minimum d'un jour : protéines par les 3 sources maigres les moins chères (variété), le reste des kcal par
        // les 3 sources d'énergie les moins chères, 400 g de fruits et légumes au prix médian.
        let eurPer100gProtein = picks.map(\.eurPer100gProtein).reduce(0, +) / Double(picks.count)
        let kcalPerGramProtein = picks.map { $0.per100g.kcal / max($0.per100g.proteinG, 1) }.reduce(0, +) / Double(picks.count)
        let proteinCost = targets.proteinG / 100 * eurPer100gProtein
        let remainingKcal = max(0, targets.kcal - targets.proteinG * kcalPerGramProtein)
        let energy = items.filter { $0.per100g.kcal >= 300 }.sorted { $0.eurPer1000Kcal < $1.eurPer1000Kcal }.prefix(3)
        let energyCost = energy.isEmpty ? 0 : remainingKcal / 1000 * energy.map(\.eurPer1000Kcal).reduce(0, +) / Double(energy.count)
        let produce = items.filter { $0.aisle == .fruitsLegumes }.map(\.eurPerGram).sorted()
        let produceCost = produce.isEmpty ? 0 : produce[produce.count / 2] * produceGramsPerDay
        return BudgetGuide(
            proteins: proteins.map {
                Protein(
                    name: $0.name, eurPer100gProtein: BudgetMath.cents($0.eurPer100gProtein), proteinG: $0.per100g.proteinG,
                    lean: $0.proteinShare >= leanProteinShare
                )
            },
            floorPerDayEur: BudgetMath.cents(proteinCost + energyCost + produceCost),
            otherPerDayEur: energyCost + produceCost, cheapestEurPer100gProtein: eurPer100gProtein, proteinTargetG: targets.proteinG
        )
    }

    /// Coût minimum estimé de `days` jours pour `portions` portions, paquets compris selon la base du budget.
    public func minimumEur(days: Int, portions: Double = 1, basis: BudgetBasis = .checkout) -> Double {
        BudgetMath.cents(floorPerDayEur * Double(days) * portions * Self.packagingMargin(basis))
    }

    /// Prix le plus haut d'une source de protéines (€ pour 100 g de protéines) pour un budget d'un jour, une portion :
    /// ce qui reste après féculents, fruits et légumes, paquets compris, réparti sur la cible de protéines, avec une
    /// marge pour en mêler de plus chères. Jamais sous les sources maigres les moins chères.
    public func proteinCeiling(dailyBudgetEur: Double) -> Double {
        guard proteinTargetG > 0 else { return 0 }
        let allowance = (dailyBudgetEur / Self.packagingMargin(.checkout) - otherPerDayEur) / (proteinTargetG / 100)
        return BudgetMath.cents(max(allowance, cheapestEurPer100gProtein) * Self.ceilingHeadroom)
    }

    /// Produit du catalogue avec son aliment Ciqual tel que mangé.
    struct Item: Sendable {
        let name: String
        let aisle: Aisle
        let per100g: MacroTotals
        /// € par g mangé.
        let eurPerGram: Double

        var proteinShare: Double { per100g.kcal > 0 ? per100g.proteinG * 4 / per100g.kcal : 0 }
        var eurPer100gProtein: Double { per100g.proteinG > 0 ? eurPerGram * 100 * 100 / per100g.proteinG : .infinity }
        var eurPer1000Kcal: Double { per100g.kcal > 0 ? eurPerGram * 100 * 1000 / per100g.kcal : .infinity }
    }

    static func candidates(prices: PriceCatalog, foods: FoodCatalog) -> [Item] {
        prices.productsById.values.sorted { $0.id < $1.id }.compactMap { product -> Item? in
            guard let price = product.price, price > 0, let link = prices.purchasedFood(productId: product.id),
                  link.edibleYield > 0, let food = foods.food(code: link.code), !ignoredGroups.contains(food.group) else { return nil }
            let perGramBought: Double
            switch product.unit {
            case .piece:
                guard let pieceG = product.pieceG, pieceG > 0 else { return nil }
                perGramBought = price / pieceG
            case .g, .ml:
                perGramBought = price / 1000
            }
            return Item(name: product.label, aisle: product.aisle, per100g: food.per100g, eurPerGram: perGramBought / link.edibleYield)
        }
    }
}
