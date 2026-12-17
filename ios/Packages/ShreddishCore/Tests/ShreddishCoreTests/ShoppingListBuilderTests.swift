import Testing
@testable import ShreddishCore

struct ShoppingListBuilderTests {
    @Test(arguments: [
        ("  Tomates   Cerises ", "tomate cerise"),
        ("Œufs", "oeuf"),
        ("Pâtes complètes", "pate complete"),
        ("riz", "riz"),
        ("Noix", "noix"),
        ("Choux", "chou"),
        ("Brocolis surgelés", "brocoli surgele"),
    ])
    func normalize(input: String, expected: String) {
        #expect(ShoppingListBuilder.normalize(input) == expected)
    }

    @Test(arguments: [
        ("Yaourt nature", Aisle.fruitsLegumes, Aisle.cremerie),
        ("Œufs", .cremerie, .epicerie),
        ("Thon en boîte au naturel", .viandePoisson, .epicerie),
        ("Brocolis surgelés", .fruitsLegumes, .surgeles),
        ("Lait de coco", .cremerie, .epicerie),
        ("Beurre de cacahuète", .cremerie, .epicerie),
        ("Cuisses de poulet", .autre, .viandePoisson),
        ("Steak haché 5 %", .epicerie, .viandePoisson),
        ("Bananes", .fruitsLegumes, .fruitsLegumes),
        ("Pommes de terre", .epicerie, .epicerie),
    ])
    func aisleIsCorrectedFromName(name: String, aiAisle: Aisle, expected: Aisle) {
        #expect(AisleClassifier.corrected(name: name, aisle: aiAisle) == expected)
    }

    @Test func shoppingLineUsesCorrectedAisle() {
        let lines = ShoppingListBuilder.build(from: [ingredient("Yaourt nature", 500, aisle: .fruitsLegumes, cost: 1)])
        #expect(lines.first?.aisle == .cremerie)
    }

    @Test func mergesSameNameAndUnit() {
        let lines = ShoppingListBuilder.build(from: [
            ingredient("Riz basmati", 90, aisle: .epicerie, cost: 0.25),
            ingredient("riz Basmati", 80, aisle: .epicerie, cost: 0.20),
            ingredient("Blanc de poulet", 150, aisle: .viandePoisson, cost: 2.1),
        ])
        #expect(lines.count == 2)
        let rice = lines.first { $0.key.hasPrefix("riz basmati") }
        #expect(rice?.totalQuantity == 170)
        #expect(abs((rice?.costEur ?? 0) - 0.45) < 0.0001)
        #expect(rice?.name == "Riz basmati")
    }

    @Test func differentUnitsStaySeparate() {
        let lines = ShoppingListBuilder.build(from: [
            ingredient("Tofu", 2, "piece", aisle: .cremerie),
            ingredient("Tofu", 100, "g", aisle: .cremerie),
        ])
        #expect(lines.count == 2)
    }

    @Test func gramsAndMillilitersMerge() {
        let lines = ShoppingListBuilder.build(from: [
            ingredient("Huile de colza", 10, "g", cost: 0.02), ingredient("Huile de colza", 15, "ml", cost: 0.03),
            ingredient("huile de colza", 5, "g", cost: 0.01),
        ])
        #expect(lines.count == 1)
        #expect(lines.first?.totalQuantity == 30)
        #expect(lines.first?.unit == .ml)
        #expect(lines.first?.costEur == 1.51) // bouteille de 1 L, prix médian
    }

    @Test func eggsAreOneLineInPieces() {
        var raw = ingredient("Oeuf entier cru", 120, aisle: .cremerie, cost: 0.5)
        raw.foodCode = 22000
        var boiled = ingredient("Oeufs durs", 2, "piece", aisle: .cremerie, cost: 0.5)
        boiled.foodCode = 22010
        var whole = ingredient("Oeuf entier", 4, "piece", aisle: .cremerie, cost: 1)
        whole.foodCode = 22000
        // « Oeufs » sans code (plan antérieur à la spec 010) : rattaché par son nom.
        let lines = ShoppingListBuilder.build(from: [
            raw, boiled, ingredient("Oeufs", 3, "piece", aisle: .cremerie, cost: 0.75), whole,
        ])
        #expect(lines.count == 1)
        #expect(lines.first?.name == "Œufs")
        #expect(lines.first?.unit == .piece)
        #expect(lines.first?.totalQuantity == 11)
        #expect(lines.first?.aisle == .epicerie)
        #expect(lines.first?.costEur == 5.92) // boîte de 12 à 0,493 € l'œuf
    }

