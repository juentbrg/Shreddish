import Foundation

/// Prix de référence d'un aliment Ciqual (spec 011).
public struct FoodPrice: Sendable, Equatable {
    /// € par kg acheté (par litre pour un liquide).
    public let eurPerKg: Double
    /// g mangés par g acheté (peau, noyau, jus d'une conserve) ; > 1 pour un aliment cuit qui gonfle.
    public let edibleYield: Double

    public init(eurPerKg: Double, edibleYield: Double = 1) {
        self.eurPerKg = eurPerKg
        self.edibleYield = edibleYield
    }

    /// € par kg mangé.
    public var eurPerEdibleKg: Double { edibleYield > 0 ? eurPerKg / edibleYield : eurPerKg }
}

/// Produit acheté en magasin auquel se rattachent un ou plusieurs aliments Ciqual (riz cru et cuit, œuf cru
/// et dur) : la liste de courses fusionne par produit, dans son unité d'achat (spec 012).
public struct PurchaseProduct: Sendable, Equatable {
    public let id: String
    public let label: String
    /// g, ml, ou pièce (œufs, fruits).
    public let unit: MeasureUnit
    /// Poids d'une pièce entière en g, pour l'unité pièce.
    public let pieceG: Double?
    public let aisle: Aisle
    /// Prix dans l'unité d'achat : € par kg (g), par litre (ml) ou par pièce ; `nil` si inconnu (spec 013).
    public let price: Double?
    /// Tailles de paquet vendues, dans l'unité d'achat (boîte de 400 g, boîte de 6 œufs) ; vide : au détail.
    public let packs: [Double]
    /// Jours où un paquet entamé reste bon (FR-2723, `ShelfLife`).
    public let keepsDays: Int
    /// Le reste d'un paquet entamé ne tient pas jusqu'à la semaine suivante : compté comme dépensé.
    public var perishable: Bool { keepsDays < ShelfLife.carryDays }
    /// Vendu aussi en vrac, à la pièce (spec 027, FR-2724) : oignons, carottes, pommes de terre.
    public let loose: Loose?
    /// Viande à la coupe (FR-2726) : achetée au poids, jamais en barquette ni surgelée sur la liste ; `packs` sert
    /// seulement à estimer le stock.
    public let weighed: Bool

    /// `keepsDays` absent : 3 jours pour un produit `perishable`, sinon produit qui se garde.
    public init(
        id: String, label: String, unit: MeasureUnit = .g, pieceG: Double? = nil, aisle: Aisle = .autre,
        price: Double? = nil, packs: [Double] = [], perishable: Bool = false, keepsDays: Int? = nil, loose: Loose? = nil,
        weighed: Bool = false
    ) {
        self.id = id
        self.label = label
        self.unit = unit
        self.pieceG = pieceG
        self.aisle = aisle
        self.price = price
        self.packs = packs.filter { $0 > 0 }.sorted()
        self.keepsDays = keepsDays ?? (perishable ? 3 : ShelfLife.pantryDays)
        self.loose = loose
        self.weighed = weighed
    }

    /// Vente en vrac d'un produit aussi vendu en filet ou en sachet (FR-2724) : au prix du catalogue, pièces entières ;
    /// le filet coûte `packDiscount` de moins au kg (hypothèse par produit, `tools/prices/foods.json`).
    public struct Loose: Sendable, Equatable {
        /// Poids d'une pièce moyenne en g.
        public let pieceG: Double
        /// Baisse du prix au kg en filet ou en sachet, de 0 à 1.
        public let packDiscount: Double

        public init(pieceG: Double, packDiscount: Double) {
            self.pieceG = pieceG
            self.packDiscount = packDiscount
        }
    }

    /// Coût de paquets entiers : prix au kg baissé en filet quand le produit se vend aussi en vrac (FR-2724).
    public func packCost(of quantity: Double) -> Double? {
        cost(of: quantity).map { $0 * (1 - (loose?.packDiscount ?? 0)) }
    }

    /// Coût d'une quantité dans l'unité d'achat (€ par kg ou L pour g et ml, € par pièce).
    public func cost(of quantity: Double) -> Double? {
        price.map { unit == .piece ? $0 * quantity : $0 * quantity / 1000 }
    }
}

