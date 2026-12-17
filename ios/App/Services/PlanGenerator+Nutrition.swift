import Foundation
import ShreddishCore

/// Spec 010 : macros Ciqual, portions ajustées, régénération ciblée des jours hors cible.
extension PlanGenerator {
    /// Rapprochement Ciqual, macros recalculées et portions ajustées jour par jour.
    func finish(_ days: [DayPlanDTO], ctx: Context) async -> (days: [DayPlanDTO], unverified: Int) {
        await answerFoodQuestions(for: days.flatMap(\.meals), ctx: ctx)
        var unverified = 0
        let finished = days.map { day in
            let meals = day.meals.map { meal in
                let (resolved, verified) = resolvedWithParts(meal, resolver: ctx.resolver)
                if !verified { unverified += 1 }
                return resolved
            }
            // Étapes éventuelles de l'IA écrites pour d'autres quantités : la recette est rédigée ensuite.
            let adjusted = PortionAdjuster.adjust(meals, to: ctx.targets.macros, resolver: ctx.resolver, oil: ctx.oil)
            return DayPlanDTO(dayOffset: day.dayOffset, meals: adjusted.map { meal in
                // Achats malins appliqués (FR-2718) : le produit acheté, à son prix.
                var meal = BudgetHack.applied(to: meal, hacks: ctx.hacks)
                meal.steps = []
                return meal
            })
        }
        return (finished, unverified)
    }

    /// Macros Ciqual, avocat, banane… ramenés à la demi-pièce (macros recalculées).
    func resolvedWithParts(_ meal: MealDTO, resolver: NutritionResolver) -> (meal: MealDTO, verified: Bool) {
        let first = resolver.resolve(meal)
        let snapped = WholeProduce.snap(first.meal)
        guard snapped.ingredients != first.meal.ingredients else { return first }
        return resolver.resolve(snapped, keepCodes: true)
    }

    /// Un seul appel groupé pour les ingrédients ambigus ; en cas d'échec, macros de l'IA conservées.
    func answerFoodQuestions(for meals: [MealDTO], ctx: Context) async {
        let questions = ctx.resolver.questions(for: meals)
        guard !questions.isEmpty else { return }
        do {
            let data = try await client.generate(
                kind: .foodMatch, instructions: PromptBuilder.foodMatchInstructions(),
                input: PromptBuilder.foodMatchInput(questions), model: ctx.model, access: ctx.access
            )
            ctx.resolver.record(try AIResponseDecoder.decodeFoodChoices(data), for: questions)
        } catch {
            // Rapprochements ambigus non résolus : ces repas gardent les macros de l'IA.
        }
    }