    @Test func fruitsInGramsAreCountedInPieces() {
        var avocado = ingredient("Avocat", 180, aisle: .epicerie, cost: 1.2)
        avocado.foodCode = 13004
        var banana = ingredient("Banane", 120, aisle: .fruitsLegumes, cost: 0.3)
        banana.foodCode = 13005
        var apple = ingredient("Pomme", 300, aisle: .fruitsLegumes, cost: 0.6)
        apple.foodCode = 13039
        let lines = ShoppingListBuilder.build(from: [
            avocado, banana, ingredient("Bananes", 2, "piece", aisle: .fruitsLegumes, cost: 0.5),
            apple, ingredient("Pommes", 1, "piece", aisle: .fruitsLegumes, cost: 0.3),
        ])
        let byName = Dictionary(uniqueKeysWithValues: lines.map { ($0.name, $0) })
        #expect(lines.count == 3)
        #expect(byName["Avocats"]?.totalQuantity == 2) // 180 g mangés ÷ 0,7 ÷ 200 g = 1,3
        #expect(byName["Avocats"]?.aisle == .fruitsLegumes)
        #expect(byName["Bananes"]?.totalQuantity == 3) // 2 + 120 ÷ 0,65 ÷ 180 = 3,03
        #expect(byName["Pommes"]?.totalQuantity == 3) // 1 + 300 ÷ 0,9 ÷ 160 = 3,08
        #expect(lines.allSatisfy { $0.unit == .piece })
    }

    @Test func cookedRiceIsBoughtDry() {
        var cooked = ingredient("Riz basmati cuit", 250, aisle: .epicerie, cost: 0.4)
        cooked.foodCode = 9104
        var raw = ingredient("Riz thaï cru", 80, aisle: .epicerie, cost: 0.3)
        raw.foodCode = 9100
        let lines = ShoppingListBuilder.build(from: [cooked, raw])
        #expect(lines.count == 1)
        #expect(lines.first?.name == "Riz")
        #expect(lines.first?.totalQuantity == 180) // 250 g cuits × 0,4 + 80 g crus
    }

    @Test func frozenVegetablesStayFrozen() {
        var frozen = ingredient("Haricots verts surgelés", 150, aisle: .surgeles, cost: 0.4)
        frozen.foodCode = 20061
        var frozen2 = ingredient("haricots verts surgelés", 100, aisle: .fruitsLegumes, cost: 0.3)
        frozen2.foodCode = 20061
        var fresh = ingredient("Haricots verts", 200, aisle: .fruitsLegumes, cost: 0.6)
        fresh.foodCode = 20061
        let lines = ShoppingListBuilder.build(from: [frozen, frozen2, fresh])
        #expect(lines.count == 2)
        let frozenLine = lines.first { $0.aisle == .surgeles }
        #expect(frozenLine?.name == "Haricots verts surgelés")
        #expect(frozenLine?.totalQuantity == 250)
        #expect(lines.contains { $0.name == "Haricots verts" && $0.aisle == .fruitsLegumes })
    }

    /// Cabillaud surgelé : rayon surgelés, mais au prix du cabillaud, pas à celui des légumes surgelés (FR-2110).
    @Test func frozenFishKeepsItsOwnPrice() {
        var cod = ingredient("Cabillaud surgelé", 300, aisle: .surgeles, cost: 5)
        cod.foodCode = 24998
        let line = ShoppingListBuilder.build(from: [cod]).first
        #expect(line?.aisle == .surgeles)
        let product = ShoppingListBuilder.product(forKey: line?.key ?? "", prices: .shared)
        #expect(product?.aisle == .surgeles)
        #expect(product?.price == 18.35)
    }

