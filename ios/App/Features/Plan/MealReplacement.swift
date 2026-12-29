import ShreddishCore
import SwiftData
import SwiftUI

/// Remplacement d'un repas, partagé entre la journée et le détail du repas.
@MainActor
enum MealReplacement {
    /// `showResult` : remplacement demandé depuis la fiche du repas, la fiche du nouveau repas s'ouvre ensuite.
    static func run(
        meal: Meal, profile: Profile?, preferences: Preferences?, cravings: [Craving] = [], showResult: Bool = false,
        model: AppModel, context: ModelContext
    ) {
        guard let profile, let preferences, let day = meal.day else { return }
        let generator = model.generator
        let order = meal.order
        var previous = ReplacedMeal(
            dayID: day.persistentModelID, previous: meal.dto, status: meal.status, eatenFraction: meal.eatenFraction,
            statusChangedAt: meal.statusChangedAt
        )
        let queued = day.plan.map {
            PendingAIAction.replaceMeal(
                planID: $0.id, dayKey: day.dayKey, order: order, name: meal.name, cravings: cravings.isEmpty ? nil : cravings
            )
        }
        Task {
            var replaced = false
            let message = String(localized: "Recherche d'une alternative…")
            await model.run(message, recipesIn: context, queued: queued) { () async throws(AIError) -> [ValidationIssue] in
                let warnings = try await generator.replaceMeal(
                    meal, profile: profile, preferences: preferences, cravings: cravings, in: context
                )
                replaced = true
                return warnings
            }
            guard replaced else { return }
            // Nouveau repas au même rang, juste après le remplacement.
            previous.replacementID = day.meals.first { $0.order == order }?.persistentModelID
            model.undoableReplacement = previous
            if showResult { open(MealRef(dayKey: day.dayKey, order: order), model: model) }
        }
    }

    /// Recette sauvegardée à la place du repas (« Une envie particulière ? »), sans IA ; annulable comme un remplacement.
    static func use(
        _ recipe: SavedRecipe, for meal: Meal, profile: Profile?, preferences: Preferences?, showResult: Bool = false,
        model: AppModel, context: ModelContext
    ) {
        guard let profile, let preferences, !meal.isDeleted, let day = meal.day, !model.isBusy else { return }
        let order = meal.order
        var previous = ReplacedMeal(
            dayID: day.persistentModelID, previous: meal.dto, status: meal.status, eatenFraction: meal.eatenFraction,
            statusChangedAt: meal.statusChangedAt
        )
        do {
            let warnings = try model.generator.placeRecipe(
                recipe.dto, replacing: meal, profile: profile, preferences: preferences, in: context
            )
            model.warningMessage = AppModel.describe(warnings)
            previous.replacementID = day.meals.first { $0.order == order }?.persistentModelID
            model.undoableReplacement = previous
            if showResult { open(MealRef(dayKey: day.dayKey, order: order), model: model) }
            // Étapes à réécrire si les quantités ont trop changé (au retour du réseau sinon).
            model.recipes.fillMissing(in: context)
        } catch {
            model.errorMessage = error.userMessage
        }
    }

    /// Fiche du nouveau repas. Appelé une fois la fiche remplacée refermée (`MealDetailView.onDisappear`) : jamais
    /// deux fiches en même temps.
    private static func open(_ ref: MealRef, model: AppModel) {
        model.deepLink = .meal(ref)
    }

    /// Remet le repas d'avant le dernier remplacement, recette et statut compris.
    static func undo(model: AppModel, context: ModelContext) {
        guard let replaced = model.undoableReplacement else { return }
        model.undoableReplacement = nil
        guard let day = context.model(for: replaced.dayID) as? DayPlan,
              let current = day.meals.first(where: { $0.persistentModelID == replaced.replacementID }),
              let restored = try? PlanStore.replaceMeal(current, with: replaced.previous, in: context) else { return }
        restored.status = replaced.status
        restored.eatenFraction = replaced.eatenFraction
        restored.statusChangedAt = replaced.statusChangedAt
        try? context.save()
    }

    /// « Remplacer ce repas » ou « Remplacer les 3 repas ».
    static func label(count: Int) -> String {
        count == 1 ? String(localized: "Remplacer ce repas") : String(localized: "Remplacer les \(count) repas")
    }

    /// Remplace un à un les repas qui contiennent un aliment banni.
    static func runAll(meals: [Meal], profile: Profile?, preferences: Preferences?, model: AppModel, context: ModelContext) {
        guard let profile, let preferences, !meals.isEmpty else { return }
        let generator = model.generator
        let total = meals.count
        Task {
            await model.run(String(localized: "Remplacement de \(total) repas…")) { () async throws(AIError) -> [ValidationIssue] in
                var warnings: [ValidationIssue] = []
                for (index, meal) in meals.enumerated() where !meal.isDeleted && meal.day != nil {
                    model.busyMessage = String(localized: "Remplacement du repas \(index + 1) sur \(total)…")
                    warnings += try await generator.replaceMeal(meal, profile: profile, preferences: preferences, in: context)
                }
                return warnings
            }
        }
    }
}

/// « Réduire le coût » : repas les plus chers remplacés par moins cher (spec 027), sur proposition.
@MainActor
enum CostReduction {
    static func run(_ plan: WeeklyPlan, profile: Profile?, preferences: Preferences?, model: AppModel, context: ModelContext) {
        guard let profile, let preferences else { return }
        let generator = model.generator
        Task {
            let message = String(localized: "Courses allégées en préparation…")
            await model.run(message, recipesIn: context, queued: .reduceCost(planID: plan.id)) { () async throws(AIError) -> [ValidationIssue] in
                try await generator.reduceCost(of: plan, profile: profile, preferences: preferences, in: context)
            }
        }
    }
}
