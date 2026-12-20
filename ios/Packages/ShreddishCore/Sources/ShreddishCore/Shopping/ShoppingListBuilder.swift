import Foundation

/// Ligne agrégée de la liste de courses (FR-015).
public struct ShoppingLine: Sendable, Equatable {
    /// Identité stable pour conserver les coches : identifiant du produit acheté (spec 012), sinon nom
    /// normalisé, puis unité.
    public var key: String
    public var name: String
    /// Quantité à acheter dans l'unité d'achat, ingrédients à écouler déduits (spec 013).
    public var totalQuantity: Double
    public var unit: MeasureUnit
    public var aisle: Aisle
    /// Prix payé en caisse : paquets entiers (spec 013).
    public var costEur: Double
    /// Quantité couverte par les ingrédients à écouler.
    public var fromPantry: Double = 0
}

/// Paquets d'un même format : « 2 × 500 g ».
public struct PackCount: Sendable, Equatable {
    public var size: Double
    public var count: Int

    public init(size: Double, count: Int) {
        self.size = size
        self.count = count
    }
}

/// Achat d'une ligne : paquets entiers et reste (spec 013), formats mélangés (spec 020 : 1 kg + 500 g de riz).
public struct Packing: Sendable, Equatable {
    /// Paquets par format, du plus grand au plus petit ; vide au détail.
    public var packs: [PackCount] = []
    /// Plus grand format acheté ; `nil` au détail.
    public var packSize: Double? { packs.first?.size }
    /// Nombre total de paquets.
    public var packCount: Int { packs.reduce(0) { $0 + $1.count } }
    /// Quantité achetée.
    public var bought: Double
    /// Reste après la semaine.
    public var leftover: Double
    /// Le reste ne tient pas jusqu'à la semaine suivante (FR-2723).
    public var perishable: Bool
    /// Jours où le paquet entamé reste bon.
    public var keepsDays: Int = ShelfLife.pantryDays
    /// Valeur du reste ; 0 si prix inconnu.
    public var leftoverValue: Double
    /// Pièces achetées en vrac (FR-2724) ; `nil` en paquets ou au détail.
    public var loosePieces: Int?
    /// Prix payé ; `nil` si prix inconnu.
    public var costEur: Double?
}

/// Ticket estimé de la semaine (spec 013).
public struct ShoppingSummary: Sendable, Equatable {
    /// Prix payé en caisse.
    public var checkoutEur: Double
    /// Restes qui se gardent (riz, huile, œufs) : non dépensés cette semaine.
    public var keptEur: Double
    /// Restes qui se perdent (fin de conserve, barquette entamée).
    public var wastedEur: Double

    /// Coût réel de la semaine : ticket moins ce qui reste pour les suivantes.
    public var weekCostEur: Double { max(0, checkoutEur - keptEur) }
}

public enum ShoppingListBuilder {
    /// Sachets de surgelés courants, pour la version surgelée d'un produit frais.
    public static let frozenPacks: [Double] = [750, 1000]

    public static func normalize(_ name: String) -> String {
        TextNormalizer.singular(name)
    }

    public static func key(name: String, unit: MeasureUnit) -> String {
        "\(normalize(name))|\(unit.rawValue)"
    }

    public static func build(
        from days: [DayPlanDTO], owned: [String] = [], pantry: [IngredientDTO] = [], prices: PriceCatalog = .shared,
        accepted: Set<String> = []
    ) -> [ShoppingLine] {
        build(from: days.flatMap { $0.meals.flatMap(\.ingredients) }, owned: owned, pantry: pantry, prices: prices, accepted: accepted)
    }

