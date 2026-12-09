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
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(Array(plans.enumerated()), id: \.element.id) { index, plan in
                    NavigationLink {
                        WeekPlanList(plan: plan)
                            .navigationTitle(plan.isCurrent ? String(localized: "Semaine en cours") : String(localized: "Ancienne semaine"))
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        HistoryCard(plan: plan, today: model.today)
                    }
                    .buttonStyle(PressableStyle())
                    .contextMenu {
                        Button("Supprimer ce planning", systemImage: "trash", role: .destructive) { pendingDeletion = plan }
                    }
                    .confirmationDialog(
                        String(localized: "Supprimer ce planning ?"),
                        isPresented: Binding(get: { pendingDeletion === plan }, set: { if !$0 { pendingDeletion = nil } }),
                        titleVisibility: .visible
                    ) {
                        Button("Supprimer", role: .destructive) {
                            try? PlanStore.deletePlan(plan, in: context)
                            pendingDeletion = nil
                            Task { await model.notifications.reschedule() }
                        }
                    } message: {
                        Text("Repas, journal et courses supprimés. Irréversible.")
                    }
                    .cascadeIn(min(index, 6))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: Theme.readableWidth)
            .frame(maxWidth: .infinity)
        }
        .overlay {
            if plans.isEmpty {
                EmptyState(
                    title: "Pas de planning", systemImage: "clock",
                    message: String(localized: "Tes semaines passées apparaîtront ici.")
                )
            }
        }
        .paperBackground()
        .navigationTitle("Historique")
    }
}

/// Semaine : période, statut, plats principaux, kcal moyennes et repas cochés.
private struct HistoryCard: View {
    let plan: WeeklyPlan
    let today: LocalDay

    var body: some View {
        let days = plan.sortedDays
        let meals = days.flatMap(\.meals)
        let eaten = meals.filter { $0.status == .eaten }.count
        let average = days.isEmpty ? 0 : days.map(\.plannedTotals.kcal).reduce(0, +) / Double(days.count)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(Format.range(plan, calendar: .current))
                    .font(Theme.display(18, .bold, relativeTo: .headline))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if plan.isCurrent && plan.endDay >= today {
                    Text(plan.startDay > today ? "À venir" : "En cours")
                        .font(Theme.text(.caption, .bold))
                        .foregroundStyle(Theme.success)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Theme.successSoft, in: Capsule())
                }
            }
            HStack(spacing: -8) {
                ForEach(Array(uniqueTypes(meals).enumerated()), id: \.offset) { _, type in
                    MealTile(type: type, size: 30)
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Theme.card, lineWidth: 2))
                }
            }
            Text(mainDishes(days))
                .font(Theme.text(.footnote))
                .foregroundStyle(Theme.muted)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            HStack(spacing: 14) {
                Label(Format.kcal(average), systemImage: "flame.fill")
                Label("\(eaten)/\(meals.count)", systemImage: "checkmark.circle.fill")
                if !plan.prepSessions.isEmpty {
                    Label("Batch", systemImage: "frying.pan.fill")
                }
            }
            .font(Theme.text(.caption, .semibold))
            .foregroundStyle(Theme.ink)
        }
        .card(padding: 16, radius: 22)
        .accessibilityElement(children: .combine)
    }

    private func uniqueTypes(_ meals: [Meal]) -> [MealType] {
        MealType.allCases.filter { type in meals.contains { $0.type == type } }
    }

    private func mainDishes(_ days: [DayPlan]) -> String {
        let names = days.flatMap { $0.sortedMeals.filter { $0.type == .lunch || $0.type == .dinner } }.map(\.name)
        var seen: Set<String> = []
        return names.filter { seen.insert($0).inserted }.prefix(4).joined(separator: " · ")
    }
}
