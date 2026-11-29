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
    /// Se perd une fois ouvert (frais, conserve) : le reste d'un paquet est compté comme dépensé.
    public let perishable: Bool

    public init(
        id: String, label: String, unit: MeasureUnit = .g, pieceG: Double? = nil, aisle: Aisle = .autre,
        price: Double? = nil, packs: [Double] = [], perishable: Bool = false
    ) {
        self.id = id
        self.label = label
        self.unit = unit
        self.pieceG = pieceG
        self.aisle = aisle
        self.price = price
        self.packs = packs.filter { $0 > 0 }.sorted()
        self.perishable = perishable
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

/// Achat malin (spec 027) : produit cher (filet mignon) acheté sous la forme d'un équivalent moins cher (rôti de
/// porc), paré à la maison. La ligne de courses garde l'identifiant du produit d'origine ; prix, formats et libellé
/// sont ceux de l'équivalent, quantité ramenée à la part gardée après parage.
public struct SmartBuy: Sendable, Equatable {
    /// Produit nommé par la recette.
    public let original: PurchaseProduct
    /// Produit acheté à la place, sous l'identifiant de l'original.
    public let product: PurchaseProduct
    /// g gardés par g acheté après parage (gras, os).
    public let yield: Double
    /// Conseil de préparation, clé traduite par l'application (« trim_freeze »).
    public let tip: String
}

/// Prix France (médiane des relevés Open Prices, licence ODbL) par code Ciqual, générés par
/// `tools/prices/build_prices.py`. Aliment absent : médiane de son groupe Ciqual, sinon de son rayon (spec 018).
public final class PriceCatalog: Sendable {
    public static let attribution = "Prix : relevés Open Prices (Open Food Facts), licence ODbL."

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
    /// Achats malins par identifiant du produit d'origine (spec 027).
    let smartBuys: [String: SmartBuy]

    public init(
        prices: [Int: FoodPrice], groupRanges: [Int: ClosedRange<Double>] = [:], groupMedians: [Int: Double] = [:],
        links: [Int: PurchaseLink] = [:], smartBuys: [String: SmartBuy] = [:]
    ) {
        // Achat malin : aliments de l'original au prix de l'équivalent, part mangée réduite du parage.
        var prices = prices
        var links = links
        for (code, link) in links {
            guard let swap = smartBuys[link.product.id], let price = swap.product.price else { continue }
            let yield = link.edibleYield * swap.yield
            links[code] = PurchaseLink(product: swap.product, edibleYield: yield)
            prices[code] = FoodPrice(eurPerKg: price, edibleYield: yield)
        }
        self.prices = prices
        self.groupRanges = groupRanges
        self.groupMedians = groupMedians
        self.links = links
        self.smartBuys = smartBuys
        var byAisle: [Aisle: [Double]] = [:]
        let products = Dictionary(links.values.map { ($0.product.id, $0.product) }) { first, _ in first }.values
        for product in products where product.unit != .piece {
            if let price = product.price { byAisle[product.aisle, default: []].append(price) }
        }
        aisleMedians = byAisle.mapValues { $0.sorted()[$0.count / 2] }
        var byName: [String: PurchaseProduct] = [:]
        var byId: [String: PurchaseProduct] = [:]
        for product in links.values.map(\.product) {
            // Achat malin : rattaché par le nom de l'original (« filet mignon »), jamais par celui de l'équivalent.
            byName[TextNormalizer.singular(smartBuys[product.id]?.original.label ?? product.label)] = product
            byName[TextNormalizer.singular(product.id)] = product
            byId[product.id] = product
        }
        productsByName = byName
        productsById = byId
        productWords = byId.values.map { (TextNormalizer.words($0.id), $0) }.sorted { $0.product.id < $1.product.id }
    }

    /// Produit par identifiant (clé d'une ligne de courses).
    public func product(id: String) -> PurchaseProduct? { productsById[id] }

    /// Achat malin d'un produit, par son identifiant (clé de ligne de courses).
    public func smartBuy(productId: String) -> SmartBuy? { smartBuys[productId] }

    /// Aliment Ciqual « tel qu'acheté » d'un produit (part mangée ≤ 1 la plus haute : cru, égoutté), pour
    /// exprimer un reste en quantité mangeable.
    public func purchasedFood(productId: String) -> (code: Int, edibleYield: Double)? {
        links.filter { $0.value.product.id == productId && $0.value.edibleYield <= 1 }
            .max { ($0.value.edibleYield, -$0.key) < ($1.value.edibleYield, -$1.key) }
            .map { ($0.key, $0.value.edibleYield) }
    }

    convenience init(json: Data) throws {
        struct File: Decodable {
            let foods: [String: [JSONCell]]
            let groups: [String: [Double]]
            let products: [String: [JSONCell]]?
            let swaps: [String: [JSONCell]]?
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
        // Achat malin : [produit acheté, part gardée, libellé, conseil].
        var smartBuys: [String: SmartBuy] = [:]
        for (id, row) in file.swaps ?? [:] {
            guard row.count >= 4, let original = products[id], let target = row[0].text.flatMap({ products[$0] }),
                  let yield = row[1].number, yield > 0, yield <= 1, let label = row[2].text, let tip = row[3].text else { continue }
            let product = PurchaseProduct(
                id: id, label: label, unit: target.unit, pieceG: target.pieceG, aisle: target.aisle, price: target.price,
                packs: target.packs, perishable: target.perishable
            )
            smartBuys[id] = SmartBuy(original: original, product: product, yield: yield, tip: tip)
        }
        self.init(prices: prices, groupRanges: ranges, groupMedians: medians, links: links, smartBuys: smartBuys)
    }

    /// Ligne `products` (libellé, unité d'achat, poids d'une pièce, rayon, prix, paquets, périssable) ;
    /// `nil` si invalide.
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
            packs: cell(5).numbers, perishable: (cell(6).number ?? 0) > 0
        )
    }

    public func price(code: Int) -> FoodPrice? { prices[code] }

    /// Produit acheté : par code Ciqual, sinon par nom exact (« Œufs », « avocat »), sinon par mots (spec 020 :
    /// « Mélange de légumes surgelés » et « légumes surgelés » sur une seule ligne de courses).
    public func purchase(for ingredient: IngredientDTO) -> PurchaseLink? {
        if let link = ingredient.foodCode.flatMap({ links[$0] }) { return link }
        let product = productsByName[TextNormalizer.singular(ingredient.name)] ?? product(matching: ingredient.name)
        return product.map { PurchaseLink(product: $0, edibleYield: smartBuys[$0.id]?.yield ?? 1) }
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
