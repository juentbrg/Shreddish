import Foundation
import ShreddishCore
import SwiftData

/// Spec 018 : budget vérifié sur le coût calculé par l'application (table de prix), plus par l'IA.
extension PlanGenerator {
    /// Semaine au-dessus du plafond (spec 027, FR-2703) : jusqu'à `BudgetReduction.maxRounds` tours ; à chaque tour,
    /// les repas qui utilisent les lignes de courses les plus chères (6 au plus) sont renvoyés à l'IA sans ces
    /// produits ; les remplaçants d'une même ligne sont essayés ensemble (un paquet ne disparaît du ticket que si
    /// tous ses repas changent), puis un par un, et gardés si la semaine coûte moins sans s'écarter des cibles du jour
    /// ni répéter les plats. Arrêt sous le plafond ou quand un tour gagne moins de 1 €. `locked` : repas à garder
    /// (« jour-rang »), en plus des recettes sauvegardées et des repas de session.
    func retryOverBudgetMeals(_ days: [DayPlanDTO], ctx: Context, locked: Set<String> = []) async -> [DayPlanDTO] {
        let ceiling = ctx.constraints.budgetCeilingEur
        guard ceiling > 0, !days.isEmpty else { return days }
        var result = days
        var avoid = days.flatMap(\.meals).map(\.name)
        for _ in 0..<BudgetReduction.maxRounds {
            let before = Self.weekCost(of: result, ctx: ctx)
            guard before > ceiling + 0.01 else { break }
            result = await reductionRound(result, cost: before, ctx: ctx, locked: locked, avoid: avoid)
            avoid += result.flatMap(\.meals).map(\.name).filter { !avoid.contains($0) }
            if before - Self.weekCost(of: result, ctx: ctx) < BudgetReduction.minRoundGainEur { break }
        }
        return result
    }

    /// Un tour de réduction : remplaçants demandés en parallèle, puis appliqués par ligne de courses.
    private func reductionRound(
        _ days: [DayPlanDTO], cost: Double, ctx: Context, locked: Set<String>, avoid: [String]
    ) async -> [DayPlanDTO] {
        let budget = ctx.constraints.weeklyBudgetEur
        let picked = BudgetReduction.targets(
            days, excess: cost - budget, locked: locked, recipeNames: Set(ctx.recipes.map(\.name)),
            owned: ctx.constraints.ownedSupplements, pantry: ctx.promptPantry
        )
        guard !picked.isEmpty else { return days }
        let bought = Self.weekIngredients(days)
        var drafts: [BudgetReduction.Target: MealDTO] = [:]
        await withTaskGroup(of: (BudgetReduction.Target, MealDTO?).self) { group in
            for target in picked {
                guard let day = days.first(where: { $0.dayOffset == target.offset }) else { continue }
                let meal = day.meals[target.index]
                let feedback = PromptBuilder.weekOverBudgetFeedback(
                    weekCostEur: cost, budgetEur: budget, mealCostEur: meal.costEur, drop: target.drop,
                    weekIngredients: bought.filter { !target.drop.contains($0) }
                )
                group.addTask {
                    (target, await self.mealDraft(at: target.index, in: day, limit: meal.costEur, feedback: feedback, avoid: avoid, ctx: ctx))
                }
            }
            for await (target, meal) in group {
                if let meal { drafts[target] = meal }
            }
        }
        // Un seul appel pour les ingrédients ambigus de tous les remplaçants.
        await answerFoodQuestions(for: Array(drafts.values), ctx: ctx)
        var replacements: [BudgetReduction.Target: MealDTO] = [:]
        for (target, draft) in drafts {
            guard let day = days.first(where: { $0.dayOffset == target.offset }) else { continue }
            replacements[target] = finishMeal(draft, at: target.index, in: day, ctx: ctx)
        }
        var result = days
        // Groupes dans l'ordre des lignes (plus chère d'abord), repas dans l'ordre du choix (même ordre sur Android).
        var groups: [(line: String, items: [(BudgetReduction.Target, MealDTO)])] = []
        for target in picked {
            guard let meal = replacements[target] else { continue }
            if let i = groups.firstIndex(where: { $0.line == target.line }) {
                groups[i].items.append((target, meal))
            } else {
                groups.append((target.line, [(target, meal)]))
            }
        }
        for group in groups {
            if let trial = accepted(group.items, in: result, ctx: ctx) {
                result = trial
                continue
            }
            guard group.items.count > 1 else { continue }
            for item in group.items {
                if let trial = accepted([item], in: result, ctx: ctx) { result = trial }
            }
        }
        return result
    }

