import Foundation
import ShreddishCore

/// Spec 018 : budget vérifié sur le coût calculé par l'application (table de prix), plus par l'IA.
extension PlanGenerator {
    /// Appels au plus pour faire baisser les courses d'une semaine (spec 027).
    static let maxCostRetries = 6

    /// Semaine au-dessus du plafond (spec 027) : les repas les plus chers, assez pour combler l'écart au budget en
    /// divisant leur coût par deux (6 au plus), renvoyés à l'IA avec le total des courses ; chaque remplaçant est
    /// gardé si la semaine coûte moins sans s'écarter des cibles du jour. `locked` : repas à garder (« jour-rang »),
    /// en plus des recettes sauvegardées et des repas de session.
    func retryOverBudgetMeals(_ days: [DayPlanDTO], ctx: Context, locked: Set<String> = []) async -> [DayPlanDTO] {
        let weekCost = Self.weekCost(of: days, ctx: ctx)
        let budget = ctx.constraints.weeklyBudgetEur
        guard ctx.constraints.budgetCeilingEur > 0, !days.isEmpty, weekCost > ctx.constraints.budgetCeilingEur + 0.01 else {
            return days
        }
        let excess = weekCost - budget
        let picked = Self.costlyMeals(days, excess: excess, locked: locked, recipeNames: Set(ctx.recipes.map(\.name)))
        guard !picked.isEmpty else { return days }
        // Part à retirer de chaque repas choisi, 65 % au plus.
        let cut = min(excess / picked.reduce(0) { $0 + $1.cost }, 0.65)
        let bought = Self.weekIngredients(days)
        let avoid = days.flatMap(\.meals).map(\.name)
        var replacements: [MealSlot: MealDTO] = [:]
        await withTaskGroup(of: (MealSlot, MealDTO?).self) { group in
            for slot in picked {
                guard let day = days.first(where: { $0.dayOffset == slot.offset }) else { continue }
                let meal = day.meals[slot.index]
                let limit = meal.costEur * (1 - cut)
                let feedback = PromptBuilder.weekOverBudgetFeedback(
                    weekCostEur: weekCost, budgetEur: budget, mealCostEur: meal.costEur, limitEur: limit,
                    expensive: Array(meal.ingredients.sorted { $0.costEur > $1.costEur }.prefix(3)), weekIngredients: bought
                )
                group.addTask {
                    (slot, await self.cheaperMeal(at: slot.index, in: day, limit: limit, feedback: feedback, avoid: avoid, ctx: ctx))
                }
            }
            for await (slot, meal) in group {
                if let meal { replacements[slot] = meal }
            }
        }
        var result = days
        // Plus chers d'abord ; égalité départagée par jour puis rang (ordre stable, même ordre sur Android).
        let ordered = replacements.sorted { ($1.key.cost, $0.key.offset, $0.key.index) < ($0.key.cost, $1.key.offset, $1.key.index) }
        for (slot, candidate) in ordered {
            guard let dayIndex = result.firstIndex(where: { $0.dayOffset == slot.offset }) else { continue }
            var trial = result
            trial[dayIndex].meals[slot.index] = candidate
            let targets = ctx.targets.macros
            let before = Totals.targetDistance(Totals.planned(result[dayIndex].meals), targets: targets)
            let after = Totals.targetDistance(Totals.planned(trial[dayIndex].meals), targets: targets)
            if after <= before + 0.15, VarietyCheck.repeatedDays(trial).count <= VarietyCheck.repeatedDays(result).count,
               Self.weekCost(of: trial, ctx: ctx) < Self.weekCost(of: result, ctx: ctx) - 0.01 {
                result = trial
            }
        }
        return result
    }

    /// Repas les plus chers, assez pour combler `excess` en divisant leur coût par deux (6 au plus) ; recettes
    /// sauvegardées, repas de session et repas verrouillés exclus.
    static func costlyMeals(_ days: [DayPlanDTO], excess: Double, locked: Set<String>, recipeNames: Set<String>) -> [MealSlot] {
        let candidates = days.flatMap { day in
            day.meals.indices.compactMap { index -> MealSlot? in
                let meal = day.meals[index]
                guard !locked.contains("\(day.dayOffset)-\(index)"), !recipeNames.contains(meal.name),
                      meal.prepSessionRef == nil, meal.costEur > 0 else { return nil }
                return MealSlot(offset: day.dayOffset, index: index, cost: meal.costEur)
            }
        }
        .sorted { $0.cost > $1.cost }
        var picked: [MealSlot] = []
        for slot in candidates where picked.reduce(0, { $0 + $1.cost / 2 }) < excess && picked.count < maxCostRetries {
            picked.append(slot)
        }
        return picked
    }

