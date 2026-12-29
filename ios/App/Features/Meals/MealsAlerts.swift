import ShreddishCore
import SwiftData
import SwiftUI

/// Message à regarder dans l'onglet Repas : dernière action, budget, cible ajustée, aliments bannis.
struct MealsAlert: Identifiable {
    enum Kind {
        case warning
        case budget(BudgetStanding, planID: UUID)
        case calibration
        case banned([Meal])
    }

    let kind: Kind
    let text: String

    var id: String {
        switch kind {
        case .warning: "warning"
        case .budget: "budget"
        case .calibration: "calibration"
        case .banned: "banned"
        }
    }

    /// Alertes d'un planning ; `nil` : jour sans planning (alertes générales seulement).
    @MainActor
    static func all(plan: WeeklyPlan?, preferences: Preferences?, members: [HouseholdMember], model: AppModel, context: ModelContext) -> [MealsAlert] {
        var alerts: [MealsAlert] = []
        let isCurrent = plan?.isCurrent != false
        if isCurrent, let warning = model.warningMessage, model.warningPlanID == nil || model.warningPlanID == plan?.id {
            alerts.append(MealsAlert(kind: .warning, text: warning))
        }
        // Budget : d'après les courses du foyer, jamais dans l'avertissement de la dernière action.
        if let plan, let notice = budget(plan, preferences: preferences, members: members, model: model, context: context) {
            alerts.append(notice)
        }
        if isCurrent {
            let banned = PlanStore.upcomingMeals(containingAnyOf: preferences?.excludedFoods ?? [], from: model.today, in: context)
            if !banned.isEmpty {
                let text = banned.count == 1
                    ? String(localized: "1 repas à venir contient un aliment banni.")
                    : String(localized: "\(banned.count) repas à venir contiennent un aliment banni.")
                alerts.append(MealsAlert(kind: .banned(banned), text: text))
            }
            // Ajustement auto des cibles (spec 002, US2) : vu à l'ouverture, pas seulement dans Suivi.
            if let message = model.calibrationMessage { alerts.append(MealsAlert(kind: .calibration, text: message)) }
        }
        return alerts
    }

    /// Budget, tant que les courses ne sont pas validées (planning en cours ou à venir), vu à chaque ouverture et pas
    /// seulement après une action (spec 027) : au-dessus du plafond, alerte avec « Réduire le coût » ; au-dessus du budget
    /// mais sous le plafond (ou au-delà par le seul stock), information neutre (2026-12-15). Montants du foyer, comme la
    /// carte des courses. Effaçable, par planning, jusqu'au changement de position.
    @MainActor
    private static func budget(
        _ plan: WeeklyPlan, preferences: Preferences?, members: [HouseholdMember], model: AppModel, context: ModelContext
    ) -> MealsAlert? {
        guard plan.endDay >= model.today, let preferences, !PlanStore.isShoppingValidated(plan, in: context) else { return nil }
        let summary = PlanStore.fullShoppingSummary(for: plan, in: context)
        let status = BudgetStatus(
            cost: summary.checkoutEur, preferences: preferences, days: plan.days.count,
            portions: Household.portions(members), stock: summary.keptEur
        )
        guard BudgetNotice.isShown(status.standing, planId: plan.id) else { return nil }
        let cost = Format.cost(summary.checkoutEur)
        let budget = Format.money(status.budget), ceiling = Format.money(status.ceiling)
        let text = switch status.standing {
        case .inBudget: ""
        case .overBudget:
            String(localized: "Courses estimées à \(cost), un peu au-dessus de ton budget de \(budget) (plafond \(ceiling)).")
        case .stockOverCeiling:
            String(localized: """
                Courses estimées à \(cost), dont \(Format.cost(summary.keptEur)) de réserve pour les semaines suivantes : \
                ce qui est mangé reste sous le plafond de \(ceiling).
                """)
        case .overCeiling:
            String(localized: "Courses estimées à \(cost), au-dessus du plafond de \(ceiling).")
        }
        return MealsAlert(kind: .budget(status.standing, planID: plan.id), text: text)
    }
}

/// Pastille d'alerte sous les jours : premier message, nombre des autres, « Voir ».
struct AlertPill: View {
    let alerts: [MealsAlert]
    let open: () -> Void