    @Test func cannedChickpeasAreBoughtByTheCan() {
        var chickpeas = ingredient("Pois chiches en conserve égouttés", 150, aisle: .epicerie, cost: 0.6)
        chickpeas.foodCode = 20532
        let lines = ShoppingListBuilder.build(from: [chickpeas])
        let line = try? #require(lines.first)
        #expect(line?.totalQuantity == 250) // 150 g égouttés ÷ 0,6
        let packing = ShoppingListBuilder.packing(key: line?.key ?? "", quantity: 250, unit: .g)
        #expect(packing.packSize == 400) // boîte de 400 g (265 g égouttés)
        #expect(packing.packCount == 1)
        #expect(packing.leftover == 150)
        #expect(packing.perishable)
        #expect(line?.costEur == 1.51) // 400 g à 3,78 €/kg
        let summary = ShoppingListBuilder.summary(lines)
        #expect(abs(summary.wastedEur - 0.567) < 0.001)
        #expect(summary.keptEur == 0)
    }

    @Test func dryGoodsLeftoversAreKept() {
        var rice = ingredient("Riz basmati cru", 560, aisle: .epicerie)
        rice.foodCode = 9100
        let summary = ShoppingListBuilder.summary(ShoppingListBuilder.build(from: [rice]))
        #expect(summary.checkoutEur == 3.78) // un paquet de 1 kg plutôt que 2 × 500 g
        #expect(abs(summary.keptEur - 0.44 * 3.78) < 0.001)
        #expect(abs(summary.weekCostEur - 0.56 * 3.78) < 0.01)
    }

    @Test func frozenVegetablesComeInBags() {
        var frozen = ingredient("Haricots verts surgelés", 400, aisle: .surgeles)
        frozen.foodCode = 20061
        let line = ShoppingListBuilder.build(from: [frozen]).first
        let packing = ShoppingListBuilder.packing(key: line?.key ?? "", quantity: 400, unit: .g)
        #expect(packing.packSize == 750)
        #expect(!packing.perishable)
    }

    @Test func pantryIsDeducted() {
        var rice = ingredient("Riz basmati cru", 560, aisle: .epicerie)
        rice.foodCode = 9100
        var chickpeas = ingredient("Pois chiches égouttés", 240, aisle: .epicerie)
        chickpeas.foodCode = 20532
        var stockRice = ingredient("Riz", 1000, aisle: .epicerie)
        stockRice.foodCode = 9100
        var stockChickpeas = ingredient("Pois chiches en conserve", 150, aisle: .epicerie)
        stockChickpeas.foodCode = 20532
        let lines = ShoppingListBuilder.build(from: [rice, chickpeas], pantry: [stockRice, stockChickpeas])
        let riceLine = lines.first { $0.name == "Riz" }
        #expect(riceLine?.totalQuantity == 0)
        #expect(riceLine?.costEur == 0)
        #expect(riceLine?.fromPantry == 560)
        let chickpeaLine = lines.first { $0.name == "Pois chiches en conserve" }
        #expect(chickpeaLine?.totalQuantity == 150) // 400 g achetés-équivalent − 250 g en stock
    }

    @Test func pommeDeTerreIsNotAnApple() {
        let lines = ShoppingListBuilder.build(from: [ingredient("Pommes de terre", 400, aisle: .fruitsLegumes)])
        #expect(lines.first?.unit == .g)
        #expect(lines.first?.totalQuantity == 400)
    }

    @Test func sortedByAisleThenName() {
        let lines = ShoppingListBuilder.build(from: [
            ingredient("Riz", 90, aisle: .epicerie),
            ingredient("Pommes", 2, "piece", aisle: .fruitsLegumes),
            ingredient("Bananes", 2, "piece", aisle: .fruitsLegumes),
            ingredient("Poulet", 150, aisle: .viandePoisson),
        ])
        #expect(lines.map(\.name) == ["Bananes", "Pommes", "Poulet", "Riz"])
    }

