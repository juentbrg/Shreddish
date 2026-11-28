import ShreddishCore
import SwiftData
import SwiftUI

/// Plannings précédents, consultables hors ligne (FR-013).
struct PlanHistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \WeeklyPlan.createdAt, order: .reverse) var plans: [WeeklyPlan]
    @State private var pendingDeletion: WeeklyPlan?

    var body: some View {
        List {
            ForEach(plans) { plan in
                NavigationLink {
                    WeekPlanList(plan: plan)
                        .themedList()
                        .navigationTitle(plan.isCurrent ? String(localized: "Semaine en cours") : String(localized: "Ancienne semaine"))
                } label: {
                    VStack(alignment: .leading) {
                        Text(Format.range(plan, calendar: model.clock.calendar))
                        if plan.isCurrent {
                            Text("En cours").font(Theme.text(.caption)).foregroundStyle(Theme.success)
                        }
                    }
                }
                .swipeActions {
                    Button("Supprimer", systemImage: "trash", role: .destructive) { pendingDeletion = plan }
                }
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
            }
        }
        .overlay {
            if plans.isEmpty {
                ContentUnavailableView("Aucun planning", systemImage: "clock")
            }
        }
        .themedList()
        .navigationTitle("Historique")
    }
}
