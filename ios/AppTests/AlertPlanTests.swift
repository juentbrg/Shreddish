import Foundation
import ShreddishCore
import Testing
@testable import Shreddish

/// Fin d'une génération : la semaine générée est montrée dès qu'une alerte la concerne, sinon rien ne bouge.
@MainActor
struct AlertPlanTests {
    private func run(_ warnings: [ValidationIssue]) async -> (AppModel, UUID) {
        AIConsent.grant()
        let model = AppModel(clock: SystemClock(), keyStore: InMemoryKeyStore(key: "sk"), transport: UITestAITransport(), isUITest: true)
        model.pendingQueue.removeAll()
        let planID = UUID()
        await model.run("Courses allégées en préparation…", queued: .reduceCost(planID: planID)) { () async throws(AIError) -> [ValidationIssue] in
            warnings
        }
        return (model, planID)
    }

    @Test func budgetAlertShowsTheGeneratedWeek() async {
        let (model, planID) = await run([.weekOverBudget(costEur: 80, ceilingEur: 60)])
        #expect(model.alertPlanID == planID)
    }

    /// Courses au-dessus du budget mais sous le plafond (après « Réduire le coût ») : information du planning, jamais
    /// dans l'avertissement rouge de l'action ni une alerte (2026-12-15).
    @Test func withinToleranceIsNotAnAlert() async {
        let (model, _) = await run([.weekOverBudgetWithinTolerance(costEur: 62, budgetEur: 60)])
        #expect(model.alertPlanID == nil)
        #expect(model.warningMessage == nil)
        // Au-dessus du plafond : alerte (planning montré), texte dans le bandeau du planning, pas dans l'avertissement.
        let (over, planID) = await run([.weekOverBudget(costEur: 80, ceilingEur: 66), .dayOffTarget(dayOffset: 1, deviation: 0.2)])
        #expect(over.alertPlanID == planID)
        #expect(over.warningMessage?.contains("plafond") == false)
    }

    @Test func allergenAndOffTargetAlertsShowTheGeneratedWeek() async {
        #expect(await run([.allergyFlagged(count: 1)]).0.alertPlanID != nil)
        #expect(await run([.dayOffTarget(dayOffset: 2, deviation: 0.15)]).0.alertPlanID != nil)
    }

    /// Sans alerte : la semaine affichée ne change pas.
    @Test func noAlertKeepsTheShownWeek() async {
        let (model, _) = await run([])
        #expect(model.alertPlanID == nil)
        #expect(model.warningMessage == nil)
        // Correction silencieuse (non affichée) : pas une alerte non plus.
        #expect(AppModel.alertPlanID(for: [.kcalRecomputed(meal: "Riz")], planID: UUID()) == nil)
    }
}
