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
            // Fin d'origine gardée : reprise jeudi d'un « mercredi → dimanche », jeudi → dimanche, jamais le lundi
            // suivant (déjà planifié peut-être).
            guard let period = PendingAIAction.replayPeriod(startDayKey: startKey, dayCount: dayCount, today: today),
                  // Déjà planifiée depuis la demande : rien à refaire. Planning plus ancien : c'est lui qu'elle remplaçait.
                  !PlanStore.activePlans(in: context).contains(where: {
                      $0.startDay == period.start && $0.createdAt > request.queuedAt
                  }) else { return .done }
            let recipes = ((try? context.fetch(FetchDescriptor<SavedRecipe>())) ?? []).filter { recipeNames.contains($0.name) }
            return await run(request.message, recipesIn: context, queued: request.action) { () async throws(AIError) -> [ValidationIssue] in
                let warnings = try await generator.generateWeek(
                    profile: profile, preferences: preferences, startDay: period.start, dayCount: period.dayCount,
                    pantry: pantry, recipes: recipes.map(\.dto), in: context
                )
                self.warningPlanID = PlanStore.activePlans(in: context).first { $0.startDay == period.start }?.id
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
                  let meal = day.meals.first(where: { $0.order == order && $0.name == name && $0.status == .planned }) else { return .done }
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