    /// Jours hors cible après ajustement : une régénération du jour avec retour précis. Déjeuners et dîners trop
    /// répétés sur un jour dans la cible : seul le repas en cause est remplacé (un appel court). Gardés s'ils
    /// corrigent sans dégrader l'autre critère.
    func retryOffTargetDays(_ days: [DayPlanDTO], ctx: Context) async -> [DayPlanDTO] {
        let targets = ctx.targets.macros
        let variety = ctx.preferences.variety
        let guide = PromptBuilder.guide(targets: targets, preferences: ctx.preferences)
        // Jours avec une recette sauvegardée gardés : la régénération la perdrait.
        let recipeNames = Set(ctx.recipes.map(\.name))
        // Jours avec un repas de session gardés aussi (spec 025, FR-2504).
        let eligible = days.filter { day in
            !day.meals.contains { recipeNames.contains($0.name) } && !BatchPlan.hasBatchMeal(day)
        }
        let offTarget = Set(eligible.filter { Totals.needsRegeneration(Totals.planned($0.meals), targets: targets) }.map(\.dayOffset))
        let eligibleOffsets = Set(eligible.map(\.dayOffset))
        let allRepeats = VarietyCheck.repeatedMeals(days, variety: variety)
        let repeatedMeals = allRepeats.filter {
            !offTarget.contains($0.dayOffset) && eligibleOffsets.contains($0.dayOffset)
        }
        guard !offTarget.isEmpty || !repeatedMeals.isEmpty else { return days }
        let dayLimit = ctx.constraints.budgetCeilingEur / Double(ctx.constraints.dayCount)
        let allNames = days.flatMap(\.meals).map(\.name)
        var dayDrafts: [DayPlanDTO] = []
        var mealDrafts: [(VarietyCheck.Repeat, MealDTO)] = []
        await withTaskGroup(of: Candidate.self) { group in
            for day in eligible where offTarget.contains(day.dayOffset) {
                let avoid = days.filter { $0.dayOffset != day.dayOffset }.flatMap(\.meals).map(\.name)
                var feedback = allRepeats.filter { $0.dayOffset == day.dayOffset }
                    .map { PromptBuilder.varietyFeedback($0, days: days, variety: variety, guide: guide) }
                let starch = PortionAdjuster.hasElasticStarch(day.meals, resolver: ctx.resolver) // Spec 033.
                let totals = Totals.planned(day.meals)
                feedback.append(PromptBuilder.offTargetFeedback(totals: totals, targets: targets, elasticStarch: starch))
                // Spec 033 (2026-12-16) : protéines en trop expliquées, variété de la période rappelée.
                let load = ProteinLoad.of(day.meals, resolver: ctx.resolver)
                feedback += [PromptBuilder.proteinExcessFeedback(load, totals: totals, targets: targets),
                             PromptBuilder.dayVarietyFeedback(days, dayOffset: day.dayOffset, variety: variety)].compactMap(\.self)
                let correction = feedback.joined(separator: " ")
                group.addTask {
                    guard let result = try? await self.requestDay(
                        ctx, offset: day.dayOffset, avoid: avoid, costLimit: dayLimit, correction: correction
                    ), let draft = result.sanitized else { return .none }
                    return .day(draft)
                }
            }
            for duplicate in repeatedMeals {
                guard let day = days.first(where: { $0.dayOffset == duplicate.dayOffset }) else { continue }
                let limit = max(day.meals[duplicate.index].costEur, dayLimit / Double(day.meals.count))
                let feedback = PromptBuilder.varietyFeedback(duplicate, days: days, variety: variety, guide: guide)
                group.addTask {
                    guard let meal = await self.mealDraft(
                        at: duplicate.index, in: day, limit: limit, feedback: feedback, avoid: allNames, ctx: ctx
                    ) else { return .none }
                    return .meal(duplicate, meal)
                }
            }
            for await candidate in group {
                switch candidate {
                case let .day(day): dayDrafts.append(day)
                case let .meal(duplicate, meal): mealDrafts.append((duplicate, meal))
                case .none: break
                }
            }
        }
        // Un seul appel pour les ingrédients ambigus de toutes les reprises.
        await answerFoodQuestions(for: dayDrafts.flatMap(\.meals) + mealDrafts.map(\.1), ctx: ctx)
        var dayCandidates: [Int: DayPlanDTO] = [:]
        for draft in dayDrafts {
            if let day = await finish([draft], ctx: ctx).days.first { dayCandidates[day.dayOffset] = day }
        }
        let mealCandidates = mealDrafts.compactMap { duplicate, draft -> (VarietyCheck.Repeat, MealDTO)? in
            guard let day = days.first(where: { $0.dayOffset == duplicate.dayOffset }) else { return nil }
            return (duplicate, finishMeal(draft, at: duplicate.index, in: day, ctx: ctx))
        }
        var result = days
        func accept(_ trial: [DayPlanDTO], at index: Int, day: Bool = false) {
            let before = Totals.targetDistance(Totals.planned(result[index].meals), targets: targets)
            let after = Totals.targetDistance(Totals.planned(trial[index].meals), targets: targets)
            let repeatsBefore = VarietyCheck.repeatedMeals(result, variety: variety).count
            let repeatsAfter = VarietyCheck.repeatedMeals(trial, variety: variety).count
            // Santé, puis prix, puis variété (FR-2720) : poisson en conserve en trop retiré quel que soit le prix ; une
            // reprise de variété ne fait ni passer ni monter le ticket au-dessus du plafond.
            let healthAfter = VarietyCheck.healthRepeats(trial, variety: variety)
            let healthBefore = VarietyCheck.healthRepeats(result, variety: variety)
            let fixesHealth = healthAfter < healthBefore
            let costAfter = Self.weekCost(of: trial, ctx: ctx)
            let affordable = fixesHealth
                || costAfter <= max(ctx.constraints.budgetCeilingEur, Self.weekCost(of: result, ctx: ctx) + 0.01)
            let fixesVariety = repeatsAfter < repeatsBefore && after <= before + 0.15 && affordable
            let fixesTargets = after < before && repeatsAfter <= repeatsBefore
            // Jour régénéré revenu dans la cible (spec 033, 2026-12-16) : nutrition avant variété, une répétition de
            // plus tolérée, jamais de santé (poisson en conserve).
            let rescuesDay = day && after < before && repeatsAfter <= repeatsBefore + 1 && healthAfter <= healthBefore
                && Totals.needsRegeneration(Totals.planned(result[index].meals), targets: targets)
                && !Totals.needsRegeneration(Totals.planned(trial[index].meals), targets: targets)
            if fixesVariety || fixesTargets || rescuesDay { result = trial }
        }
        for (offset, candidate) in dayCandidates.sorted(by: { $0.key < $1.key }) {
            guard let index = result.firstIndex(where: { $0.dayOffset == offset }) else { continue }
            var trial = result
            trial[index] = candidate
            accept(trial, at: index, day: true)
        }
        for (duplicate, meal) in mealCandidates.sorted(by: { ($0.0.dayOffset, $0.0.index) < ($1.0.dayOffset, $1.0.index) }) {
            guard let index = result.firstIndex(where: { $0.dayOffset == duplicate.dayOffset }) else { continue }
            var trial = result
            trial[index].meals[duplicate.index] = meal
            accept(trial, at: index)
        }
        return result
    }

