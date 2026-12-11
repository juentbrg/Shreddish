import Foundation

/// Article ajouté à la main dans « Gérer mon stock » (spec 027, FR-2725) : produit du catalogue, quantité achetée
/// (g, ml ou pièces) exacte ou estimée, jour d'ajout. Réglage de l'appareil (UserDefaults) : pas de champ de schéma.
public struct ManualStockItem: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var productId: String
    /// Quantité dans l'unité d'achat du produit, telle qu'achetée (avant part comestible).
    public var quantity: Double
    /// Numéro de jour (`LocalDay.julianDayNumber`) de l'ajout : début de sa conservation.
    public var addedDay: Int
    /// Estimée (paquet à moitié…) plutôt que pesée : montrée « ~ ».
    public var estimated: Bool
    /// Version surgelée d'un produit frais (haricots verts surgelés) : rayon surgelés, 8 mois de conservation.
    public var frozen: Bool

    public init(id: UUID = UUID(), productId: String, quantity: Double, addedDay: Int, estimated: Bool, frozen: Bool = false) {
        self.id = id
        self.productId = productId
        self.quantity = quantity
        self.addedDay = addedDay
        self.estimated = estimated
        self.frozen = frozen
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        productId = try container.decode(String.self, forKey: .productId)
        quantity = try container.decode(Double.self, forKey: .quantity)
        addedDay = try container.decode(Int.self, forKey: .addedDay)
        estimated = try container.decode(Bool.self, forKey: .estimated)
        // Articles enregistrés avant l'option : frais.
        frozen = try container.decodeIfPresent(Bool.self, forKey: .frozen) ?? false
    }
}

/// Stock tenu à la main (FR-2725) : articles ajoutés, et stock calculé déclaré épuisé (« Je n'en ai plus »).
public enum ManualStock {
    public static let itemsKey = "manualStock"
    /// Clé d'achat (`ShoppingLine.key`) → jour : le stock calculé de ce produit acheté jusqu'à ce jour est épuisé.
    public static let removalsKey = "stockRemovals"
    /// Suite de réglages liée à la tâche (tests en parallèle) ; `nil` : réglages de l'appareil.
    @TaskLocal public static var suiteName: String?
    /// Réglages lus et écrits.
    public static var store: UserDefaults { suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    public static func items(in defaults: UserDefaults = store) -> [ManualStockItem] {
        defaults.data(forKey: itemsKey).flatMap { try? JSONDecoder().decode([ManualStockItem].self, from: $0) } ?? []
    }

    public static func save(_ items: [ManualStockItem], in defaults: UserDefaults = store) {
        defaults.set(try? JSONEncoder().encode(items), forKey: itemsKey)
    }

    public static func removals(in defaults: UserDefaults = store) -> [String: Int] {
        defaults.dictionary(forKey: removalsKey) as? [String: Int] ?? [:]
    }

    /// Stock calculé d'un produit déclaré épuisé au jour `day` (achats suivants gardés).
    public static func remove(key: String, on day: Int, in defaults: UserDefaults = store) {
        var all = removals(in: defaults)
        all[key] = max(all[key] ?? day, day)
        defaults.set(all, forKey: removalsKey)
    }

    public static func clear(in defaults: UserDefaults = store) {
        defaults.removeObject(forKey: itemsKey)
        defaults.removeObject(forKey: removalsKey)
    }

    /// Produit frais vendu aussi surgelé (légumes, viande, poisson…) : ni produit déjà surgelé, ni produit à la pièce.
    public static func canFreeze(_ product: PurchaseProduct) -> Bool {
        product.aisle != .surgeles && product.unit != .piece
    }

    /// Nom d'un article surgelé : le mot « surgelé » le range sur la ligne surgelée des courses (`AisleClassifier`).
    public static func frozenName(_ label: String) -> String { "\(label) · surgelé" }

    /// Viande à la coupe congelée à la maison (FR-2726) : « congelé » dit à l'IA de la décongeler, la ligne de
    /// courses reste celle du frais (`ShoppingListBuilder.purchase`).
    public static func homeFrozenName(_ label: String) -> String { "\(label) · congelé" }

    /// Nom montré dans « Gérer mon stock » : sous la carte Surgelés, sans le mot « surgelé » (déjà dit par le rayon).
    public static func shelfName(_ name: String, aisle: Aisle) -> String {
        guard aisle == .surgeles else { return name }
        let pattern = #"\s*(·\s*)?(?<!\p{L})(surgel|congel)(é|e)e?s?(?!\p{L})"#
        let trimmed = name.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return name }
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst()
    }