/// Aliment rattaché à son produit : `edibleYield` g mangés par g acheté (peau, cuisson).
public struct PurchaseLink: Sendable, Equatable {
    public let product: PurchaseProduct
    public let edibleYield: Double
}

/// Morceau de viande d'un produit (spec 027) : de quoi comparer deux produits pour un achat malin.
public struct Cut: Sendable, Equatable {
    /// Animal (« porc », « poulet ») : seuls deux morceaux du même animal se comparent.
    public let animal: String
    /// Forme (« morceau », « hache ») : un haché ne remplace jamais un morceau.
    public let form: String
    /// g gardés par g acheté après préparation (os, peau, gras) ; 1 : prêt à cuire.
    public let yield: Double
    /// Préparation à la maison, clés traduites par l'application (« degraisser », « detailler »).
    public let prep: [String]
    /// Protéines et lipides pour 100 g paré.
    public let proteinG: Double
    public let fatG: Double

    public init(animal: String, form: String, yield: Double, prep: [String], proteinG: Double, fatG: Double) {
        self.animal = animal
        self.form = form
        self.yield = yield
        self.prep = prep
        self.proteinG = proteinG
        self.fatG = fatG
    }
}

/// Achat malin (spec 027), calculé : produit de la recette acheté sous la forme d'un autre morceau du même animal,
/// aux macros proches une fois paré et nettement moins cher au kg paré. Proposé à l'utilisateur, jamais imposé.
/// La ligne de courses garde l'identifiant du produit d'origine ; prix, formats et libellé sont ceux de
/// l'équivalent, quantité ramenée à la part gardée après préparation.
public struct SmartBuy: Sendable, Equatable {
    /// Produit nommé par la recette.
    public let original: PurchaseProduct
    /// Produit acheté à la place, sous l'identifiant de l'original.
    public let product: PurchaseProduct
    /// Identifiant du produit acheté (« porc filet »).
    public let productId: String
    /// g gardés de l'équivalent par g de l'original (parts gardées après préparation, rapportées).
    public let yield: Double
    /// Préparation de l'équivalent (clés).
    public let prep: [String]
    /// Frais : le reste se congèle (conseil affiché), compté comme stock gardé et non perdu.
    public let freeze: Bool
    /// Jours où l'équivalent se garde frais une fois entamé, avant congélation (FR-2723).
    public let freshDays: Int
    /// Prix au kg paré : original, équivalent.
    public let originalPerKg: Double
    public let perKg: Double

    /// Écart toléré sur les protéines (part) et les lipides (g pour 100 g), économie minimale au kg paré.
    static let proteinTolerance = 0.15
    static let extraFatG = 5.0
    static let minSaving = 0.3
}

/// Prix France (médiane des relevés Open Prices, licence ODbL) par code Ciqual, générés par
/// `tools/prices/build_prices.py`. Aliment absent : médiane de son groupe Ciqual, sinon de son rayon (spec 018).
public final class PriceCatalog: Sendable {
    public static var attribution: String {
        String(localized: "Prix : relevés Open Prices (Open Food Facts), licence ODbL.", bundle: .module)
    }

    public static let shared: PriceCatalog = {
        guard let url = Bundle.module.url(forResource: "prices", withExtension: "json"),
              let data = try? Data(contentsOf: url), let catalog = try? PriceCatalog(json: data) else {
            return PriceCatalog(prices: [:])
        }
        return catalog
    }()

    let prices: [Int: FoodPrice]
    /// Fourchette de prix au kg par groupe Ciqual (10e et 90e centiles de la table).
    let groupRanges: [Int: ClosedRange<Double>]
    /// Prix médian au kg par groupe Ciqual.
    let groupMedians: [Int: Double]
    /// Prix médian au kg (ou L) des produits de chaque rayon.
    let aisleMedians: [Aisle: Double]
    let links: [Int: PurchaseLink]
    /// Produits par libellé ou identifiant normalisé, pour les ingrédients sans code Ciqual.
    let productsByName: [String: PurchaseProduct]
    let productsById: [String: PurchaseProduct]
    /// Mots de l'identifiant de chaque produit, pour rattacher un nom libre (« tomates concassées en conserve »).
    let productWords: [(words: [String], product: PurchaseProduct)]
    /// Achats malins possibles par identifiant du produit d'origine (spec 027), calculés depuis les morceaux.
    let smartBuys: [String: SmartBuy]
    /// Morceaux de viande par identifiant de produit (spec 027).
    let cuts: [String: Cut]

