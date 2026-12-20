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

    /// Même stock avec le dernier jour où chaque article reste bon, pour le montrer (FR-2723, FR-2725). `goodOn` :
    /// stock encore bon ce jour-là plutôt que jusqu'au dernier jour du planning (articles qui ne tiennent pas jusqu'au
    /// bout, déjà diminués des repas d'avant).
    public static func stockEntries(for plan: WeeklyPlan, goodOn: LocalDay? = nil, in context: ModelContext) -> [StockEntry] {
        usableStock(
            history: history(from: previousPlan(before: plan, in: context), in: context), endDay: plan.endDay,
            declared: plan.pantry, goodOn: goodOn, in: context
        )
    }

    /// Stock montré pour un planning (FR-2728) : `entries` (stock entrant, `stockEntries`) diminué de ce qu'ont pris
    /// ses repas mangés (part mangée d'un repas mangé en partie), même clé d'achat et même part comestible que le report ;
    /// produit épuisé retiré. Repas prévus ou sautés : rien. Calcul dérivé, rien d'enregistré : un repas décoché rend sa
    /// part. Report au planning suivant inchangé (`usableStock`, tous les repas non sautés).
    public static func shownStock(_ entries: [StockEntry], for plan: WeeklyPlan, in context: ModelContext) -> [StockEntry] {
        let meals = plan.days.flatMap(\.meals).filter { $0.status == .eaten }
        guard !meals.isEmpty, !entries.isEmpty else { return entries }
        let owned = (try? context.fetch(FetchDescriptor<Preferences>()))?.first?.supplementList ?? []
        let ingredients = meals.flatMap { meal in
            meal.ingredients.map { ingredient in
                var part = ingredient
                part.quantity *= meal.eatenFraction ?? 1
                part.costEur *= meal.eatenFraction ?? 1
                return part
            }
        }
        let accepted = PlanHacks.accepted(planId: plan.id)
        let carried = entries.map { StockItem(ingredient: $0.ingredient, boughtDay: 0, manualID: $0.manualID) }
        let lines = ShoppingListBuilder.build(
            from: Household.scaled(ingredients, portions: Household.portions(in: context)), owned: owned,
            pantry: plan.pantry + carried.map(\.ingredient), accepted: accepted
        )
        let left = ShoppingListBuilder.left(lines: lines, carried: carried, declared: plan.pantry, accepted: accepted)
        return zip(entries, left).compactMap { entry, item in
            guard let item else { return nil }
            var shown = entry
            shown.ingredient.quantity = item.ingredient.quantity
            shown.eaten = max(0, entry.ingredient.quantity - item.ingredient.quantity)
            return shown
        }
    }

    /// Stock pour un planning à venir du `startDay` au `endDay` (génération, spec 027 FR-2714).
    public static func carriedStock(
        before startDay: LocalDay, through endDay: LocalDay, declared: [IngredientDTO], in context: ModelContext
    ) -> [IngredientDTO] {
        stockEntries(before: startDay, through: endDay, declared: declared, in: context).map(\.ingredient)
    }

    /// Stock d'un planning pas encore créé (page « Gérer mon stock » sans planning, génération).
    public static func stockEntries(
        before startDay: LocalDay, through endDay: LocalDay, declared: [IngredientDTO], goodOn: LocalDay? = nil,
        in context: ModelContext
    ) -> [StockEntry] {
        let plans = (try? context.fetch(FetchDescriptor<WeeklyPlan>())) ?? []
        let previous = plans
            .filter { $0.startDay < startDay && $0.endDay >= startDay.adding(days: -8) }
            .max { ($0.startDay, $0.createdAt) < ($1.startDay, $1.createdAt) }
        return usableStock(
            history: history(from: previous, in: context), endDay: endDay, declared: declared, goodOn: goodOn, in: context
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
    /// retiré à chaque étape. `goodOn` : dernier tri sur la conservation à ce jour plutôt qu'au `endDay`.
    private static func usableStock(
        history: [WeeklyPlan], endDay: LocalDay, declared: [IngredientDTO], goodOn: LocalDay? = nil, in context: ModelContext
    ) -> [StockEntry] {
        let chainEnds = [endDay.julianDayNumber] + history.map(\.endDay.julianDayNumber)
        let manual = ManualStock.entries(ManualStock.items(), chainEndDays: chainEnds)
        let removals = ManualStock.removals()
        /// Stock entrant dans `history[index - 1]` (index 0 : planning visé), venu de `history[index]` et plus anciens.
        func carried(into index: Int) -> [StockItem] {
            let last = index == 0 ? goodOn?.julianDayNumber ?? chainEnds[0] : chainEnds[index]
            guard index < history.count else {
                return ShoppingListBuilder.usable(manual[index] ?? [], through: last)
            }
            let source = history[index]
            let accepted = PlanHacks.accepted(planId: source.id)
            let before = carried(into: index + 1)
            // Stock consommé par tous ses repas, recalculé avec ce stock entrant : les articles enregistrés ne gardent pas
            // la part prise dans le stock.
            // Repas sautés exclus : ce qu'ils devaient prendre aux achats reste en stock (2026-12-20).
            let consumed = shoppingLines(for: source, in: context, allMeals: true, carried: before.map(\.ingredient))
            // Article coché sous une ancienne clé (spec 020) : rattaché à sa clé actuelle, comparé aux repas.
            let keys = Set(consumed.map(\.key))
            let bought = source.shoppingItems.filter(\.isChecked).map { item in
                var line = item.line
                if !keys.contains(line.key),
                   let current = ShoppingListBuilder.currentKey(of: item.name, unit: item.unit, aisle: item.aisle) {
                    line.key = current
                }
                return line
            }
            let after = ShoppingListBuilder.stockAfter(
                lines: consumed, bought: bought,
                carried: before, declared: source.pantry, boughtDay: source.startDay.julianDayNumber,
                skipped: skippedLines(for: source, in: context), accepted: accepted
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

    /// Courses des repas sautés d'un planning, sans stock : part des achats qu'ils devaient prendre (2026-12-20).
    static func skippedLines(for plan: WeeklyPlan, in context: ModelContext) -> [ShoppingLine] {
        let meals = plan.days.flatMap(\.meals).filter { $0.status == .skipped }
        guard !meals.isEmpty else { return [] }
        let owned = (try? context.fetch(FetchDescriptor<Preferences>()))?.first?.supplementList ?? []
        return ShoppingListBuilder.build(
            from: Household.scaled(meals.flatMap(\.ingredients), portions: Household.portions(in: context)), owned: owned,
            pantry: [], accepted: PlanHacks.accepted(planId: plan.id)
        )
    }

    /// Courses du planning suivant recalculées après une coche (reste déjà acheté), coches conservées.
    public static func rebuildFollowingShoppingList(after plan: WeeklyPlan, in context: ModelContext) {
        let next = activePlans(in: context)
            .filter { $0.startDay > plan.startDay && previousPlan(before: $0, in: context)?.id == plan.id }
        for following in next { rebuildShoppingList(for: following, in: context) }
    }
}
