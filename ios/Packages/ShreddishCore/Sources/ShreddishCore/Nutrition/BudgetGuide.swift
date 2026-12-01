import Foundation

/// Repères de budget tirés du catalogue de prix (spec 027, FR-2707 à FR-2713) : sources de protéines avec leur prix
/// (envoyées à l'IA), produits courants les moins chers et produits chers à éviter, prix plafond des protéines pour
/// un budget, coût minimum estimé d'une période pour des cibles données (montré avant de générer). Prix moyens
/// France, euros, une portion ; produits interdits par les exclusions, allergies ou régimes écartés.
public struct BudgetGuide: Sendable, Equatable {
    /// Source de protéines : prix pour 100 g de protéines mangées, protéines pour 100 g, source maigre (assez
    /// dense pour porter seule la protéine d'un repas en gardant les kcal).
    public struct Protein: Codable, Sendable, Equatable {
        public var name: String
        public var eurPer100gProtein: Double
        public var proteinG: Double
        public var lean: Bool
        /// Protéine principale qu'elle donne à un repas (`VarietyCheck.mainProtein` : « porc », « poulet »), FR-2719.
        public var word: String = ""

        enum CodingKeys: String, CodingKey {
            case name, eurPer100gProtein, proteinG, lean
        }
    }

    /// Marge du budget sur le minimum (FR-2713), calculée par l'application : l'IA ne fait pas le calcul.
    public enum Level: String, Codable, Sendable {
        case tight, normal, comfortable
    }

    /// Toutes les sources, de la moins chère à la plus chère.
    public var proteins: [Protein]
    /// Produits courants les moins chers : féculents, huile, fruits et légumes.
    public var cheap: [String]
    /// Produits chers hors protéines (plus petit paquet ≥ 2,50 €) : huile d'olive, oléagineux, sauces…
    public var pricey: [String]
    /// Coût d'un jour au plus bas pour les cibles (€ France, une portion), hors paquets ; 0 si inconnu.
    public var floorPerDayEur: Double
    /// Part du minimum hors sources de protéines (féculents, huile, fruits et légumes), par jour.
    var otherPerDayEur: Double
    /// Prix moyen des sources maigres les moins chères, € pour 100 g de protéines.
    var cheapestEurPer100gProtein: Double
    /// Protéines à apporter par les sources maigres au minimum (le reste vient des féculents et légumes), g.
    var leanProteinG: Double

    /// Protéines : au moins 7 g pour 100 g (fromage blanc) et un quart des kcal (pâtes et pain écartés).
    static let minProtein = 7.0
    /// Groupes Ciqual écartés des repères chiffrés : boissons (café) et aides culinaires (épices, bouillon), sauf
    /// les aides culinaires riches en protéines (seitan, soja texturé, tofu : au moins 12 g pour 100 g).
    static let ignoredGroups: Set<Int> = [6, 10]
    static let culinaryProteinG = 12.0
    /// Astuces (FR-2715) : produits proposés à l'IA seulement une fois acceptés, sous le nom de ce qui est mangé.
    public static let hackProducts: [String: String] = [
        "gluten ble": "Seitan maison", "soja texture": "Protéines de soja texturées réhydratées",
    ]
    static let minProteinShare = 0.25
    /// Source maigre : au moins 45 % des kcal en protéines (poulet, porc maigre, fromage blanc, thon ; pas les
    /// légumineuses, fromages affinés ni œufs, gardés en complément).
    static let leanProteinShare = 0.45
    /// Minimum : kcal par les 3 féculents les moins chers ; protéines par les sources maigres les moins chères, autant
    /// que la façon de manger en mêle (`Variety`, FR-2719 : 2 en routine, 3 équilibré, 4 varié).
    static let floorSources = 3
    /// Fruits et légumes comptés au plus bas : 400 g par jour.
    static let produceGramsPerDay = 400.0
    /// Paquets entiers sur le ticket (mesuré le 2026-11-30 : ticket ≈ +10 à +22 % du mangé, restes reportés
    /// compris) ; paquets entamés au détail sinon.
    static func packagingMargin(_ basis: BudgetBasis) -> Double { basis == .checkout ? 1.2 : 1.1 }
    /// Le plafond des protéines est une moyenne visée : marge pour en mêler de plus chères.
    static let ceilingHeadroom = 1.5
    /// Groupes Ciqual : produits céréaliers (féculents), matières grasses.
    static let starchGroup = 3
    static let fatGroup = 9
    /// Féculent : au moins 60 % des kcal en glucides.
    static let starchCarbShare = 0.6
    /// Ingrédients de recette, jamais le féculent d'un repas (le moins cher aux 1 000 kcal sinon).
    static let recipeOnly: Set<String> = ["farine"]
    /// Listes `cheap` : féculents, huiles, fruits et légumes.
    static let cheapStarches = 4
    static let cheapFats = 1
    static let cheapVegetables = 6
    static let cheapFruits = 3
    /// Produit cher : plus petit paquet à partir de 2,50 €, hors sources de protéines, féculents, viandes et
    /// crèmerie (sauf beurre) ; fruits et légumes seulement au-delà de 2 fois le prix au kg médian du rayon.
    static let priceyPackEur = 2.5
    static let priceyProduceFactor = 2.0
    /// `budget_level` : budget ÷ minimum.
    static let tightRatio = 1.15
    static let comfortableRatio = 1.6