    /// Semaine avec ces remplaçants si elle coûte moins, chaque jour changé reste près des cibles (protéines
    /// comprises) et les plats ne se répètent pas plus ; sinon `nil`.
    private func accepted(_ items: [(BudgetReduction.Target, MealDTO)], in days: [DayPlanDTO], ctx: Context) -> [DayPlanDTO]? {
        var trial = days
        for (target, meal) in items {
            guard let dayIndex = trial.firstIndex(where: { $0.dayOffset == target.offset }) else { return nil }
            trial[dayIndex].meals[target.index] = meal
        }
        let targets = ctx.targets.macros
        for offset in Set(items.map(\.0.offset)) {
            guard let old = days.first(where: { $0.dayOffset == offset }),
                  let new = trial.first(where: { $0.dayOffset == offset }) else { return nil }
            let oldTotals = Totals.planned(old.meals)
            let newTotals = Totals.planned(new.meals)
            let before = Totals.targetDistance(oldTotals, targets: targets)
            let after = Totals.targetDistance(newTotals, targets: targets)
            // Protéines jamais sacrifiées au budget : pas plus de 5 g sous la cible (ou sous l'ancien jour).
            let proteinFloor = min(oldTotals.proteinG, targets.proteinG) - BudgetReduction.proteinSlackG
            if after > before + 0.15 || newTotals.proteinG < proteinFloor { return nil }
        }
        // Santé, puis prix, puis variété (FR-2720) : compositions répétées et poisson en conserve en trop bloquent, pas une
        // autre protéine plus présente.
        let variety = ctx.preferences.variety
        func blocking(_ days: [DayPlanDTO]) -> Int {
            VarietyCheck.repeatedMeals(days, variety: variety).filter { $0.protein == nil }.count
                + VarietyCheck.healthRepeats(days, variety: variety)
        }
        guard blocking(trial) <= blocking(days),
              Self.weekCost(of: trial, ctx: ctx) < Self.weekCost(of: days, ctx: ctx) - 0.01 else { return nil }
        return trial
    }

    /// Ingrédients de la semaine, les plus présents d'abord (paquets déjà ouverts à réutiliser).
    static func weekIngredients(_ days: [DayPlanDTO]) -> [String] {
        let names = days.flatMap(\.meals).flatMap(\.ingredients).map(\.name)
        let counts = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }

    /// Brouillon de remplaçant d'un repas (retour `feedback`, plafond `limit`), sans étapes ; `nil` en cas d'échec.
    func mealDraft(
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
            feedback: feedback, budgetDays: ctx.constraints.dayCount
        )
        guard let data = try? await client.generate(
            kind: .mealDraft, instructions: PromptBuilder.systemInstructions(), input: input, model: ctx.model, access: ctx.access
        ), let decoded = try? AIResponseDecoder.decodeMeal(data) else { return nil }
        let result = AIOutputValidator.validate(meal: decoded, constraints: constraints, expectedType: meal.type)
        guard var draft = result.sanitized else { return nil }
        draft.prepSessionRef = nil
        draft.time = meal.time
        return draft
    }

    /// Brouillon rapproché de Ciqual (questions déjà posées), portions ajustées aux macros restantes du jour.
    func finishMeal(_ draft: MealDTO, at index: Int, in day: DayPlanDTO, ctx: Context) -> MealDTO {
        var others = day.meals
        others.remove(at: index)
        let (resolved, _) = resolvedWithParts(draft, resolver: ctx.resolver)
        let remaining = ctx.targets.macros - Totals.planned(others)
        var replacement = PortionAdjuster.adjust([resolved], to: remaining, resolver: ctx.resolver, oil: ctx.oil)[0]
        replacement = BudgetHack.applied(to: replacement, hacks: ctx.hacks)
        if !RecipeConsistency.stepsMatch(replacement) { replacement.steps = [] }
        return replacement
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

    /// Coût de la semaine comparé au budget, comme l'onglet Courses : ticket en paquets entiers (spec 027).
    static func weekCost(of days: [DayPlanDTO], ctx: Context) -> Double {
        weekSummary(of: days, ctx: ctx).checkoutEur
    }

    /// Stock gardé pour la suite compris dans le ticket (FR-2723).
    static func weekStock(of days: [DayPlanDTO], ctx: Context) -> Double {
        weekSummary(of: days, ctx: ctx).keptEur
    }

    private static func weekSummary(of days: [DayPlanDTO], ctx: Context) -> ShoppingSummary {
        weekSummary(
            of: days, owned: ctx.constraints.ownedSupplements, pantry: ctx.pantry + ctx.carried, accepted: ctx.shoppingAccepted
        )
    }

    private static func weekSummary(
        of days: [DayPlanDTO], owned: [String], pantry: [IngredientDTO], accepted: Set<String>
    ) -> ShoppingSummary {
        let lines = ShoppingListBuilder.build(from: days, owned: owned, pantry: pantry, accepted: accepted)
        return ShoppingListBuilder.summary(lines, accepted: accepted)
    }

    /// Courses de tout le planning après un changement partiel (repas remplacé, recette placée, jour régénéré),
    /// comparées au plafond de la période comme l'onglet Courses et « Réduire le coût ». Jamais le coût d'un seul
    /// repas ou d'un seul jour face à la part du budget qui reste, souvent nulle (« au-dessus du plafond de 0,00 € »).
    static func planBudgetWarnings(
        _ plan: WeeklyPlan, preferences: Preferences, macros: MacroTotals, portions: Double, in store: ModelContext
    ) -> [ValidationIssue] {
        var constraints = preferences.constraints(targets: macros)
        constraints.weeklyBudgetEur = periodBudget(preferences, plan: plan, in: store) / portions
        constraints.dayCount = plan.days.count
        let accepted = Set(PlanHacks.uses(planId: plan.id).filter { $0.value != .declined }.keys)
        let summary = weekSummary(
            of: plan.sortedDays.map(\.dto), owned: constraints.ownedSupplements,
            pantry: plan.pantry + PlanStore.carriedStock(for: plan, in: store), accepted: accepted
        )
        return AIOutputValidator.budgetWarnings(cost: summary.checkoutEur, constraints: constraints, stockEur: summary.keptEur)
    }
}
