import Foundation
import ShreddishCore
import SwiftData

/// Relance d'une action IA mise en attente hors ligne (spec 017, FR-1702) : cibles retrouvées par identifiant,
/// préférences et allergies du moment ; action abandonnée si sa cible a disparu ou est passée.
extension AppModel {
    /// Cible disparue ou passée : `.done` (abandonnée, retirée de la file).
    func replay(_ request: PendingAIRequest, in context: ModelContext) async -> RunOutcome {
        guard let profile = try? context.fetch(FetchDescriptor<Profile>()).first,
              let preferences = try? context.fetch(FetchDescriptor<Preferences>()).first else { return .done }
        let generator = generator
        let today = clock.today
        switch request.action {
        case let .generateWeek(startKey, dayCount, pantry, recipeNames):
            let start = LocalDay(key: startKey)
            guard start.adding(days: dayCount) > today,
                  !PlanStore.activePlans(in: context).contains(where: { $0.startDay == max(start, today) }) else { return .done }
            let recipes = ((try? context.fetch(FetchDescriptor<SavedRecipe>())) ?? []).filter { recipeNames.contains($0.name) }
            return await run(request.message, recipesIn: context, queued: request.action) { () async throws(AIError) -> [ValidationIssue] in
                let warnings = try await generator.generateWeek(
                    profile: profile, preferences: preferences, startDay: start, dayCount: dayCount, pantry: pantry,
                    recipes: recipes.map(\.dto), in: context
                )
                for recipe in recipes { recipe.isQueued = false }
                try? context.save()
                return warnings
            }
        case let .regenerateDay(planID, dayKey, pantry):
            guard let day = Self.day(planID: planID, dayKey: dayKey, in: context), day.day >= today else { return .done }
            return await run(request.message, recipesIn: context, queued: request.action) { () async throws(AIError) -> [ValidationIssue] in
                try await generator.regenerateDay(day, profile: profile, preferences: preferences, pantry: pantry, in: context)
            }
        case let .replaceMeal(planID, dayKey, order, name, cravings):
            guard let day = Self.day(planID: planID, dayKey: dayKey, in: context), day.day >= today,
                  let meal = day.meals.first(where: { $0.order == order && $0.name == name }) else { return .done }
            return await run(request.message, recipesIn: context, queued: request.action) { () async throws(AIError) -> [ValidationIssue] in
                try await generator.replaceMeal(meal, profile: profile, preferences: preferences, cravings: cravings ?? [], in: context)
            }
        case let .reduceCost(planID):
            guard let plan = Self.plan(planID, in: context), plan.endDay >= today else { return .done }
            return await run(request.message, recipesIn: context, queued: request.action) { () async throws(AIError) -> [ValidationIssue] in
                try await generator.reduceCost(of: plan, profile: profile, preferences: preferences, in: context)
            }
        }
    }

    private static func plan(_ id: UUID, in context: ModelContext) -> WeeklyPlan? {
        let descriptor = FetchDescriptor<WeeklyPlan>(predicate: #Predicate { $0.id == id })
        return (try? context.fetch(descriptor))?.first { !$0.isDeleted }
    }

    private static func day(planID: UUID, dayKey: Int, in context: ModelContext) -> DayPlan? {
        plan(planID, in: context)?.days.first { $0.dayKey == dayKey }
    }
}