    var body: some View {
        if let first = alerts.first {
            Button(action: open) {
                HStack(spacing: 8) {
                    Ico(isInfo(first) ? "info" : "alert", size: 20)
                    Text(first.text)
                        .font(Theme.text(.subheadline, .semibold))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(alerts.count > 1 ? String(localized: "Voir les \(alerts.count)") : String(localized: "Voir"))
                        .font(Theme.text(.footnote, .bold))
                        .padding(.horizontal, 13)
                        .frame(minHeight: 32)
                        .background(isInfo(first) ? Theme.well : Theme.tomatoSoft, in: Capsule())
                        .fixedSize()
                }
                .foregroundStyle(isInfo(first) ? Theme.ink : Theme.tomatoInk)
                .padding(.leading, 14)
                .padding(.trailing, 8)
                .padding(.vertical, 7)
                .frame(minHeight: 48)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .buttonStyle(PressableStyle())
            .accessibilityIdentifier("openAlerts")
        }
    }

    private func isInfo(_ alert: MealsAlert) -> Bool {
        switch alert.kind {
        case .warning, .banned: false
        case .budget(let standing, _): !standing.isAlert
        case .calibration: true
        }
    }
}

/// Bandeau hors ligne : ce qui reste utilisable.
struct OfflinePill: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.network.isOnline {
            HStack(spacing: 8) {
                Ico("wifi", size: 20)
                Text("Hors ligne : planning, journal et courses restent disponibles")
                    .font(Theme.text(.footnote, .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(Theme.paper)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 48)
            .background(Theme.ink, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("offlineBanner")
        }
    }
}

/// « À regarder » : chaque message, son action, sa croix.
struct AlertsSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var profiles: [Profile]
    @Query private var allPreferences: [Preferences]
    @Query private var members: [HouseholdMember]
    let plan: WeeklyPlan?
    /// Bandeau du budget effacé : liste recalculée (réglage de l'appareil, non observé).
    @State private var revision = 0

    var body: some View {
        let _ = revision
        let alerts = MealsAlert.all(plan: plan, preferences: allPreferences.first, members: members, model: model, context: context)
        MarketSheet("À regarder") {
            if alerts.isEmpty { NoteText("Rien à signaler.") }
            ForEach(alerts) { card($0) }
        }
        .onChange(of: alerts.isEmpty) { _, empty in if empty { dismiss() } }
    }

    @ViewBuilder private func card(_ alert: MealsAlert) -> some View {
        switch alert.kind {
        case .warning:
            NoticeCard(palette: Theme.action, icon: "alert", message: alert.text) { model.warningMessage = nil }
                .accessibilityIdentifier("warningAlert")
        case .budget(let standing, let id):
            if standing.isAlert {
                NoticeCard(palette: Theme.action, art: "ticket", message: alert.text, dismiss: { hide(standing, id) }) {
                    Button(action: reduceCost) { IconText("Réduire le coût", icon: "swap") }
                        .buttonStyle(.market)
                        .disabled(model.isBusy)
                        .accessibilityIdentifier("reduceCost")
                }
            } else {
                NoticeCard(palette: Theme.fat, art: "ticket", message: alert.text, dismiss: { hide(standing, id) })
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("budgetInfoBanner")
            }
        case .calibration:
            NoticeCard(palette: Theme.leaf, art: "balance", message: alert.text) { model.calibrationMessage = nil }
                .accessibilityIdentifier("calibrationAlert")
        case .banned(let meals):
            NoticeCard(palette: Theme.budget, icon: "ban", message: alert.text) {
                Button(MealReplacement.label(count: meals.count)) {
                    dismiss()
                    MealReplacement.runAll(
                        meals: meals, profile: profiles.first, preferences: allPreferences.first, model: model, context: context
                    )
                }
                .buttonStyle(.market(.tinted(Theme.budget)))
                .disabled(model.isBusy)
                .accessibilityIdentifier("replaceBannedMeals")
            }
        }
    }

    private func hide(_ standing: BudgetStanding, _ planID: UUID) {
        BudgetNotice.dismiss(standing, planId: planID)
        withAnimation(Motion.snappy) { revision += 1 }
    }

    /// Repas les plus chers remplacés par moins cher (spec 027), sur proposition après une génération trop chère.
    private func reduceCost() {
        guard let plan, let profile = profiles.first, let preferences = allPreferences.first else { return }
        dismiss()
        let generator = model.generator
        let context = context
        Task {
            let message = String(localized: "Courses allégées en préparation…")
            await model.run(message, recipesIn: context, queued: .reduceCost(planID: plan.id)) { () async throws(AIError) -> [ValidationIssue] in
                try await generator.reduceCost(of: plan, profile: profile, preferences: preferences, in: context)
            }
        }
    }
}