    public init(
        prices: [Int: FoodPrice], groupRanges: [Int: ClosedRange<Double>] = [:], groupMedians: [Int: Double] = [:],
        links: [Int: PurchaseLink] = [:], cuts: [String: Cut] = [:]
    ) {
        self.prices = prices
        self.groupRanges = groupRanges
        self.groupMedians = groupMedians
        self.links = links
        var byAisle: [Aisle: [Double]] = [:]
        // Produits toujours préparés avant d'être mangés (gluten → seitan) : prix au kg acheté, pas au kg mangé.
        let products = Dictionary(links.values.filter { $0.edibleYield <= 1 }.map { ($0.product.id, $0.product) }) { first, _ in first }.values
        for product in products where product.unit != .piece {
            if let price = product.price { byAisle[product.aisle, default: []].append(price) }
        }
        aisleMedians = byAisle.mapValues { $0.sorted()[$0.count / 2] }
        var byName: [String: PurchaseProduct] = [:]
        var byId: [String: PurchaseProduct] = [:]
        // Ordre des codes : même libellé pour deux produits, le dernier gagne, identique à chaque lancement.
        for product in links.sorted(by: { $0.key < $1.key }).map(\.value.product) {
            byName[TextNormalizer.singular(product.label)] = product
            byName[TextNormalizer.singular(product.id)] = product
            byId[product.id] = product
        }
        productsByName = byName
        productsById = byId
        productWords = byId.values.map { (TextNormalizer.words($0.id), $0) }.sorted { $0.product.id < $1.product.id }
        smartBuys = Self.smartBuys(products: byId, cuts: cuts)
        self.cuts = cuts
    }

    /// Produit par identifiant (clé d'une ligne de courses).
    public func product(id: String) -> PurchaseProduct? { productsById[id] }

    /// Produits du catalogue (ajout au stock, FR-2725).
    public var products: [PurchaseProduct] { Array(productsById.values) }

    /// Achat malin possible d'un produit, par son identifiant (clé de ligne de courses).
    public func smartBuy(productId: String) -> SmartBuy? { smartBuys[productId] }

    /// Pour chaque produit, le morceau du même animal et de même forme, aux macros proches une fois paré, le moins
    /// cher au kg paré s'il l'est d'au moins 30 %.
    static func smartBuys(products: [String: PurchaseProduct], cuts: [String: Cut]) -> [String: SmartBuy] {
        var result: [String: SmartBuy] = [:]
        for (id, cut) in cuts {
            guard let original = products[id], let price = original.price, original.unit == .g else { continue }
            let originalPerKg = price / cut.yield
            let best = cuts.compactMap { otherId, other -> (id: String, perKg: Double)? in
                guard otherId != id, other.animal == cut.animal, other.form == cut.form,
                      let product = products[otherId], product.unit == .g, let otherPrice = product.price,
                      abs(other.proteinG - cut.proteinG) <= cut.proteinG * SmartBuy.proteinTolerance,
                      other.fatG <= cut.fatG + SmartBuy.extraFatG else { return nil }
                let perKg = otherPrice / other.yield
                return perKg <= originalPerKg * (1 - SmartBuy.minSaving) ? (otherId, perKg) : nil
            }
            .min { ($0.perKg, $0.id) < ($1.perKg, $1.id) }
            guard let best, let target = products[best.id], let bestCut = cuts[best.id] else { continue }
            let product = PurchaseProduct(
                id: id, label: target.label, unit: target.unit, pieceG: target.pieceG, aisle: target.aisle,
                price: target.price, packs: target.packs, keepsDays: target.perishable ? ShelfLife.frozenDays : target.keepsDays,
                weighed: target.weighed
            )
            result[id] = SmartBuy(
                original: original, product: product, productId: best.id, yield: bestCut.yield / cut.yield,
                prep: bestCut.prep, freeze: target.perishable, freshDays: target.keepsDays, originalPerKg: BudgetMath.cents(originalPerKg),
                perKg: BudgetMath.cents(best.perKg)
            )
        }
        return result
    }

