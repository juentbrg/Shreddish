import Foundation
import SwiftData

/// Report des achats d'une semaine à l'autre (spec 017, FR-1706) : les paquets entamés d'articles cochés
/// (« déjà achetés ») sont déduits des courses suivantes, et ce qui reste du stock passe aux semaines d'après
/// (spec 027, FR-2722) tant qu'il reste bon selon la conservation de chaque produit (FR-2723).
extension PlanStore {
    /// Planning qui précède directement `plan` (fini au plus 7 jours avant son début), actif ou archivé.
    public static func previousPlan(before plan: WeeklyPlan, in context: ModelContext) -> WeeklyPlan? {
        let plans = (try? context.fetch(FetchDescriptor<WeeklyPlan>())) ?? []
        return plans
            .filter { $0.id != plan.id && $0.startDay < plan.startDay && $0.endDay >= plan.startDay.adding(days: -8) }
            .max { ($0.startDay, $0.createdAt) < ($1.startDay, $1.createdAt) }
    }

    /// Plannings remontés au plus pour le stock (borne de récursion ; la conservation fait le tri, FR-2723).
    static let carryWeeks = 4

    /// Stock laissé par les plannings précédents et ajouté à la main, encore bon jusqu'au dernier jour de `plan`, hors
    /// ingrédients déjà déclarés à écouler.
    public static func carriedStock(for plan: WeeklyPlan, in context: ModelContext) -> [IngredientDTO] {
        stockEntries(for: plan, in: context).map(\.ingredient)
    }

    /// Même stock avec le dernier jour où chaque article reste bon, pour le montrer (FR-2723, FR-2725).
    public static func stockEntries(for plan: WeeklyPlan, in context: ModelContext) -> [StockEntry] {
        usableStock(
            history: history(from: previousPlan(before: plan, in: context), in: context), endDay: plan.endDay,
            declared: plan.pantry, in: context
        )
    }

    /// Stock pour un planning à venir du `startDay` au `endDay` (génération, spec 027 FR-2714).
    public static func carriedStock(
        before startDay: LocalDay, through endDay: LocalDay, declared: [IngredientDTO], in context: ModelContext
    ) -> [IngredientDTO] {
        stockEntries(before: startDay, through: endDay, declared: declared, in: context).map(\.ingredient)
    }

    /// Stock d'un planning pas encore créé (page « Gérer mon stock » sans planning, génération).
    public static func stockEntries(
        before startDay: LocalDay, through endDay: LocalDay, declared: [IngredientDTO], in context: ModelContext
    ) -> [StockEntry] {
        let plans = (try? context.fetch(FetchDescriptor<WeeklyPlan>())) ?? []
        let previous = plans
            .filter { $0.startDay < startDay && $0.endDay >= startDay.adding(days: -8) }
            .max { ($0.startDay, $0.createdAt) < ($1.startDay, $1.createdAt) }
        return usableStock(
            history: history(from: previous, in: context), endDay: endDay, declared: declared, in: context
        )
    }

    /// Plannings suivis avant un planning : le précédent, puis le sien… (`carryWeeks` au plus).
    private static func history(from previous: WeeklyPlan?, in context: ModelContext) -> [WeeklyPlan] {
        var plans: [WeeklyPlan] = []
        var current = previous
        while let plan = current, plans.count < carryWeeks {
            plans.append(plan)
            current = previousPlan(before: plan, in: context)
        }
        return plans
    }

    /// Stock entrant dans le planning visé (fini le `endDay`), `history` : plannings précédents, du plus récent au
    /// plus ancien. Articles ajoutés à la main entrés une seule fois (`ManualStock.entryIndex`), stock déclaré épuisé
    /// retiré à chaque étape.
    private static func usableStock(
        history: [WeeklyPlan], endDay: LocalDay, declared: [IngredientDTO], in context: ModelContext
    ) -> [StockEntry] {
        let chainEnds = [endDay.julianDayNumber] + history.map(\.endDay.julianDayNumber)
        let manual = ManualStock.entries(ManualStock.items(), chainEndDays: chainEnds)
        let removals = ManualStock.removals()
        /// Stock entrant dans `history[index - 1]` (index 0 : planning visé), venu de `history[index]` et plus anciens.
        func carried(into index: Int) -> [StockItem] {
            let last = chainEnds[index]
            guard index < history.count else {
                return ShoppingListBuilder.usable(manual[index] ?? [], through: last)
            }
            let source = history[index]
            let accepted = PlanHacks.accepted(planId: source.id)
            let before = carried(into: index + 1)
            // Stock consommé par tous ses repas, recalculé avec ce stock entrant : les articles enregistrés ne gardent pas
            // la part prise dans le stock.
            let consumed = shoppingLines(for: source, in: context, allMeals: true, carried: before.map(\.ingredient))
            let after = ShoppingListBuilder.stockAfter(
                lines: consumed, bought: source.shoppingItems.filter(\.isChecked).map(\.line),
                carried: before, declared: source.pantry, boughtDay: source.startDay.julianDayNumber, accepted: accepted
            )
            let present = ManualStock.withoutRemoved(after + (manual[index] ?? []), removals: removals, accepted: accepted)
            return ShoppingListBuilder.usable(present, through: last, accepted: accepted)
        }
        let names = Set(declared.map { TextNormalizer.singular($0.name) })
        let accepted = history.first.map { PlanHacks.accepted(planId: $0.id) } ?? []
        return carried(into: 0)
            .filter { !names.contains(TextNormalizer.singular($0.ingredient.name)) }
            .map { item in
                let keeps = ShoppingListBuilder.keepsDays(of: item, accepted: accepted) ?? ShelfLife.pantryDays
                return StockEntry(
                    ingredient: item.ingredient, lastDay: LocalDay(julianDayNumber: item.boughtDay + keeps), manualID: item.manualID
                )
            }
    }

    /// Courses du planning suivant recalculées après une coche (reste déjà acheté), coches conservées.
    public static func rebuildFollowingShoppingList(after plan: WeeklyPlan, in context: ModelContext) {
        let next = activePlans(in: context)
            .filter { $0.startDay > plan.startDay && previousPlan(before: $0, in: context)?.id == plan.id }
        for following in next { rebuildShoppingList(for: following, in: context) }
    }
}