    /// Repas d'un jour, par rang, et son coût.
    struct MealSlot: Hashable, Sendable {
        let offset: Int
        let index: Int
        let cost: Double
    }

    /// Ingrédients de la semaine, les plus présents d'abord (paquets déjà ouverts à réutiliser).
    static func weekIngredients(_ days: [DayPlanDTO]) -> [String] {
        let names = days.flatMap(\.meals).flatMap(\.ingredients).map(\.name)
        let counts = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }

    /// Remplaçant moins cher d'un repas, portions ajustées aux macros restantes du jour ; `nil` en cas d'échec ou
    /// s'il ne coûte pas moins.
    func cheaperMeal(
        at index: Int, in day: DayPlanDTO, limit: Double, feedback: String, avoid: [String], ctx: Context
    ) async -> MealDTO? {
        let meal = day.meals[index]
        var others = day.meals
        others.remove(at: index)
        var constraints = ctx.constraints
        constraints.costLimitEur = limit
        let input = PromptBuilder.replaceMealInput(
            targets: ctx.targets.macros, goal: ctx.goal, preferences: ctx.preferences, dayOffset: day.dayOffset,
            existingDayMeals: others, mealTypeToReplace: meal.type, avoidMealNames: avoid, costLimitEur: limit,
            feedback: feedback
        )
        guard let data = try? await client.generate(
            kind: .meal, instructions: PromptBuilder.systemInstructions(), input: input, model: ctx.model, apiKey: ctx.apiKey
        ), let decoded = try? AIResponseDecoder.decodeMeal(data) else { return nil }
        let result = AIOutputValidator.validate(meal: decoded, constraints: constraints, expectedType: meal.type)
        guard var draft = result.sanitized else { return nil }
        draft.prepSessionRef = nil
        draft.time = meal.time
        await answerFoodQuestions(for: [draft], ctx: ctx)
        let (resolved, _) = resolvedWithParts(draft, resolver: ctx.resolver)
        let remaining = ctx.targets.macros - Totals.planned(others)
        var replacement = PortionAdjuster.adjust([resolved], to: remaining, resolver: ctx.resolver, oil: ctx.oil)[0]
        if !RecipeConsistency.stepsMatch(replacement) { replacement.steps = [] }
        return replacement.costEur < meal.costEur - 0.01 ? replacement : nil
    }

    /// Une régénération du jour avec ses ingrédients les plus chers ; `nil` si elle ne coûte pas moins ou
    /// s'écarte plus des cibles.
    func cheaperDay(than day: DayPlanDTO, limit: Double, avoid: [String], ctx: Context) async -> DayPlanDTO? {
        let cost = Self.cost(of: [day])
        let expensive = day.meals.flatMap(\.ingredients).sorted { $0.costEur > $1.costEur }.prefix(3)
        let feedback = PromptBuilder.overBudgetFeedback(costEur: cost, ceilingEur: limit, expensive: Array(expensive))
        guard let result = try? await requestDay(ctx, offset: day.dayOffset, avoid: avoid, costLimit: limit, correction: feedback),
              let draft = result.sanitized, let candidate = await finish([draft], ctx: ctx).days.first else { return nil }
        let targets = ctx.targets.macros
        let before = Totals.targetDistance(Totals.planned(day.meals), targets: targets)
        let after = Totals.targetDistance(Totals.planned(candidate.meals), targets: targets)
        return Self.cost(of: [candidate]) < cost && after <= before + 0.15 ? candidate : nil
    }

    static func cost(of days: [DayPlanDTO]) -> Double {
        days.flatMap(\.meals).reduce(0) { $0 + $1.costEur }
    }

    /// Coût de la semaine comparé au budget, comme l'onglet Courses : ticket en paquets entiers, ou ticket moins
    /// les restes qui se gardent, selon le réglage (spec 027).
    static func weekCost(of days: [DayPlanDTO], ctx: Context) -> Double {
        let owned = ctx.constraints.ownedSupplements
        let summary = ShoppingListBuilder.summary(ShoppingListBuilder.build(from: days, owned: owned, pantry: ctx.pantry))
        return summary.budgetCostEur(ctx.constraints.budgetBasis)
    }
}