    /// Aliment Ciqual « tel qu'acheté » d'un produit (part mangée ≤ 1 la plus haute : cru, égoutté), pour
    /// exprimer un reste en quantité mangeable.
    /// Produit toujours préparé avant d'être mangé (gluten → seitan maison, spec 027) : l'aliment préparé.
    public func purchasedFood(productId: String) -> (code: Int, edibleYield: Double)? {
        let all = links.filter { $0.value.product.id == productId }
        let raw = all.filter { $0.value.edibleYield <= 1 }
            .max { ($0.value.edibleYield, -$0.key) < ($1.value.edibleYield, -$1.key) }
        return (raw ?? all.min { ($0.value.edibleYield, $0.key) < ($1.value.edibleYield, $1.key) })
            .map { ($0.key, $0.value.edibleYield) }
    }

    convenience init(json: Data) throws {
        struct File: Decodable {
            let foods: [String: [JSONCell]]
            let groups: [String: [Double]]
            let products: [String: [JSONCell]]?
            let cuts: [String: [JSONCell]]?
        }
        let file = try JSONDecoder().decode(File.self, from: json)
        var products: [String: PurchaseProduct] = [:]
        for (id, row) in file.products ?? [:] { products[id] = Self.product(id: id, row: row) }
        var prices: [Int: FoodPrice] = [:]
        var links: [Int: PurchaseLink] = [:]
        for (code, row) in file.foods {
            guard let code = Int(code) else { continue }
            let yield = row.count > 1 ? row[1].number ?? 1 : 1
            if let price = row.first?.number { prices[code] = FoodPrice(eurPerKg: price, edibleYield: yield) }
            if row.count > 2, let product = row[2].text.flatMap({ products[$0] }), yield > 0 {
                links[code] = PurchaseLink(product: product, edibleYield: yield)
            }
        }
        var ranges: [Int: ClosedRange<Double>] = [:]
        var medians: [Int: Double] = [:]
        // [10e centile, médiane, 90e centile] ; ancien format sans médiane : milieu de la fourchette.
        for (group, row) in file.groups {
            guard let group = Int(group), row.count >= 2, let low = row.first, let high = row.last, low <= high else { continue }
            ranges[group] = low...high
            medians[group] = row.count >= 3 ? row[1] : (low + high) / 2
        }
        // Morceau : [animal, forme, part gardée, préparation, protéines, lipides].
        var cuts: [String: Cut] = [:]
        for (id, row) in file.cuts ?? [:] {
            guard row.count >= 6, let animal = row[0].text, let form = row[1].text, let yield = row[2].number,
                  yield > 0, yield <= 1, let protein = row[4].number, let fat = row[5].number else { continue }
            let prep = (row[3].text ?? "").split(separator: ",").map(String.init)
            cuts[id] = Cut(animal: animal, form: form, yield: yield, prep: prep, proteinG: protein, fatG: fat)
        }
        self.init(prices: prices, groupRanges: ranges, groupMedians: medians, links: links, cuts: cuts)
    }

    /// Ligne `products` (libellé, unité d'achat, poids d'une pièce, rayon, prix, paquets, conservation, vrac, à la
    /// coupe) ; `nil` si invalide.
    private static func product(id: String, row: [JSONCell]) -> PurchaseProduct? {
        guard row.count >= 4, let label = row[0].text, let unit = row[1].text.flatMap(MeasureUnit.init(rawValue:)) else {
            return nil
        }
        let pieceG = row[2].number.flatMap { $0 > 0 ? $0 : nil }
        guard unit != .piece || pieceG != nil else { return nil }
        let aisle = row[3].text.flatMap(Aisle.init(rawValue:)) ?? .autre
        let cell = { (index: Int) in row.indices.contains(index) ? row[index] : JSONCell.null }
        return PurchaseProduct(
            id: id, label: label, unit: unit, pieceG: pieceG, aisle: aisle, price: cell(4).number,
            packs: cell(5).numbers, keepsDays: cell(6).number.map { Int($0) }, loose: loose(cell(7).numbers),
            weighed: cell(8).number == 1
        )
    }

    /// Colonne vrac : `[poids d'une pièce, baisse du filet]`, vide sinon (FR-2724).
    private static func loose(_ cells: [Double]) -> PurchaseProduct.Loose? {
        guard cells.count == 2, cells[0] > 0, (0..<1).contains(cells[1]) else { return nil }
        return PurchaseProduct.Loose(pieceG: cells[0], packDiscount: cells[1])
    }