    @Test func weekFixtureAggregatesSevenDays() throws {
        let week = try Fixture.week()
        let lines = ShoppingListBuilder.build(from: week.days)
        let oats = lines.first { $0.key.hasPrefix("flocons avoine") }
        #expect(oats?.totalQuantity == 560) // 80 g × 7
        #expect(ShoppingListBuilder.packing(key: oats?.key ?? "", quantity: 560, unit: .g).bought == 1000)
    }

    @Test func invalidUnitsAreSkipped() {
        let lines = ShoppingListBuilder.build(from: [ingredient("Sel", 1, "pincée")])
        #expect(lines.isEmpty)
    }

    @Test func ownedSupplementsAreNotBought() {
        let lines = ShoppingListBuilder.build(
            from: [ingredient("Whey protéine", 30), ingredient("Riz", 80), ingredient("Créatine", 5)],
            owned: ["whey", "Créatine"]
        )
        #expect(lines.map(\.name) == ["Riz"])
    }

    /// Spec 020 : formats mélangés (1 kg + 500 g de riz), le moins de reste puis le moins de paquets.
    @Test func mixedFormatsCoverTheNeedWithLeastLeftover() {
        #expect(ShoppingListBuilder.combination(of: [500, 1000, 2000], covering: 1100)
            == [PackCount(size: 1000, count: 1), PackCount(size: 500, count: 1)])
        #expect(ShoppingListBuilder.combination(of: [500, 1000, 2000], covering: 2600)
            == [PackCount(size: 2000, count: 1), PackCount(size: 1000, count: 1)])
        #expect(ShoppingListBuilder.combination(of: [6, 10, 12], covering: 16)
            == [PackCount(size: 10, count: 1), PackCount(size: 6, count: 1)])
        #expect(ShoppingListBuilder.combination(of: [400, 800], covering: 300) == [PackCount(size: 400, count: 1)])
    }

    /// FR-2004 : cuisson qui change le poids acheté (rôties, grillé) : pas de rattachement par mots.
    @Test func roastedNamesAreNotMatchedByWords() {
        #expect(PriceCatalog.shared.product(matching: "Pommes de terre rôties") == nil)
        #expect(PriceCatalog.shared.product(matching: "Poulet grillé") == nil)
        #expect(PriceCatalog.shared.product(matching: "Tomates en conserve") != nil)
        // Produits achetés tels quels : toujours rattachés.
        #expect(PriceCatalog.shared.product(matching: "Poêlée de légumes surgelés") != nil)
        #expect(PriceCatalog.shared.product(matching: "Semoule de blé dur") != nil)
    }

    /// Spec 021, FR-2101 : budget hebdo au prorata des jours de la période, 1 à 7 jours.
    @Test func periodBudgetIsProrated() {
        let preferences = Preferences()
        preferences.weeklyBudget = 70
        preferences.tolerance = 0.1
        #expect(preferences.budget(days: 3, portions: 1) == 30)
        #expect(abs(preferences.budgetCeiling(days: 3, portions: 1) - 33) < 0.001)
        #expect(preferences.budget(days: 0, portions: 1) == 10)
        #expect(preferences.budget(days: 9, portions: 1) == 70)
    }

    /// Spec 020 : un nom libre rattaché au produit connu, une seule ligne de courses.
    @Test func freeNamesMergeWithTheirProduct() {
        var tinned = ingredient("Tomates concassées en conserve", 400, aisle: .epicerie)
        tinned.foodCode = 999_999
        let lines = ShoppingListBuilder.build(from: [
            ingredient("Mélange de légumes surgelés", 300, aisle: .surgeles),
            ingredient("Légumes surgelés", 200, aisle: .surgeles),
            tinned, ingredient("Tomates en conserve", 300, aisle: .epicerie),
            ingredient("Coulis de tomate", 100, aisle: .epicerie), ingredient("Riz cuit", 150, aisle: .epicerie),
        ])
        #expect(lines.filter { $0.key.hasPrefix("legumes surgeles") }.count == 1)
        #expect(lines.first { $0.key.hasPrefix("legumes surgeles") }?.totalQuantity == 500)
        #expect(lines.first { $0.key.hasPrefix("tomates conserve") }?.totalQuantity == 700)
        #expect(lines.contains { $0.key.hasPrefix("coulis tomate") })
        // Poids cuit sans part comestible connue : pas de rattachement au riz cru.
        #expect(!lines.contains { $0.key.hasPrefix("riz blanc") })
        #expect(lines.count == 4)
    }

    /// Achats malins calculés (spec 027) : même animal, même forme, macros proches une fois paré, 30 % moins cher.
    @Test func smartBuysAreComputedFromCuts() throws {
        let filet = try #require(PriceCatalog.shared.smartBuy(productId: "porc filet mignon"))
        #expect(filet.productId == "porc filet") // rôti, paré à 90 %
        #expect(filet.perKg == 7.74 && filet.originalPerKg == 19)
        #expect(filet.prep == ["degraisser", "detailler"])
        let chicken = try #require(PriceCatalog.shared.smartBuy(productId: "poulet filet"))
        #expect(chicken.productId == "poulet entier") // cuisses : 17 % de protéines en moins, écartées
        #expect(PriceCatalog.shared.smartBuy(productId: "porc filet") == nil) // déjà le moins cher
        #expect(PriceCatalog.shared.smartBuy(productId: "boeuf steak") == nil) // jamais un haché
    }

    /// Accepté : rôti acheté sous la clé du filet mignon, quantité ramenée au parage ; sinon inchangé.
    @Test func acceptedSmartBuyChangesTheLine() throws {
        var filet = ingredient("Filet mignon de porc", 450, aisle: .viandePoisson)
        filet.foodCode = 28204
        let plain = try #require(ShoppingListBuilder.build(from: [filet], accepted: []).first)
        #expect(plain.name == "Filet mignon de porc")
        #expect(plain.costEur == 8.55) // à la coupe (FR-2726) : 450 g à 19 €/kg
        let line = try #require(ShoppingListBuilder.build(from: [filet], accepted: ["porc filet mignon"]).first)
        #expect(line.key == plain.key)
        #expect(line.name == "Rôti ou côtes de porc")
        #expect(line.totalQuantity == 500) // 450 g ÷ 0,9
        #expect(line.costEur == 3.49) // 500 g à 6,97 €/kg
    }

    /// FR-2727 : ligne cochée gardée ; complément seulement pour ce que les paquets achetés ne couvrent pas.
    @Test func remainingKeepsOnlyWhatBoughtPacksDoNotCover() {
        func pasta(_ quantity: Double) -> ShoppingLine {
            ShoppingLine(key: "pates|g", name: "Pâtes", totalQuantity: quantity, unit: .g, aisle: .epicerie, costEur: 0)
        }
        let rice = ShoppingLine(key: "riz blanc|g", name: "Riz", totalQuantity: 300, unit: .g, aisle: .epicerie, costEur: 1.89)
        // 450 g cochés : un paquet de 500 g, qui couvre encore 480 g.
        #expect(ShoppingListBuilder.remaining([pasta(480), rice], bought: [pasta(450)]) == [rice])
        // Besoin passé à 700 g : 200 g de plus, un paquet de 500 g à acheter.
        let rest = ShoppingListBuilder.remaining([pasta(700)], bought: [pasta(450)])
        #expect(rest.map(\.totalQuantity) == [200])
        #expect(rest.first?.costEur == BudgetMath.cents(2.58 * 0.5))
        // Repas mangés : plus rien à acheter, sans toucher aux achats.
        #expect(ShoppingListBuilder.remaining([], bought: [pasta(450)]).isEmpty)
        // Rien de coché : lignes telles quelles.
        #expect(ShoppingListBuilder.remaining([pasta(700), rice], bought: []) == [pasta(700), rice])
        // « Déjà chez toi » coché : couvre la ligne à 0, pas un besoin apparu ensuite.
        #expect(ShoppingListBuilder.remaining([pasta(0)], bought: [pasta(0)]).isEmpty)
        #expect(ShoppingListBuilder.remaining([pasta(200)], bought: [pasta(0)]).map(\.totalQuantity) == [200])
    }
}
