import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

/// Stock tenu à la main (spec 027, FR-2725) : entré une seule fois dans la chaîne des plannings, déduit des courses,
/// reporté, déclaré épuisé. Réglages dans une suite à part par test.
@MainActor
struct ManualStockTests {
    let suite = "manual-stock-\(UUID().uuidString)"

    /// Plus ancien planning suivi qui finit le jour de l'ajout ou après ; ajouté avant : au plus ancien ; après : aucun.
    @Test func entersOnceAtTheOldestPlanEndingAfterIt() {
        let ends = [20, 13, 6]
        #expect(ManualStock.entryIndex(addedDay: 1, chainEndDays: ends) == 2)
        #expect(ManualStock.entryIndex(addedDay: 6, chainEndDays: ends) == 2)
        #expect(ManualStock.entryIndex(addedDay: 10, chainEndDays: ends) == 1)
        #expect(ManualStock.entryIndex(addedDay: 15, chainEndDays: ends) == 0)
        #expect(ManualStock.entryIndex(addedDay: 25, chainEndDays: ends) == nil)
    }

    /// Haricots verts ajoutés surgelés : ligne surgelée, 8 mois de conservation ; frais : ligne fraîche, vie courte.
    /// Article enregistré avant l'option : frais.
    @Test func frozenItemLandsOnTheFrozenLine() throws {
        let frozen = try #require(ManualStock.stockItem(
            ManualStockItem(productId: "haricots verts", quantity: 750, addedDay: 0, estimated: false, frozen: true)
        ))
        let key = try #require(ShoppingListBuilder.lineKey(of: frozen.ingredient))
        #expect(ShoppingListBuilder.product(ofKey: key) == ("haricots verts", true))
        #expect(ShoppingListBuilder.keepsDays(of: frozen) == ShelfLife.frozenDays)
        #expect(ManualStock.shelfName(frozen.ingredient.name, aisle: frozen.ingredient.aisle) == "Haricots verts")
        #expect(ManualStock.shelfName("Épinards surgelés hachés", aisle: .surgeles) == "Épinards hachés")
        #expect(ManualStock.shelfName("Mélange de légumes surgelés", aisle: .surgeles) == "Mélange de légumes")
        #expect(ManualStock.shelfName("Surgelé", aisle: .surgeles) == "Surgelé")
        #expect(ManualStock.shelfName("Haricots verts · surgelé", aisle: .fruitsLegumes) == "Haricots verts · surgelé")
        let fresh = try #require(ManualStock.stockItem(
            ManualStockItem(productId: "haricots verts", quantity: 750, addedDay: 0, estimated: false)
        ))
        #expect(ShoppingListBuilder.product(ofKey: try #require(ShoppingListBuilder.lineKey(of: fresh.ingredient))) == ("haricots verts", false))
        #expect(try #require(ShoppingListBuilder.keepsDays(of: fresh)) < ShelfLife.carryDays)
        let legacy = #"[{"id":"\#(UUID().uuidString)","productId":"riz","quantity":500,"addedDay":3,"estimated":true}]"#
        let decoded = try JSONDecoder().decode([ManualStockItem].self, from: Data(legacy.utf8))
        #expect(decoded.first?.frozen == false)
    }

    /// Viande à la coupe congelée à la maison (FR-2726) : même ligne que le frais (« congelé » ou « surgelé » dans le
    /// nom des repas compris), stock déduit, le reste acheté frais au poids ; 8 mois de conservation.
    @Test func homeFrozenMeatStaysOnTheFreshLineBoughtByWeight() throws {
        let stock = try #require(ManualStock.stockItem(
            ManualStockItem(productId: "poulet filet", quantity: 400, addedDay: 0, estimated: false, frozen: true)
        ))
        #expect(stock.frozen)
        #expect(stock.ingredient.name == "Filet de poulet · congelé")
        #expect(stock.ingredient.aisle == .viandePoisson)
        #expect(ShoppingListBuilder.keepsDays(of: stock) == ShelfLife.frozenDays)
        func chicken(_ name: String, _ grams: Double) -> IngredientDTO {
            IngredientDTO(name: name, quantity: grams, unit: "g", aisle: .viandePoisson, costEur: 0)
        }
        let lines = ShoppingListBuilder.build(
            from: [chicken("Filet de poulet · surgelé", 300), chicken("Filet de poulet · congelé", 200), chicken("Filet de poulet", 350)],
            pantry: [stock.ingredient]
        )
        let meat = lines.filter { $0.key.hasPrefix("poulet filet") }
        #expect(meat.count == 1)
        let line = try #require(meat.first)
        #expect(line.key == "poulet filet|g")
        #expect(line.aisle == .viandePoisson)
        #expect(line.fromPantry > 0)
        let packing = ShoppingListBuilder.packing(key: line.key, quantity: line.totalQuantity, unit: line.unit)
        #expect(packing.packs.isEmpty)
        #expect(packing.leftover == 0)
        #expect(packing.bought == line.totalQuantity)
        #expect(lines.allSatisfy { $0.aisle != .surgeles })
    }

    /// Surgelés achetés tels quels et formats gardés : haricots verts surgelés, poulet entier, steak haché.
    @Test func otherProductsKeepTheirPacks() throws {
        for id in ["poulet entier", "boeuf hache 5"] {
            let packing = ShoppingListBuilder.packing(key: "\(id)|g", quantity: 300, unit: .g)
            #expect(!packing.packs.isEmpty, "\(id)")
        }
        let beans = ShoppingListBuilder.build(from: [
            IngredientDTO(name: "Haricots verts surgelés", quantity: 300, unit: "g", aisle: .surgeles, costEur: 0),
        ])
        #expect(beans.first?.aisle == .surgeles)
        let item = try #require(ManualStock.stockItem(
            ManualStockItem(productId: "haricots verts", quantity: 750, addedDay: 0, estimated: false, frozen: true)
        ))
        #expect(!item.frozen)
    }

    /// Paquet sec entamé de la semaine type (gardé au moins 60 jours).
    func dryLine(_ context: ModelContext, _ targets: NutritionTargets) throws -> ShoppingLine {
        let probe = try PlanStore.saveWeek(
            try Fixture.week(), startDay: PlanStoreTests.start.adding(days: -60), targets: targets, createdAt: .now, in: context
        )
        defer { try? PlanStore.deletePlan(probe, in: context) }
        return try #require(probe.shoppingItems.map(\.line).first { line in
            line.unit == .g && ShoppingListBuilder.packing(key: line.key, quantity: line.totalQuantity, unit: line.unit).keepsDays >= 60
                && PriceCatalog.shared.purchasedFood(productId: String(line.key.split(separator: "|")[0])) != nil
        }, "la semaine type doit contenir un produit sec")
    }

    func quantity(of line: ShoppingLine, in entries: [StockEntry]) -> Double {
        entries.filter { ShoppingListBuilder.purchase(of: $0.ingredient, prices: .shared)?.key == line.key }
            .reduce(0) { $0 + $1.ingredient.quantity }
    }

    /// 500 g de plus que le besoin : ligne déduite, le reste passe au planning suivant, puis diminue sans doubler.
    @Test func deductedThenCarriedOnceAndDecreasing() throws {
        try ManualStock.$suiteName.withValue(suite) {
            let (container, context, targets) = try PlanStoreTests.setup()
            _ = container
            let dry = try dryLine(context, targets)
            let productId = String(dry.key.split(separator: "|")[0])
            let need = dry.totalQuantity
            ManualStock.save([ManualStockItem(
                productId: productId, quantity: need * 3 + 500, addedDay: PlanStoreTests.start.julianDayNumber, estimated: false
            )])
            let first = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
            )
            let line = try #require(first.shoppingItems.first { $0.key == dry.key })
            #expect(line.totalQuantity == 0)
            let second = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 7), targets: targets, createdAt: .now, in: context
            )
            let third = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 14), targets: targets, createdAt: .now, in: context
            )
            let added = try #require(ManualStock.stockItem(ManualStock.items()[0])).ingredient.quantity
            let intoSecond = quantity(of: dry, in: PlanStore.stockEntries(for: second, in: context))
            let intoThird = quantity(of: dry, in: PlanStore.stockEntries(for: third, in: context))
            #expect(intoSecond > 0 && intoSecond < added)
            #expect(intoThird > 0 && intoThird < intoSecond)
            #expect(PlanStore.stockEntries(for: third, in: context).contains { $0.manualID == ManualStock.items()[0].id })
        }
        ManualStock.clear(in: UserDefaults(suiteName: suite)!)
    }

    /// Sixième planning : l'article ajouté reste en stock tant qu'il se garde, au-delà des 4 plannings remontés.
    @Test func survivesLongChains() throws {
        try ManualStock.$suiteName.withValue(suite) {
            let (container, context, targets) = try PlanStoreTests.setup()
            _ = container
            let dry = try dryLine(context, targets)
            ManualStock.save([ManualStockItem(
                productId: String(dry.key.split(separator: "|")[0]), quantity: 50_000,
                addedDay: PlanStoreTests.start.julianDayNumber, estimated: true
            )])
            var plans: [WeeklyPlan] = []
            for week in 0..<6 {
                plans.append(try PlanStore.saveWeek(
                    try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 7 * week), targets: targets, createdAt: .now,
                    in: context
                ))
            }
            #expect(quantity(of: dry, in: PlanStore.stockEntries(for: plans[5], in: context)) > 0)
        }
        ManualStock.clear(in: UserDefaults(suiteName: suite)!)
    }

    /// Planning repris après plus de 8 jours sans planning : l'article ajouté avant est toujours là.
    @Test func survivesAGapBetweenPlans() throws {
        try ManualStock.$suiteName.withValue(suite) {
            let (container, context, targets) = try PlanStoreTests.setup()
            _ = container
            let dry = try dryLine(context, targets)
            ManualStock.save([ManualStockItem(
                productId: String(dry.key.split(separator: "|")[0]), quantity: 50_000,
                addedDay: PlanStoreTests.start.julianDayNumber, estimated: true
            )])
            _ = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
            )
            let later = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 20), targets: targets, createdAt: .now, in: context
            )
            #expect(PlanStore.previousPlan(before: later, in: context) == nil)
            #expect(quantity(of: dry, in: PlanStore.stockEntries(for: later, in: context)) > 0)
        }
        ManualStock.clear(in: UserDefaults(suiteName: suite)!)
    }

    /// Même produit déclaré à écouler et ajouté au stock : déduit une seule fois.
    @Test func declaredPantryWinsOverManualStock() throws {
        try ManualStock.$suiteName.withValue(suite) {
            let (container, context, targets) = try PlanStoreTests.setup()
            _ = container
            let dry = try dryLine(context, targets)
            let item = ManualStockItem(
                productId: String(dry.key.split(separator: "|")[0]), quantity: 100, addedDay: PlanStoreTests.start.julianDayNumber,
                estimated: false
            )
            ManualStock.save([item])
            let declared = try #require(ManualStock.stockItem(item)).ingredient
            let plan = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, pantry: [declared],
                in: context
            )
            #expect(quantity(of: dry, in: PlanStore.stockEntries(for: plan, in: context)) == 0)
            let line = try #require(PlanStore.shoppingLines(for: plan, in: context).first { $0.key == dry.key })
            #expect(abs(line.fromPantry - 100) <= 1)
        }
        ManualStock.clear(in: UserDefaults(suiteName: suite)!)
    }

    /// « Je n'en ai plus » : reste calculé retiré ; les achats suivants comptent de nouveau.
    @Test func removedLeftoversLeaveTheStock() throws {
        try ManualStock.$suiteName.withValue(suite) {
            let (container, context, targets) = try PlanStoreTests.setup()
            _ = container
            let first = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
            )
            for item in first.shoppingItems { item.isChecked = true }
            let second = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 7), targets: targets, createdAt: .now, in: context
            )
            let entry = try #require(PlanStore.stockEntries(for: second, in: context).first)
            let key = try #require(ShoppingListBuilder.purchase(of: entry.ingredient, prices: .shared)?.key)
            ManualStock.remove(key: key, on: PlanStoreTests.start.adding(days: 7).julianDayNumber)
            #expect(!PlanStore.stockEntries(for: second, in: context).contains {
                ShoppingListBuilder.purchase(of: $0.ingredient, prices: .shared)?.key == key
            })
        }
        ManualStock.clear(in: UserDefaults(suiteName: suite)!)
    }

    /// Correction depuis la page du planning suivant, quantité montrée gardée : l'article corrigé entre dans ce
    /// planning, sans repasser par les repas du planning d'avant (ancien jour d'ajout : consommé deux fois).
    @Test func correctedItemIsNotConsumedTwice() throws {
        try ManualStock.$suiteName.withValue(suite) {
            let (container, context, targets) = try PlanStoreTests.setup()
            _ = container
            let dry = try dryLine(context, targets)
            let productId = String(dry.key.split(separator: "|")[0])
            let added = PlanStoreTests.start.julianDayNumber
            ManualStock.save([ManualStockItem(productId: productId, quantity: dry.totalQuantity * 3, addedDay: added, estimated: false)])
            _ = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
            )
            let second = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 7), targets: targets, createdAt: .now, in: context
            )
            let shown = quantity(of: dry, in: PlanStore.stockEntries(for: second, in: context))
            let food = try #require(PriceCatalog.shared.purchasedFood(productId: productId))
            @MainActor func corrected(addedDay: Int) -> Double {
                ManualStock.save([ManualStockItem(
                    productId: productId, quantity: (shown / food.edibleYield).rounded(), addedDay: addedDay, estimated: false
                )])
                return quantity(of: dry, in: PlanStore.stockEntries(for: second, in: context))
            }
            #expect(corrected(addedDay: added) < shown)
            // Corrigé pendant le premier planning (jour 3), depuis la page du second.
            let day = ManualStock.entryDay(
                today: added + 3, planStart: second.startDay.julianDayNumber, correcting: true
            )
            #expect(abs(corrected(addedDay: day) - shown) <= 1)
            #expect(ManualStock.entryDay(today: added + 3, planStart: second.startDay.julianDayNumber, correcting: false) == added + 3)
        }
        ManualStock.clear(in: UserDefaults(suiteName: suite)!)
    }

    /// « Ne tient pas jusqu'à la fin du planning » : article frais encore bon au début (montré à part), article sec
    /// déjà mangé par le planning d'avant (absent), article qui tient (dans le stock, pas à part).
    @Test func tooShortListsOnlyWhatIsStillThere() throws {
        try ManualStock.$suiteName.withValue(suite) {
            let (container, context, targets) = try PlanStoreTests.setup()
            _ = container
            let dry = try dryLine(context, targets)
            let start = PlanStoreTests.start.julianDayNumber
            let eaten = ManualStockItem(
                productId: String(dry.key.split(separator: "|")[0]), quantity: 10, addedDay: start, estimated: false
            )
            let fresh = ManualStockItem(productId: "tomate", quantity: 500, addedDay: start + 7, estimated: false)
            ManualStock.save([eaten, fresh])
            _ = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
            )
            let second = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 7), targets: targets, createdAt: .now, in: context
            )
            let shown = Set(PlanStore.stockEntries(for: second, in: context).compactMap(\.manualID))
            let atStart = Set(PlanStore.stockEntries(for: second, goodOn: second.startDay, in: context).compactMap(\.manualID))
            #expect(!shown.contains(fresh.id))
            #expect(atStart.subtracting(shown) == [fresh.id])
        }
        ManualStock.clear(in: UserDefaults(suiteName: suite)!)
    }

    /// FR-2728 : le stock montré baisse quand un repas est mangé (en partie : sa part), remonte s'il est décoché ;
    /// repas sautés ou prévus : rien. Report au planning suivant inchangé.
    @Test func shownStockDropsWithEatenMealsOnly() throws {
        try ManualStock.$suiteName.withValue(suite) {
            let (container, context, targets) = try PlanStoreTests.setup()
            _ = container
            let dry = try dryLine(context, targets)
            ManualStock.save([ManualStockItem(
                productId: String(dry.key.split(separator: "|")[0]), quantity: dry.totalQuantity * 3,
                addedDay: PlanStoreTests.start.julianDayNumber, estimated: false
            )])
            let plan = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
            )
            let next = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 7), targets: targets, createdAt: .now, in: context
            )
            @MainActor func shown() -> Double {
                quantity(of: dry, in: PlanStore.shownStock(PlanStore.stockEntries(for: plan, in: context), for: plan, in: context))
            }
            let incoming = shown()
            let carried = quantity(of: dry, in: PlanStore.stockEntries(for: next, in: context))
            let users = plan.days.flatMap(\.meals).filter { meal in
                meal.ingredients.contains { ShoppingListBuilder.purchase(of: $0, prices: .shared)?.key == dry.key }
            }
            let meal = try #require(users.first)
            meal.status = .skipped
            #expect(shown() == incoming)
            meal.status = .eaten
            let eaten = shown()
            #expect(eaten < incoming)
            meal.eatenFraction = 0.5
            #expect(shown() > eaten && shown() < incoming)
            meal.eatenFraction = nil
            meal.status = .planned
            #expect(shown() == incoming)
            // Report : inchangé (tous les repas non sautés comptent déjà).
            meal.status = .eaten
            #expect(quantity(of: dry, in: PlanStore.stockEntries(for: next, in: context)) == carried)
        }
        ManualStock.clear(in: UserDefaults(suiteName: suite)!)
    }

    /// Repas sautés : leurs ingrédients restent en stock pour le planning suivant (remplace « écouler les restes »).
    @Test func skippedMealsLeaveTheirStock() throws {
        try ManualStock.$suiteName.withValue(suite) {
            let (container, context, targets) = try PlanStoreTests.setup()
            _ = container
            let dry = try dryLine(context, targets)
            ManualStock.save([ManualStockItem(
                productId: String(dry.key.split(separator: "|")[0]), quantity: dry.totalQuantity * 2,
                addedDay: PlanStoreTests.start.julianDayNumber, estimated: false
            )])
            let first = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
            )
            let second = try PlanStore.saveWeek(
                try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 7), targets: targets, createdAt: .now, in: context
            )
            let eaten = quantity(of: dry, in: PlanStore.stockEntries(for: second, in: context))
            for meal in first.days.flatMap(\.meals) { meal.status = .skipped }
            let skipped = quantity(of: dry, in: PlanStore.stockEntries(for: second, in: context))
            let added = try #require(ManualStock.stockItem(ManualStock.items()[0])).ingredient.quantity
            #expect(eaten < skipped)
            #expect(skipped == added)
        }
        ManualStock.clear(in: UserDefaults(suiteName: suite)!)
    }
}