    /// Une ligne par produit acheté (riz cru et cuit, œufs crus et durs, huile en g et en ml), dans l'unité
    /// d'achat du produit : g mangés ramenés au poids acheté (part comestible, cuisson), pièces entières pour
    /// les œufs et les fruits (spec 012). Ingrédients à écouler déduits, prix en paquets entiers (spec 013).
    /// Sans produit connu : fusion par nom, g et ml confondus. Tri par rayon puis nom ; unités invalides et
    /// compléments possédés (spec 004) ignorés.
    /// `accepted` : achats malins du planning (spec 027, `PlanHacks`), aucun par défaut.
    public static func build(
        from ingredients: [IngredientDTO], owned: [String] = [], pantry: [IngredientDTO] = [],
        prices: PriceCatalog = .shared, accepted: Set<String>? = nil
    ) -> [ShoppingLine] {
        let accepted = accepted ?? []
        var lines: [String: ShoppingLine] = [:]
        var order: [String] = []
        for ingredient in ingredients where !AIOutputValidator.isOwnedSupplement(ingredient.name, owned: owned) {
            guard let purchase = purchase(of: ingredient, prices: prices, accepted: accepted) else { continue }
            if var line = lines[purchase.key] {
                line.totalQuantity += purchase.totalQuantity
                line.costEur += purchase.costEur
                if purchase.unit == .ml { line.unit = .ml }
                lines[purchase.key] = line
            } else {
                order.append(purchase.key)
                lines[purchase.key] = purchase
            }
        }
        for item in pantry {
            guard let stock = purchase(of: item, prices: prices, accepted: accepted), var line = lines[stock.key] else { continue }
            let used = min(line.totalQuantity, stock.totalQuantity)
            line.fromPantry += used
            line.totalQuantity -= used
            lines[stock.key] = line
        }
        return order.compactMap { lines[$0] }.map { priced($0, prices: prices, accepted: accepted) }.sorted {
            if $0.aisle != $1.aisle { return $0.aisle.sortIndex < $1.aisle.sortIndex }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    /// Clé de la ligne de courses où tombe un ingrédient (stock déclaré épuisé, FR-2725) ; `nil` pour une unité invalide.
    public static func lineKey(of ingredient: IngredientDTO, prices: PriceCatalog = .shared, accepted: Set<String> = []) -> String? {
        purchase(of: ingredient, prices: prices, accepted: accepted)?.key
    }

    /// Quantité achetée pour un ingrédient, avant fusion ; `nil` pour une unité invalide. `costEur` : coût
    /// de la quantité mangée, remplacé par le prix des paquets dans `priced`.
    static func purchase(of ingredient: IngredientDTO, prices: PriceCatalog, accepted: Set<String> = []) -> ShoppingLine? {
        guard let unit = ingredient.measureUnit else { return nil }
        if let link = prices.purchase(for: ingredient).map({ smartBought($0, prices: prices, accepted: accepted) }),
           let quantity = purchasedQuantity(ingredient, link: link) {
            let product = link.product
            let unitKey = product.unit == .ml ? MeasureUnit.g : product.unit
            // Version surgelée d'un produit frais (« haricots verts surgelés ») : ligne à part, au rayon surgelés.
            // Produit à la pièce (banane) : acheté frais, jamais en sachet surgelé. Viande à la coupe (FR-2726) :
            // achetée fraîche au poids, même congelée en stock.
            if product.aisle != .surgeles, product.unit != .piece, !product.weighed,
               AisleClassifier.inferred(ingredient.name) == .surgeles {
                return ShoppingLine(
                    key: "\(product.id)\(frozenSuffix)|\(unitKey.rawValue)", name: displayName(ingredient.name),
                    totalQuantity: quantity, unit: product.unit, aisle: .surgeles, costEur: ingredient.costEur
                )
            }
            return ShoppingLine(
                key: "\(product.id)|\(unitKey.rawValue)", name: product.label,
                totalQuantity: quantity, unit: product.unit, aisle: product.aisle, costEur: ingredient.costEur
            )
        }
        return ShoppingLine(
            key: key(name: ingredient.name, unit: unit == .ml ? .g : unit), name: displayName(ingredient.name),
            totalQuantity: ingredient.quantity, unit: unit,
            aisle: AisleClassifier.corrected(name: ingredient.name, aisle: ingredient.aisle), costEur: ingredient.costEur
        )
    }

    /// Achat malin accepté : produit moins cher sous l'identifiant de l'original, part gardée après préparation.
    static func smartBought(_ link: PurchaseLink, prices: PriceCatalog, accepted: Set<String>) -> PurchaseLink {
        guard accepted.contains(link.product.id), let swap = prices.smartBuy(productId: link.product.id) else { return link }
        return PurchaseLink(product: swap.product, edibleYield: link.edibleYield * swap.yield)
    }

    /// Clé qu'aurait aujourd'hui un article enregistré sous ce nom (rattachement aux produits amélioré).
    static func currentKey(of name: String, unit: MeasureUnit, aisle: Aisle, prices: PriceCatalog = .shared) -> String? {
        let probe = IngredientDTO(name: name, quantity: 100, unit: unit.rawValue, aisle: aisle, costEur: 0)
        return purchase(of: probe, prices: prices)?.key
    }

    private static let frozenSuffix = " surgele"

    /// Produit d'une clé de ligne, et s'il s'agit de sa version surgelée (« haricots verts surgele|g »).
    public static func product(ofKey key: String) -> (id: String, frozen: Bool) {
        let id = String(key.split(separator: "|").first ?? "")
        return id.hasSuffix(frozenSuffix) ? (String(id.dropLast(frozenSuffix.count)), true) : (id, false)
    }

    /// Quantité dans l'unité d'achat du produit ; `nil` si une pièce sans poids empêche la conversion.
    private static func purchasedQuantity(_ ingredient: IngredientDTO, link: PurchaseLink) -> Double? {
        let product = link.product
        if product.unit == .piece, ingredient.measureUnit == .piece { return ingredient.quantity }
        guard let grams = ingredient.grams else { return nil }
        let bought = grams / link.edibleYield
        guard product.unit == .piece else { return bought }
        return product.pieceG.map { bought / $0 }
    }

    /// Quantité arrondie (pièces entières avec une marge : 1,1 avocat → 1 ; g et ml à l'unité) et prix en
    /// caisse : paquets entiers au prix de la table, sinon coût mangé ramené à la quantité achetée.
    private static func priced(_ line: ShoppingLine, prices: PriceCatalog, accepted: Set<String>) -> ShoppingLine {
        var line = line
        let eaten = line.costEur
        let needed = line.totalQuantity + line.fromPantry
        line.totalQuantity = rounded(line.totalQuantity, unit: line.unit)
        line.fromPantry = rounded(line.fromPantry, unit: line.unit)
        let packing = packing(key: line.key, quantity: line.totalQuantity, unit: line.unit, prices: prices, accepted: accepted)
        if let cost = packing.costEur {
            line.costEur = BudgetMath.cents(cost)
        } else {
            line.costEur = needed > 0 ? BudgetMath.cents(eaten * packing.bought / needed) : 0
        }
        return line
    }

    private static func rounded(_ quantity: Double, unit: MeasureUnit) -> Double {
        guard quantity > 0.005 else { return 0 }
        return unit == .piece ? max(1, (quantity - 0.15).rounded(.up)) : quantity.rounded()
    }

    /// Produit d'une ligne d'après sa clé, dans la même unité d'achat (« oignon|piece » sans code n'est pas le
    /// produit « oignon » vendu au poids). Version surgelée d'un fruit ou légume : prix du frais plafonné à celui des
    /// légumes surgelés ; viande, poisson et autres gardent leur prix (spec 021, FR-2110).
    /// Achat malin accepté (spec 027) : produit moins cher.
    static func product(forKey key: String, prices: PriceCatalog, accepted: Set<String>? = nil) -> PurchaseProduct? {
        let parts = key.split(separator: "|").map(String.init)
        guard let id = parts.first else { return nil }
        let frozen = id.hasSuffix(frozenSuffix)
        let baseId = frozen ? String(id.dropLast(frozenSuffix.count)) : id
        let swap = (accepted ?? []).contains(baseId) ? prices.smartBuy(productId: baseId) : nil
        guard let product = swap?.product ?? prices.product(id: baseId) else { return nil }
        let unitKey = product.unit == .ml ? MeasureUnit.g : product.unit
        guard parts.count < 2 || parts[1] == unitKey.rawValue else { return nil }
        guard frozen else { return product }
        var price = product.price
        if product.aisle == .fruitsLegumes, let fresh = price, let bag = prices.product(id: frozenVegetablesId)?.price {
            price = min(fresh, bag)
        }
        return PurchaseProduct(
            id: product.id, label: product.label, unit: product.unit, pieceG: product.pieceG, aisle: .surgeles,
            price: price, packs: product.packs, keepsDays: product.keepsDays, weighed: product.weighed
        )
    }

    /// Légumes surgelés en sachet (prix au kg des versions surgelées).
    private static let frozenVegetablesId = "legumes surgeles"

    /// Paquets à acheter pour une ligne : la combinaison de formats (mélangés au besoin) qui laisse le moins de
    /// reste, puis le moins de paquets, puis les plus grands formats ; au détail sans format connu. Produit vendu aussi
    /// en vrac (FR-2724) : pièces entières si elles ne coûtent pas plus que le filet. Viande à la coupe (FR-2726) : au
    /// poids, sans reste.
    public static func packing(
        key: String, quantity: Double, unit: MeasureUnit, prices: PriceCatalog = .shared, accepted: Set<String>? = nil
    ) -> Packing {
        let product = product(forKey: key, prices: prices, accepted: accepted)
        let frozen = key.split(separator: "|").first?.hasSuffix(frozenSuffix) ?? false
        let sizes = frozen ? frozenPacks : product?.weighed == true ? [] : product?.packs ?? []
        let keepsDays = frozen ? ShelfLife.frozenDays : product?.keepsDays ?? ShelfLife.pantryDays
        let perishable = keepsDays < ShelfLife.carryDays
        guard quantity > 0, !sizes.isEmpty else {
            return Packing(
                bought: quantity, leftover: 0, perishable: perishable, keepsDays: keepsDays, leftoverValue: 0,
                costEur: product?.cost(of: quantity)
            )
        }
        let packs = combination(of: sizes, covering: quantity)
        let bought = packs.reduce(0) { $0 + Double($1.count) * $1.size }
        let packCost = product?.packCost(of: bought)
        if !frozen, let product, let loose = product.loose {
            // Pièces entières avec une marge (1,1 oignon : 1) ; le reste d'une pièce entamée se cuisine avec : ni stock
            // ni perte.
            let pieces = max(1, Int((quantity / loose.pieceG - 0.15).rounded(.up)))
            let looseBought = Double(pieces) * loose.pieceG
            if let looseCost = product.cost(of: looseBought), looseCost <= (packCost ?? .infinity) + 1e-9 {
                return Packing(
                    bought: looseBought, leftover: 0, perishable: perishable, keepsDays: keepsDays, leftoverValue: 0,
                    loosePieces: pieces, costEur: looseCost
                )
            }
        }
        let leftover = bought - quantity
        return Packing(
            packs: packs, bought: bought, leftover: leftover, perishable: perishable, keepsDays: keepsDays,
            leftoverValue: product?.packCost(of: leftover) ?? 0, costEur: packCost
        )
    }

    /// Meilleure combinaison de formats couvrant `quantity` : quantité achetée minimale, puis moins de paquets,
    /// puis plus grands formats d'abord. Recherche exhaustive : 3 formats au plus par produit.
    static func combination(of sizes: [Double], covering quantity: Double) -> [PackCount] {
        let sizes = Array(Set(sizes.filter { $0 > 0 })).sorted(by: >)
        guard let smallest = sizes.last else { return [] }
        // Nombre de paquets par format, du plus grand au plus petit, et quantité achetée.
        var best: (bought: Double, counts: [Int])?
        func better(_ bought: Double, _ counts: [Int]) -> Bool {
            guard let best else { return true }
            if abs(bought - best.bought) > 1e-6 { return bought < best.bought }
            let count = counts.reduce(0, +), bestCount = best.counts.reduce(0, +)
            if count != bestCount { return count < bestCount }
            // Plus de grands formats : comptes lexicographiquement supérieurs.
            return best.counts.lexicographicallyPrecedes(counts)
        }
        func search(_ index: Int, _ counts: [Int], _ total: Double) {
            if total >= quantity - 1e-6 {
                let filled = counts + Array(repeating: 0, count: sizes.count - counts.count)
                if better(total, filled) { best = (total, filled) }
                return
            }
            guard index < sizes.count else { return }
            let maxCount = Int(((quantity - total) / sizes[index] - 1e-6).rounded(.up))
            for count in stride(from: maxCount, through: 0, by: -1) {
                search(index + 1, counts + [count], total + Double(count) * sizes[index])
            }
        }
        search(0, [], 0)
        let counts = best?.counts ?? [Int((quantity / smallest - 1e-6).rounded(.up))]
        return zip(sizes, counts).filter { $0.1 > 0 }.map { PackCount(size: $0.0, count: $0.1) }
    }

    /// Lignes encore à acheter à côté des lignes cochées (spec 027, FR-2727). Une ligne cochée est un achat réel,
    /// gardé tel quel ; une ligne recalculée de même clé ne garde que ce que ses paquets ne couvrent pas (repas
    /// ajouté ou agrandi après l'achat), quantité arrondie et prix des paquets de ce complément.
    public static func remaining(
        _ lines: [ShoppingLine], bought: [ShoppingLine], prices: PriceCatalog = .shared, accepted: Set<String> = []
    ) -> [ShoppingLine] {
        var covered: [String: Double] = [:]
        for line in bought {
            covered[line.key, default: 0] += packing(
                key: line.key, quantity: line.totalQuantity, unit: line.unit, prices: prices, accepted: accepted
            ).bought
        }
        return lines.compactMap { line in
            // Ligne « Déjà chez toi » cochée (0) : couvre une ligne à 0, pas un besoin apparu ensuite.
            guard let cover = covered[line.key] else { return line }
            var rest = line
            rest.totalQuantity = rounded(line.totalQuantity - cover, unit: line.unit)
            guard rest.totalQuantity > 0 else { return nil }
            let packing = packing(key: rest.key, quantity: rest.totalQuantity, unit: rest.unit, prices: prices, accepted: accepted)
            rest.costEur = packing.costEur.map(BudgetMath.cents)
                ?? BudgetMath.cents(line.costEur * rest.totalQuantity / line.totalQuantity)
            return rest
        }
    }

    /// Ticket estimé : prix en caisse, restes qui se gardent et restes perdus.
    public static func summary(
        _ lines: [ShoppingLine], prices: PriceCatalog = .shared, accepted: Set<String> = []
    ) -> ShoppingSummary {
        var summary = ShoppingSummary(checkoutEur: 0, keptEur: 0, wastedEur: 0)
        for line in lines {
            summary.checkoutEur += line.costEur
            let packing = packing(key: line.key, quantity: line.totalQuantity, unit: line.unit, prices: prices, accepted: accepted)
            if packing.perishable { summary.wastedEur += packing.leftoverValue } else { summary.keptEur += packing.leftoverValue }
        }
        return summary
    }

    /// Restes d'une liste (paquets entamés), en quantité mangeable avec leur code Ciqual : suggestions
    /// d'ingrédients à écouler pour la semaine suivante (spec 013). Repas sautés après l'achat (2026-12-20) : `used`,
    /// quantité de chaque article (clé d'achat) que demandent encore les repas non sautés, `skipped`, celle que
    /// demandaient les repas sautés ; ce que la ligne prévoyait en plus des repas non sautés reste aussi, au plus la
    /// part des repas sautés (article changé depuis l'achat, ex. achat malin : pas de stock fantôme).
    public static func leftovers(
        _ lines: [ShoppingLine], prices: PriceCatalog = .shared, accepted: Set<String> = [],
        used: [String: Double] = [:], skipped: [String: Double] = [:]
    ) -> [IngredientDTO] {
        lines.compactMap { line in
            let packing = packing(key: line.key, quantity: line.totalQuantity, unit: line.unit, prices: prices, accepted: accepted)
            let spared = min(max(0, line.totalQuantity - (used[line.key] ?? 0)), skipped[line.key] ?? 0)
            let leftover = packing.leftover + spared
            guard leftover >= (line.unit == .piece ? 1 : 10),
                  let product = product(forKey: line.key, prices: prices, accepted: accepted),
                  let food = prices.purchasedFood(productId: product.id) else { return nil }
            let quantity = line.unit == .piece ? leftover : (leftover * food.edibleYield).rounded()
            return IngredientDTO(
                name: line.name, quantity: quantity, unit: line.unit.rawValue, aisle: product.aisle, costEur: 0,
                pieceG: product.pieceG, foodCode: food.code
            )
        }
    }

    /// Stock après un planning (spec 017 FR-1706, spec 027 FR-2722) : stock reporté pas encore utilisé, plus restes
    /// des paquets achetés le jour `boughtDay` (`bought` : lignes cochées). `lines` : courses construites avec
    /// `declared + carried` comme ingrédients à écouler ; les ingrédients déclarés sont utilisés en premier. Le tri
    /// selon la conservation se fait à l'usage (`usable`).
    /// `lines` ne comptent que les repas non sautés ; `skipped` : courses des repas sautés. Ce qu'une ligne achetée
    /// prévoyait pour des repas sautés reste en stock (2026-12-20, FR-2725).
    public static func stockAfter(
        lines: [ShoppingLine], bought: [ShoppingLine], carried: [StockItem], declared: [IngredientDTO], boughtDay: Int,
        skipped: [ShoppingLine] = [], prices: PriceCatalog = .shared, accepted: Set<String> = []
    ) -> [StockItem] {
        let remaining = left(lines: lines, carried: carried, declared: declared, prices: prices, accepted: accepted)
        func totals(_ lines: [ShoppingLine]) -> [String: Double] {
            Dictionary(lines.map { ($0.key, $0.totalQuantity) }, uniquingKeysWith: +)
        }
        let fresh = leftovers(bought, prices: prices, accepted: accepted, used: totals(lines), skipped: totals(skipped))
            .map { StockItem(ingredient: $0, boughtDay: boughtDay) }
        return remaining.compactMap { $0 } + fresh
    }

    /// Stock reporté encore là après des repas, article par article dans l'ordre de `carried` (`nil` : épuisé, moins
    /// de 10 g ou d'une pièce). `lines` : courses de ces repas construites avec `declared + carried` comme ingrédients
    /// à écouler ; les ingrédients déclarés sont utilisés en premier, le reste pris à chaque article au prorata.
    public static func left(
        lines: [ShoppingLine], carried: [StockItem], declared: [IngredientDTO], prices: PriceCatalog = .shared,
        accepted: Set<String> = []
    ) -> [StockItem?] {
        func totals(_ items: [IngredientDTO]) -> [String: Double] {
            items.reduce(into: [:]) { sums, item in
                if let stock = purchase(of: item, prices: prices, accepted: accepted) { sums[stock.key, default: 0] += stock.totalQuantity }
            }
        }
        let declaredTotals = totals(declared)
        let carriedTotals = totals(carried.map(\.ingredient))
        let used = Dictionary(lines.map { ($0.key, $0.fromPantry) }, uniquingKeysWith: +)
        return carried.map { stock in
            let item = stock.ingredient
            guard let key = purchase(of: item, prices: prices, accepted: accepted)?.key, let total = carriedTotals[key], total > 0 else {
                return nil
            }
            let carriedUsed = min(total, max(0, (used[key] ?? 0) - (declaredTotals[key] ?? 0)))
            let share = item.quantity * (total - carriedUsed) / total
            var left = stock
            left.ingredient.quantity = item.measureUnit == .piece ? share.rounded(.down) : share.rounded()
            return left.ingredient.quantity >= (item.measureUnit == .piece ? 1 : 10) ? left : nil
        }
    }

    /// Stock encore bon jusqu'au jour `last` inclus, selon la conservation de son produit (FR-2723).
    public static func usable(
        _ stock: [StockItem], through last: Int, prices: PriceCatalog = .shared, accepted: Set<String> = []
    ) -> [StockItem] {
        stock.filter { item in
            guard let keeps = keepsDays(of: item, prices: prices, accepted: accepted) else { return false }
            return ShelfLife.usable(keepsDays: keeps, bought: item.boughtDay, through: last)
        }
    }

    /// Jours où l'article du stock reste bon après son achat (FR-2723) ; `nil` hors catalogue.
    public static func keepsDays(of item: StockItem, prices: PriceCatalog = .shared, accepted: Set<String> = []) -> Int? {
        if item.frozen { return ShelfLife.frozenDays }
        guard let key = purchase(of: item.ingredient, prices: prices, accepted: accepted)?.key else { return nil }
        let unit = item.ingredient.measureUnit ?? .g
        return packing(key: key, quantity: 0, unit: unit, prices: prices, accepted: accepted).keepsDays
    }

    private static func displayName(_ name: String) -> String {
        let trimmed = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return trimmed.prefix(1).uppercased() + trimmed.dropFirst()
    }
}
