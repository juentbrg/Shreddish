import Foundation
import Testing
@testable import ShreddishCore

/// Reprise, « Réduire le coût » et messages d'erreur (QA du 2026-12-08).
struct GenerationSafetyTests {
    /// Mercredi, « aujourd'hui → dimanche » mis en file ; reprise jeudi : jeudi → dimanche, jamais le lundi suivant.
    @Test func replayedWeekNeverGoesPastItsOriginalEnd() throws {
        let wednesday = LocalDay(year: 2026, month: 12, day: 9)
        let thursday = wednesday.adding(days: 1)
        let period = try #require(PendingAIAction.replayPeriod(startDayKey: wednesday.key, dayCount: 5, today: thursday))
        #expect(period.start == thursday)
        #expect(period.dayCount == 4)
        #expect(period.start.adding(days: period.dayCount - 1) == wednesday.adding(days: 4))
        // Reprise le jour même ou avant : période d'origine.
        let same = try #require(PendingAIAction.replayPeriod(startDayKey: wednesday.key, dayCount: 5, today: wednesday))
        #expect(same.start == wednesday && same.dayCount == 5)
        // Période passée : abandonnée.
        #expect(PendingAIAction.replayPeriod(startDayKey: wednesday.key, dayCount: 5, today: wednesday.adding(days: 5)) == nil)
    }

    @Test func pendingActionsNameTheirPlan() {
        let plan = UUID()
        #expect(PendingAIAction.reduceCost(planID: plan).planID == plan)
        #expect(PendingAIAction.regenerateDay(planID: plan, dayKey: 1, pantry: []).planID == plan)
        #expect(PendingAIAction.generateWeek(startDayKey: 1, dayCount: 7, pantry: [], recipeNames: []).planID == nil)
    }

    /// « Réduire le coût » : jours passés et repas déjà cochés jamais remplacés.
    @Test func onlyPlannedMealsFromTodayAreReplaceable() {
        let today = LocalDay(year: 2026, month: 12, day: 9)
        #expect(BudgetReduction.isReplaceable(status: .planned, day: today, today: today))
        #expect(BudgetReduction.isReplaceable(status: .planned, day: today.adding(days: 2), today: today))
        #expect(!BudgetReduction.isReplaceable(status: .planned, day: today.adding(days: -1), today: today))
        #expect(!BudgetReduction.isReplaceable(status: .eaten, day: today, today: today))
        #expect(!BudgetReduction.isReplaceable(status: .skipped, day: today.adding(days: 1), today: today))
    }

    /// Aucun détail technique à l'écran : statut, message brut, nom du fournisseur.
    @Test func errorMessagesHideTechnicalDetails() {
        let errors: [AIError] = [
            .unexpected("HTTP 404"), .unexpected("Réponse du serveur illisible"), .server(status: 502), .timeout,
            .serviceUnavailable, .quotaExceeded(),
        ]
        for error in errors {
            let message = error.userMessage
            for word in ["HTTP", "404", "502", "OpenAI", "serveur", "JSON", "clé"] {
                #expect(!message.contains(word), "\(error) : \(message)")
            }
        }
    }

    @Test func quotaMessageGivesTheResetTime() {
        let reset = Date(timeIntervalSince1970: 1_800_000_000)
        let message = AIError.quotaExceeded(resetsAt: reset).userMessage
        #expect(message.contains(reset.formatted(date: .omitted, time: .shortened)))
        #expect(AIError.quotaExceeded().userMessage != message)
    }
}