    /// Repères pour `targets` (une portion, un jour), hors produits exclus. `accepted` : achats malins appliqués
    /// (FR-2718), sous le nom du produit acheté ; morceaux à préparer (poulet entier, rôti à dégraisser) jamais
    /// envoyés comme sources sinon (FR-2711).
    public static func make(
        targets: MacroTotals, excluded: [String] = [], allergies: [String] = [], diets: [Diet] = [],
        accepted: Set<String> = [], variety: Variety = .balanced, prices: PriceCatalog = .shared, foods: FoodCatalog = .shared
    ) -> BudgetGuide {
        let all = candidates(prices: prices, foods: foods, accepted: accepted).filter { item in
            let probe = MealDTO(
                type: .lunch, name: "", ingredients: [IngredientDTO(name: item.name, quantity: 100, unit: "g", aisle: item.aisle, costEur: 0)],
                steps: [], prepMinutes: 0, costEur: 0, kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, prepSessionRef: nil
            )
            return AIOutputValidator.excludedFood(in: probe, excluded: excluded) == nil
                && AllergyGuard.conflict(in: probe, allergies: allergies) == nil
                && Diet.violation(in: probe, diets: diets) == nil
        }
        let items = all.filter { !$0.isCondiment }
        let proteins = items.filter(\.isProtein)
            .sorted { ($0.eurPer100gProtein, $0.name) < ($1.eurPer100gProtein, $1.name) }
        let picks = Array(proteins.filter { $0.proteinShare >= leanProteinShare }.prefix(variety.floorSources))
        guard !picks.isEmpty, targets.kcal > 0 else {
            return BudgetGuide(
                proteins: [], cheap: [], pricey: [], floorPerDayEur: 0, otherPerDayEur: 0, cheapestEurPer100gProtein: 0,
                leanProteinG: 0
            )
        }
        let starches = items.filter(\.isStarch).sorted { ($0.eurPer1000Kcal, $0.name) < ($1.eurPer1000Kcal, $1.name) }
        let fats = items.filter { $0.group == fatGroup }.sorted { ($0.eurPer1000Kcal, $0.name) < ($1.eurPer1000Kcal, $1.name) }
        let produce = items.filter(\.isProduce).sorted { ($0.eurPerGram, $0.name) < ($1.eurPerGram, $1.name) }
        let floor = Floor(targets: targets, lean: picks, starches: Array(starches.prefix(floorSources)), fat: fats.first, produce: produce)
        // Fruits vendus à la pièce, légumes au poids.
        let cheap = Array(starches.prefix(cheapStarches)) + Array(fats.prefix(cheapFats))
            + Array(produce.filter { !$0.byPiece }.prefix(cheapVegetables)) + Array(produce.filter(\.byPiece).prefix(cheapFruits))
        let cheapNames = Set(cheap.map(\.name))
        let produceMedian = produce.isEmpty ? 0 : produce[produce.count / 2].eurPerGram
        let pricey = all.filter { item in
            guard !item.isStarch, !item.isProtein || item.isCondiment, !cheapNames.contains(item.name),
                  (item.smallestPackEur ?? 0) >= priceyPackEur,
                  item.group == fatGroup || ![.viandePoisson, .cremerie].contains(item.aisle) else { return false }
            return !item.isProduce || item.eurPerGram >= produceMedian * priceyProduceFactor
        }
        .sorted { ($0.smallestPackEur ?? 0, $0.name) > ($1.smallestPackEur ?? 0, $1.name) }
        return BudgetGuide(
            proteins: proteins.map {
                Protein(
                    name: $0.name, eurPer100gProtein: BudgetMath.cents($0.eurPer100gProtein), proteinG: $0.per100g.proteinG,
                    lean: $0.proteinShare >= leanProteinShare, word: $0.word
                )
            },
            cheap: cheap.map(\.name), pricey: pricey.map(\.name),
            floorPerDayEur: BudgetMath.cents(floor.proteinCost + floor.otherCost), otherPerDayEur: floor.otherCost,
            cheapestEurPer100gProtein: floor.eurPer100gProtein, leanProteinG: floor.leanProteinG
        )
    }

