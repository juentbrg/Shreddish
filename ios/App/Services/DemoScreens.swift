#if DEBUG
import ShreddishCore
import SwiftData
import SwiftUI

/// Écran ouvert directement en démo (`-uitest-show eau`) : captures d'écran page par page (spec 035).
struct DemoScreens: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @State private var name: String?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: shown("sheet")) { sheet(name ?? "") }
            .fullScreenCover(isPresented: shown("page")) { NavigationStack { page(name ?? "") } }
            .task {
                guard ProcessInfo.processInfo.arguments.contains("-uitest-demo") else { return }
                try? await Task.sleep(for: .milliseconds(900))
                name = DemoData.argument("-uitest-show")
                guard let count = DemoData.argument("-uitest-eat").flatMap(Int.init), let day = today else { return }
                for meal in day.sortedMeals.prefix(count) {
                    try? await Task.sleep(for: .milliseconds(700))
                    meal.setStatus(.eaten, at: model.clock.now)
                }
            }
    }

    private func shown(_ kind: String) -> Binding<Bool> {
        Binding(get: { name?.hasPrefix(kind) == true }, set: { if !$0 { name = nil } })
    }

    private var today: DayPlan? {
        ((try? context.fetch(FetchDescriptor<DayPlan>())) ?? []).first { $0.day == model.today }
    }

    @ViewBuilder private func sheet(_ name: String) -> some View {
        if let day = today, let meal = day.sortedMeals.dropFirst().first {
            switch name.dropFirst(6) {
            case "options":
                WeekOptionsSheet(plan: day.plan, summaryPlan: day.plan, hasPlans: true, canPlan: true, historyCount: 8) { _ in }
            case "alertes": AlertsSheet(plan: day.plan)
            case "part": PartSheet(meal: meal, logger: DayLogger(), canReplace: true) {}
            case "eau": HydrationSheet(day: day.day)
            case "ecarts": ExtrasSheet(day: day) {}
            case "ecart": QuickAddView(day: day)
            case "pesee": WeighInSheet()
            default: Text(verbatim: name)
            }
        }
    }

    @ViewBuilder private func page(_ name: String) -> some View {
        if let day = today, let meal = day.sortedMeals.dropFirst().first, let plan = day.plan {
            switch name.dropFirst(5) {
            case "fiche": MealDetailView(meal: meal)
            case "batch": PrepSessionView(plan: plan)
            case "bilan": WeeklySummaryView(plan: plan)
            case "historique": PlanHistoryView()
            case "profil": SettingsView()
            default: Text(verbatim: name)
            }
        }
    }
}
#endif