    /// Résultat d'une reprise : jour régénéré ou repas remplacé.
    private enum Candidate: Sendable {
        case day(DayPlanDTO)
        case meal(VarietyCheck.Repeat, MealDTO)
        case none
    }

    /// Huile de cuisson, sauf si l'huile ou le colza est exclu.
    static func allowedOil(_ constraints: GenerationConstraints) -> IngredientDTO? {
        let probe = MealDTO(
            type: .lunch, name: "", ingredients: [PortionAdjuster.cookingOil], steps: [], prepMinutes: 0, costEur: 0,
            kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, prepSessionRef: nil
        )
        let excluded = AIOutputValidator.excludedFood(in: probe, excluded: constraints.excludedFoods)
            ?? AllergyGuard.conflict(in: probe, allergies: constraints.allergies)?.food
        return excluded == nil ? PortionAdjuster.cookingOil : nil
    }

    /// Avertissements après recalcul : écarts et budget sur les valeurs finales, plus les repas non vérifiés.
    static func finalWarnings(
        _ warnings: [ValidationIssue], days: [DayPlanDTO], constraints: GenerationConstraints, unverified: Int,
        weekCost: Double? = nil, stockEur: Double = 0
    ) -> [ValidationIssue] {
        let includeBudget = weekCost != nil
        var result = warnings.filter { !$0.isRecomputed && (!includeBudget || !$0.isBudget) }
        result += AIOutputValidator.offTargetWarnings(days: days, targets: constraints.targets)
        if includeBudget {
            result += AIOutputValidator.budgetWarnings(cost: weekCost ?? 0, constraints: constraints, stockEur: stockEur)
        }
        if unverified > 0 { result.append(.unverifiedMeals(count: unverified)) }
        // Couche Ciqual : visible seulement une fois les aliments reliés, après la validation de la réponse.
        let flagged = days.flatMap(\.meals).filter { AllergyGuard.conflict(in: $0, allergies: constraints.allergies) != nil }
        if !flagged.isEmpty { result.append(.allergyFlagged(count: flagged.count)) }
        return result
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