    /// Coût minimum estimé de `days` jours pour `portions` portions, paquets compris selon la base du budget.
    public func minimumEur(days: Int, portions: Double = 1, basis: BudgetBasis = .checkout) -> Double {
        BudgetMath.cents(floorPerDayEur * Double(days) * portions * Self.packagingMargin(basis))
    }

    /// Prix le plus haut d'une source de protéines (€ pour 100 g de protéines) pour un budget d'un jour, une portion :
    /// ce qui reste après féculents, fruits et légumes, paquets compris, réparti sur les protéines à apporter par
    /// les sources maigres, avec une marge pour en mêler de plus chères. Jamais sous les sources maigres les moins
    /// chères.
    public func proteinCeiling(dailyBudgetEur: Double) -> Double {
        guard leanProteinG > 0 else { return BudgetMath.cents(cheapestEurPer100gProtein * Self.ceilingHeadroom) }
        let allowance = (dailyBudgetEur / Self.packagingMargin(.checkout) - otherPerDayEur) / (leanProteinG / 100)
        return BudgetMath.cents(max(allowance, cheapestEurPer100gProtein) * Self.ceilingHeadroom)
    }

    /// Marge d'un budget d'un jour (une portion, sur le ticket) au-dessus du minimum ; `nil` si minimum inconnu.
    public func level(dailyBudgetEur: Double) -> Level? {
        guard floorPerDayEur > 0 else { return nil }
        let ratio = dailyBudgetEur / (floorPerDayEur * Self.packagingMargin(.checkout))
        return ratio < Self.tightRatio ? .tight : ratio >= Self.comfortableRatio ? .comfortable : .normal
    }

    /// Jour au plus bas : protéines des féculents et légumes déduites, protéines manquantes par les sources
    /// maigres, kcal restantes par les féculents, lipides manquants par l'huile la moins chère (FR-2712).
    struct Floor {
        var leanProteinG = 0.0
        var eurPer100gProtein = 0.0
        var proteinCost = 0.0
        var otherCost = 0.0

        init(targets: MacroTotals, lean: [Item], starches: [Item], fat: Item?, produce: [Item]) {
            func mean(_ list: [Item], _ value: (Item) -> Double) -> Double {
                list.isEmpty ? 0 : list.map(value).reduce(0, +) / Double(list.count)
            }
            eurPer100gProtein = mean(lean, \.eurPer100gProtein)
            let leanKcal = mean(lean) { $0.per100g.kcal / max($0.per100g.proteinG, 1) }
            let leanFat = mean(lean) { $0.per100g.fatG / max($0.per100g.proteinG, 1) }
            let starchProtein = mean(starches) { $0.per100g.proteinG / max($0.per100g.kcal, 1) }
            let starchFat = mean(starches) { $0.per100g.fatG / max($0.per100g.kcal, 1) }
            let grams = produce.isEmpty ? 0 : BudgetGuide.produceGramsPerDay
            let produceKcal = mean(produce) { $0.per100g.kcal } * grams / 100
            let produceProtein = mean(produce) { $0.per100g.proteinG } * grams / 100
            let produceFat = mean(produce) { $0.per100g.fatG } * grams / 100
            // Point fixe : chaque terme dépend faiblement des autres, quelques tours suffisent.
            var lean = 0.0, starch = 0.0, oil = 0.0
            for _ in 0..<20 {
                starch = max(0, targets.kcal - lean * leanKcal - oil - produceKcal)
                lean = max(0, targets.proteinG - starch * starchProtein - produceProtein)
                oil = fat == nil ? 0 : max(0, targets.fatG - lean * leanFat - starch * starchFat - produceFat) * 9
            }
            leanProteinG = lean
            proteinCost = lean / 100 * eurPer100gProtein
            let produceCost = produce.isEmpty ? 0 : produce[produce.count / 2].eurPerGram * grams
            otherCost = starch / 1000 * mean(starches, \.eurPer1000Kcal) + oil / 1000 * (fat?.eurPer1000Kcal ?? 0) + produceCost
        }
    }