    /// Article en stock reporté : quantité mangeable et code Ciqual comme les restes (`ShoppingListBuilder.leftovers`),
    /// pour retomber sur la même ligne de courses ; `nil` hors catalogue.
    public static func stockItem(_ item: ManualStockItem, prices: PriceCatalog = .shared) -> StockItem? {
        guard let product = prices.product(id: item.productId), item.quantity > 0,
              let food = prices.purchasedFood(productId: product.id) else { return nil }
        let quantity = product.unit == .piece ? item.quantity : (item.quantity * food.edibleYield).rounded()
        let frozen = item.frozen && canFreeze(product)
        let name = !frozen ? product.label : product.weighed ? homeFrozenName(product.label) : frozenName(product.label)
        let ingredient = IngredientDTO(
            name: name, quantity: quantity, unit: product.unit.rawValue,
            aisle: frozen && !product.weighed ? .surgeles : product.aisle, costEur: 0,
            pieceG: product.pieceG, foodCode: food.code
        )
        return StockItem(ingredient: ingredient, boughtDay: item.addedDay, manualID: item.id, frozen: frozen && product.weighed)
    }

    /// Jour d'entrée d'un article saisi dans la page du stock d'un planning commençant `planStart` (`nil` : semaine
    /// qui commence aujourd'hui). Ajout : aujourd'hui. Correction : la quantité saisie est celle montrée, au début de ce
    /// planning ; l'article y entre (au plus tôt aujourd'hui), sans repasser par les repas d'avant, qui retireraient une
    /// seconde fois ce qui a déjà été mangé.
    public static func entryDay(today: Int, planStart: Int?, correcting: Bool) -> Int {
        correcting ? max(today, planStart ?? today) : today
    }

    /// Planning où entre un article ajouté le jour `addedDay` (FR-2725) : `chainEndDays` = derniers jours des
    /// plannings suivis, du planning visé (0) au plus ancien. L'article entre une seule fois, au plus ancien planning qui
    /// finit ce jour-là ou après (au plus ancien suivi s'il a été ajouté avant) ; `nil` s'il est ajouté après le
    /// planning visé.
    public static func entryIndex(addedDay: Int, chainEndDays: [Int]) -> Int? {
        chainEndDays.indices.last { chainEndDays[$0] >= addedDay }
    }

    /// Articles ajoutés regroupés par planning d'entrée (indices de `chainEndDays`).
    public static func entries(
        _ items: [ManualStockItem], chainEndDays: [Int], prices: PriceCatalog = .shared
    ) -> [Int: [StockItem]] {
        var result: [Int: [StockItem]] = [:]
        for item in items {
            guard let index = entryIndex(addedDay: item.addedDay, chainEndDays: chainEndDays),
                  let stock = stockItem(item, prices: prices) else { continue }
            result[index, default: []].append(stock)
        }
        return result
    }

    /// Stock calculé encore présent : hors produits déclarés épuisés après leur achat. Articles ajoutés gardés.
    public static func withoutRemoved(
        _ stock: [StockItem], removals: [String: Int], prices: PriceCatalog = .shared, accepted: Set<String> = []
    ) -> [StockItem] {
        guard !removals.isEmpty else { return stock }
        return stock.filter { item in
            guard item.manualID == nil,
                  let key = ShoppingListBuilder.purchase(of: item.ingredient, prices: prices, accepted: accepted)?.key,
                  let day = removals[key] else { return true }
            return item.boughtDay > day
        }
    }
}
