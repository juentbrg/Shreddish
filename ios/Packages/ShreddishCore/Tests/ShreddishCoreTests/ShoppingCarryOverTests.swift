import Foundation
import SwiftData
import Testing
@testable import ShreddishCore

/// Restes déjà achetés reportés sur les courses de la semaine suivante (spec 017, FR-1706).
@MainActor
struct ShoppingCarryOverTests {
    @Test func checkedLeftoversAreDeductedFromNextWeek() throws {
        let (container, context, targets) = try PlanStoreTests.setup()
        _ = container
        let first = try PlanStore.saveWeek(
            try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
        )
        let second = try PlanStore.saveWeek(
            try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 7), targets: targets, createdAt: .now, in: context
        )
        #expect(PlanStore.previousPlan(before: second, in: context)?.id == first.id)
        // Rien de coché : rien de reporté.
        #expect(PlanStore.carriedStock(for: second, in: context).isEmpty)
        let before = Dictionary(uniqueKeysWithValues: second.shoppingItems.map { ($0.key, $0.totalQuantity) })

        for item in first.shoppingItems { item.isChecked = true }
        let carried = PlanStore.carriedStock(for: second, in: context)
        try #require(!carried.isEmpty, "la semaine type doit laisser des paquets entamés non périssables")
        PlanStore.rebuildFollowingShoppingList(after: first, in: context)
        let after = Dictionary(uniqueKeysWithValues: second.shoppingItems.map { ($0.key, $0.totalQuantity) })
        #expect(after.contains { key, quantity in quantity < (before[key] ?? 0) })
        #expect(after.allSatisfy { key, quantity in quantity <= (before[key] ?? .infinity) })
    }

    /// FR-2727 : liste cochée mais pas validée, repas mangés au fil de la semaine. Les lignes cochées (achats réels)
    /// survivent à la reconstruction à l'affichage ; la validation de fin de semaine reporte toujours leurs restes.
    @Test func checkedLinesSurviveEatenMealsUntilAutoValidation() throws {
        let (container, context, targets) = try PlanStoreTests.setup()
        _ = container
        let first = try PlanStore.saveWeek(
            try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
        )
        let second = try PlanStore.saveWeek(
            try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 7), targets: targets, createdAt: .now, in: context
        )
        for item in first.shoppingItems { item.isChecked = true }
        let bought = Dictionary(uniqueKeysWithValues: first.shoppingItems.map { ($0.key, $0.totalQuantity) })
        let before = PlanStore.carriedStock(for: second, in: context).count
        try #require(before >= 5, "la semaine type doit laisser au moins 5 restes")
        // Tous les repas mangés, liste rouverte à l'écran : reconstruction à l'affichage.
        for meal in first.days.flatMap(\.meals) { meal.status = .eaten }
        PlanStore.rebuildStaleShoppingList(for: first, in: context)
        let kept = first.shoppingItems.filter(\.isChecked).map { ($0.key, $0.totalQuantity) }
        #expect(kept.count == bought.count)
        #expect(kept.allSatisfy { bought[$0.0] == $0.1 })
        // Fin de semaine : validation automatique, restes toujours reportés.
        PlanStore.validatePastShopping(today: first.endDay.adding(days: 1), in: context)
        #expect(PlanStore.carriedStock(for: second, in: context).count == before)
    }

    /// Spec 018 : article coché (déjà chez soi ou dans le panier) retiré du reste à acheter.
    @Test func checkedItemsLeaveTheRemainingCost() throws {
        let (container, context, targets) = try PlanStoreTests.setup()
        _ = container
        let plan = try PlanStore.saveWeek(
            try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
        )
        let total = plan.remainingShoppingEur
        #expect(abs(total - plan.shoppingSummary.checkoutEur) < 0.01)
        let item = try #require(plan.shoppingItems.max { $0.costEUR < $1.costEUR })
        item.isChecked = true
        #expect(abs(plan.remainingShoppingEur - (total - item.costEUR)) < 0.01)
        for item in plan.shoppingItems { item.isChecked = true }
        #expect(plan.remainingShoppingEur == 0)
    }

    @Test func perishableLeftoversAreNotCarried() throws {
        let (container, context, targets) = try PlanStoreTests.setup()
        _ = container
        let first = try PlanStore.saveWeek(
            try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
        )
        let second = try PlanStore.saveWeek(
            try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 7), targets: targets, createdAt: .now, in: context
        )
        for item in first.shoppingItems { item.isChecked = true }
        let perishable = Set(first.shoppingItems.filter(\.packing.perishable).map { TextNormalizer.singular($0.name) })
        let carried = Set(PlanStore.carriedStock(for: second, in: context).map { TextNormalizer.singular($0.name) })
        #expect(carried.isDisjoint(with: perishable))
    }

    /// FR-2722, FR-2723 : reste sec non utilisé la semaine 2 encore déduit la semaine 3 ; reste frais jamais reporté.
    @Test func unusedDryStockCarriesOverTwoPlans() throws {
        let (container, context, targets) = try PlanStoreTests.setup()
        _ = container
        let first = try PlanStore.saveWeek(
            try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
        )
        for item in first.shoppingItems { item.isChecked = true }
        let lines = first.shoppingItems.map(\.line)
        func keeps(_ line: ShoppingLine) -> Int {
            ShoppingListBuilder.packing(key: line.key, quantity: line.totalQuantity, unit: line.unit).keepsDays
        }
        let dry = try #require(
            lines.first { keeps($0) >= 30 && ShoppingListBuilder.leftovers([$0]).isEmpty == false },
            "la semaine type doit laisser un paquet sec entamé"
        )
        // Semaine 2 sans ce produit : son reste n'y sert pas.
        var second = try Fixture.week()
        for d in second.days.indices {
            for m in second.days[d].meals.indices {
                second.days[d].meals[m].ingredients.removeAll {
                    ShoppingListBuilder.purchase(of: $0, prices: .shared)?.key == dry.key
                }
            }
        }
        let middle = try PlanStore.saveWeek(
            second, startDay: PlanStoreTests.start.adding(days: 7), targets: targets, createdAt: .now, in: context
        )
        #expect(!middle.shoppingItems.contains { $0.key == dry.key })
        let third = try PlanStore.saveWeek(
            try Fixture.week(), startDay: PlanStoreTests.start.adding(days: 14), targets: targets, createdAt: .now, in: context
        )
        let carried = PlanStore.carriedStock(for: third, in: context).map { TextNormalizer.singular($0.name) }
        #expect(carried.contains(TextNormalizer.singular(dry.name)))
        let fresh = Set(lines.filter { keeps($0) < 13 }.map { TextNormalizer.singular($0.name) })
        #expect(Set(carried).isDisjoint(with: fresh))
    }

    /// FR-2723 : durées du catalogue lues telles quelles (1 jour pour la volaille crue, pas le repli des anciens drapeaux).
    @Test func catalogKeepDays() throws {
        let prices = PriceCatalog.shared
        #expect(prices.productsById["poulet filet"]?.keepsDays == 1)
        #expect(prices.productsById["porc filet"]?.keepsDays == 2)
        #expect(prices.productsById["riz blanc"]?.keepsDays == 365)
        #expect(prices.productsById["legumes surgeles"]?.keepsDays == 240)
        let chicken = try #require(prices.smartBuy(productId: "poulet filet"))
        #expect(chicken.freshDays == 1)
        #expect(chicken.product.keepsDays == ShelfLife.frozenDays)
    }

    /// FR-2724 : un oignon s'achète en vrac, pas en filet de 1 kg ; une grosse quantité revient moins cher en filet.
    @Test func onionsAreBoughtLooseUnlessTheNetIsCheaper() throws {
        let onion = try #require(PriceCatalog.shared.productsById["oignon"])
        let loose = try #require(onion.loose)
        let price = try #require(onion.price)
        let one = ShoppingListBuilder.packing(key: "oignon|g", quantity: 120, unit: .g)
        #expect(one.loosePieces == 1)
        #expect(one.packs.isEmpty)
        #expect(one.leftover == 0)
        #expect(abs((one.costEur ?? 0) - price * loose.pieceG / 1000) < 1e-9)
        let many = ShoppingListBuilder.packing(key: "oignon|g", quantity: 900, unit: .g)
        #expect(many.loosePieces == nil)
        #expect(many.packs == [PackCount(size: 1000, count: 1)])
        #expect(abs((many.costEur ?? 0) - price * (1 - loose.packDiscount)) < 1e-9)
        // Ligne de courses : prix des pièces en vrac, sans reste gardé.
        let line = try #require(ShoppingListBuilder.build(from: [
            IngredientDTO(name: "Oignon", quantity: 150, unit: "g", aisle: .fruitsLegumes, costEur: 0)
        ]).first)
        #expect(line.costEur == BudgetMath.cents(price * 2 * loose.pieceG / 1000))
        #expect(ShoppingListBuilder.summary([line]).keptEur == 0)
    }
}

/// Ingrédients des repas non mangés des jours passés, proposés à l'écoulement.
@MainActor
struct UneatenIngredientsTests {
    @Test func onlyPastUneatenMealsAreSuggested() throws {
        let (container, context, targets) = try PlanStoreTests.setup()
        _ = container
        let plan = try PlanStore.saveWeek(
            try Fixture.week(), startDay: PlanStoreTests.start, targets: targets, createdAt: .now, in: context
        )
        let today = PlanStoreTests.start.adding(days: 1)
        let day0 = try #require(plan.sortedDays.first)
        for meal in day0.sortedMeals { meal.status = .eaten }
        #expect(PlanStore.uneatenIngredients(in: [plan], before: today).isEmpty)
        let skipped = try #require(day0.sortedMeals.first)
        skipped.status = .skipped
        let names = Set(PlanStore.uneatenIngredients(in: [plan], before: today).map(\.name))
        #expect(names == Set(skipped.ingredients.map(\.name)))
    }
}