    public func price(code: Int) -> FoodPrice? { prices[code] }

    /// Produit acheté : par code Ciqual, sinon par nom exact (« Œufs », « avocat »), sinon par mots (spec 020 :
    /// « Mélange de légumes surgelés » et « légumes surgelés » sur une seule ligne de courses).
    public func purchase(for ingredient: IngredientDTO) -> PurchaseLink? {
        if let link = ingredient.foodCode.flatMap({ links[$0] }) { return link }
        let product = productsByName[TextNormalizer.singular(ingredient.name)] ?? product(matching: ingredient.name)
        return product.map { PurchaseLink(product: $0, edibleYield: 1) }
    }

    /// Mots qui changent le poids acheté (riz cuit) : sans part comestible connue, pas de rattachement par mots.
    /// Cuissons du pipeline de prix (`tools/prices/build_prices.py`, COOKED), au singulier sans accents, sauf les mots
    /// qui nomment aussi un produit acheté tel quel (« poêlée de légumes », « frites », « blé dur », « œuf dur »).
    static let cookedWords: Set<String> = [
        "cuit", "cuite", "bouilli", "bouillie", "vapeur", "roti", "rotie", "grille", "grillee", "frit", "poche", "pochee",
    ]

    /// Produit dont tous les mots de l'identifiant figurent dans le nom : le plus précis (« coulis tomate »
    /// avant « tomate »), puis celui nommé en premier (« compote de pommes » : compote).
    func product(matching name: String) -> PurchaseProduct? {
        let words = TextNormalizer.words(name)
        guard !words.isEmpty, Self.cookedWords.isDisjoint(with: words) else { return nil }
        // Score : mots de l'identifiant d'abord, position du premier mot ensuite (noms de moins de 100 mots).
        let candidates = productWords.compactMap { entry -> (score: Int, product: PurchaseProduct)? in
            guard !entry.words.isEmpty, entry.words.allSatisfy(words.contains),
                  let position = words.firstIndex(of: entry.words[0]) else { return nil }
            return (entry.words.count * 100 - position, entry.product)
        }
        return candidates.max { $0.score < $1.score }?.product
    }

    /// Prix unitaire dans l'unité de l'ingrédient (€/kg, €/L ou €/pièce) : prix de la table, sinon médiane du
    /// groupe Ciqual, sinon du rayon (spec 018) ; `nil` si rien n'est connu.
    public func unitPrice(for ingredient: IngredientDTO, group: Int?) -> Double? {
        guard let unit = ingredient.measureUnit else { return ingredient.unitPriceEur }
        let perKg = ingredient.foodCode.flatMap { prices[$0] }.map { (bought: $0.eurPerKg, eaten: $0.eurPerEdibleKg) }
            ?? fallbackPerKg(group: group, aisle: ingredient.aisle).map { (bought: $0, eaten: $0) }
        guard let perKg else { return ingredient.unitPriceEur }
        switch unit {
        case .g, .ml: return BudgetMath.cents(perKg.eaten)
        case .piece:
            // Poids d'une pièce entière : prix au kg acheté, sans part comestible.
            guard let pieceG = ingredient.pieceG, pieceG > 0 else { return ingredient.unitPriceEur }
            return BudgetMath.cents(perKg.bought * pieceG / 1000)
        }
    }

    /// Prix au kg d'un aliment absent de la table : médiane de son groupe Ciqual, sinon de son rayon.
    func fallbackPerKg(group: Int?, aisle: Aisle) -> Double? {
        group.flatMap { groupMedians[$0] } ?? aisleMedians[aisle]
    }
}

/// Cellule d'une ligne de `prices.json` : nombre, texte ou null.
enum JSONCell: Decodable {
    case number(Double), text(String), list([Double]), null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else if let list = try? container.decode([Double].self) {
            self = .list(list)
        } else {
            self = .text(try container.decode(String.self))
        }
    }

    var number: Double? { if case let .number(value) = self { value } else { nil } }
    var text: String? { if case let .text(value) = self { value } else { nil } }
    var numbers: [Double] { if case let .list(value) = self { value } else { [] } }
}
