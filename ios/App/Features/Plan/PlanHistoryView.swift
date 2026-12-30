import ShreddishCore
import SwiftData
import SwiftUI

/// Plannings précédents, consultables hors ligne (FR-013) : une carte par semaine, plats et chiffres clés.
struct PlanHistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \WeeklyPlan.createdAt, order: .reverse) var plans: [WeeklyPlan]
    @State private var pendingDeletion: WeeklyPlan?

    var body: some View {
        SubPage(
            "Historique", subtitle: plans.isEmpty ? nil : String(localized: "\(plans.count) semaines planifiées"), palette: Theme.plum, art: "bocal",
            spacing: 14
        ) {
            if plans.isEmpty {
                EmptyPlate(mood: .asleep, title: "Pas de planning", message: Text("Tes semaines passées apparaîtront ici.")) { EmptyView() }.padding(.top, 30)
            }
            LazyVStack(spacing: 14) {
                ForEach(plans) { plan in
                    NavigationLink { WeekPlanList(plan: plan) } label: { HistoryCard(plan: plan, today: model.today) }
                        .buttonStyle(PressableStyle())
                        .contextMenu {
                            Button("Supprimer ce planning", systemImage: "trash", role: .destructive) { pendingDeletion = plan }
                        }
                        .accessibilityAction(named: "Supprimer ce planning") { pendingDeletion = plan }
                        .accessibilityIdentifier("historyWeek")
                }
            }
            if !plans.isEmpty { NoteText("Appui long sur une semaine pour la supprimer.").frame(maxWidth: .infinity) }
        }
        .sheet(item: $pendingDeletion) { plan in
            ConfirmSheet(
                glyph: .food("panier"), title: Text("Supprimer ce planning ?"),
                message: Text("Repas, journal et courses supprimés. Irréversible."), confirm: "Supprimer", confirmKind: .danger
            ) {
                try? PlanStore.deletePlan(plan, in: context)
                Task { await model.notifications.reschedule() }
            }
        }
    }
}

/// Semaine : période, statut, plats principaux, kcal moyennes et repas mangés.
private struct HistoryCard: View {
    let plan: WeeklyPlan
    let today: LocalDay

    var body: some View {
        let days = plan.sortedDays
        let meals = days.flatMap(\.meals)
        let eaten = meals.filter { $0.status == .eaten }.count
        let average = days.isEmpty ? 0 : days.map(\.plannedTotals.kcal).reduce(0, +) / Double(days.count)
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                Text(Format.shortRange(plan))
                    .font(Theme.display(20, .bold, relativeTo: .headline))
                    .foregroundStyle(Theme.ink)
                Spacer(minLength: 8)
                if plan.isCurrent && plan.endDay >= today {
                    let isAhead = plan.startDay > today
                    Tag(isAhead ? "À venir" : "En cours", palette: isAhead ? Theme.plum : Theme.leaf)
                }
            }
            HStack(spacing: 0) {
                ForEach(Array(mainDishes(days).enumerated()), id: \.offset) { index, meal in
                    if index > 0 { Spacer(minLength: 2) }
                    FoodImage(meal.arts(1).first ?? "plat", size: 28)
                        .frame(width: 40, height: 40)
                        .background(meal.type.palette.soft, in: Circle())
                }
            }
            HStack {
                Text("\(Format.kcal(average)) par jour")
                Spacer(minLength: 8)
                Text(plan.prepSessions.isEmpty
                    ? String(localized: "\(eaten) sur \(meals.count) mangés") : String(localized: "\(eaten) sur \(meals.count) mangés · Batch"))
                    .multilineTextAlignment(.trailing)
            }
            .font(Theme.text(.footnote))
            .foregroundStyle(Theme.muted)
        }
        .marketCard()
        .accessibilityElement(children: .combine)
        .accessibilityHint(mainDishes(days).map(\.name).joined(separator: ", "))
    }

    /// Un plat principal par jour, déjeuners et dîners en alternance.
    private func mainDishes(_ days: [DayPlan]) -> [Meal] {
        days.enumerated().compactMap { index, day in
            let mains = day.sortedMeals.filter { $0.type == .lunch || $0.type == .dinner }
            return mains.isEmpty ? day.sortedMeals.first : mains[index % mains.count]
        }
    }
}