    /// Produit du catalogue avec son aliment Ciqual tel que mangé.
    struct Item: Sendable {
        let id: String
        let name: String
        let aisle: Aisle
        let group: Int
        let per100g: MacroTotals
        /// € par g mangé.
        let eurPerGram: Double
        /// Prix du plus petit paquet vendu ; `nil` au détail.
        let smallestPackEur: Double?
        /// Vendu à la pièce (fruits, œufs).
        let byPiece: Bool
        /// Premier mot de l'aliment Ciqual (protéine principale d'un repas).
        var word = ""

        var proteinShare: Double { per100g.kcal > 0 ? per100g.proteinG * 4 / per100g.kcal : 0 }
        var eurPer100gProtein: Double { per100g.proteinG > 0 ? eurPerGram * 100 * 100 / per100g.proteinG : .infinity }
        var eurPer1000Kcal: Double { per100g.kcal > 0 ? eurPerGram * 100 * 1000 / per100g.kcal : .infinity }
        var isProtein: Bool { per100g.proteinG >= BudgetGuide.minProtein && proteinShare >= BudgetGuide.minProteinShare }
        var isCondiment: Bool { BudgetGuide.ignoredGroups.contains(group) && per100g.proteinG < BudgetGuide.culinaryProteinG }
        var isStarch: Bool {
            group == BudgetGuide.starchGroup && !BudgetGuide.recipeOnly.contains(id) && per100g.kcal > 0
                && per100g.carbsG * 4 / per100g.kcal >= BudgetGuide.starchCarbShare
        }
        var isProduce: Bool { (aisle == .fruitsLegumes || aisle == .surgeles) && !isProtein && group != BudgetGuide.starchGroup }
    }

    /// Produits chiffrés du catalogue. Morceau à préparer (FR-2711) écarté ; achat malin appliqué : le morceau
    /// courant au prix et sous le nom de l'équivalent préparé ; astuce (FR-2715) seulement acceptée.
    static func candidates(prices: PriceCatalog, foods: FoodCatalog, accepted: Set<String> = []) -> [Item] {
        prices.productsById.values.sorted { $0.id < $1.id }.compactMap { product -> Item? in
            guard prices.cuts[product.id]?.prep.isEmpty ?? true,
                  hackProducts[product.id] == nil || accepted.contains(product.id) else { return nil }
            guard let price = product.price, price > 0, let link = prices.purchasedFood(productId: product.id),
                  link.edibleYield > 0, let food = foods.food(code: link.code) else { return nil }
            var perGramBought: Double
            let pack: Double?
            switch product.unit {
            case .piece:
                guard let pieceG = product.pieceG, pieceG > 0 else { return nil }
                perGramBought = price / pieceG
                pack = product.packs.min().map { $0 * price }
            case .g, .ml:
                perGramBought = price / 1000
                pack = product.packs.min().map { $0 * price / 1000 }
            }
            var name = hackProducts[product.id] ?? product.label
            if accepted.contains(product.id), let smartBuy = prices.smartBuy(productId: product.id), smartBuy.originalPerKg > 0 {
                perGramBought *= smartBuy.perKg / smartBuy.originalPerKg
                name = BudgetHack.ingredientName(smartBuy)
            }
            return Item(
                id: product.id, name: name, aisle: product.aisle, group: food.group,
                per100g: food.per100g,
                eurPerGram: perGramBought / link.edibleYield, smallestPackEur: pack, byPiece: product.unit == .piece,
                word: FoodMatcher.tokens(food.name).first ?? ""
            )
        }
    }
}
