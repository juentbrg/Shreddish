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
                await showAll()
                guard let count = DemoData.argument("-uitest-eat").flatMap(Int.init), let day = today else { return }
                for meal in day.sortedMeals.prefix(count) {
                    try? await Task.sleep(for: .milliseconds(700))
                    meal.setStatus(.eaten, at: model.clock.now)
                }
            }
    }

    /// Écrans l'un après l'autre (`-uitest-show a,b`) : `demo-ready` écrit une fois l'écran posé, attendu effacé pour passer au suivant.
    private func showAll() async {
        let names = DemoData.argument("-uitest-show")?.split(separator: ",").map(String.init) ?? []
        guard names.count > 1 else { return name = names.first }
        let signal = FileManager.default.temporaryDirectory.appending(path: "demo-ready")
        for (index, next) in names.enumerated() {
            let parts = next.split(separator: ":")
            name = String(parts[0])
            try? await Task.sleep(for: .seconds(parts.count > 1 ? Double(parts[1]) ?? 1.6 : 1.6))
            try? Data(next.utf8).write(to: signal)
            while FileManager.default.fileExists(atPath: signal.path) { try? await Task.sleep(for: .milliseconds(60)) }
            guard index < names.count - 1 else { return }
            name = nil
            try? await Task.sleep(for: .milliseconds(650))
        }
    }

    private func shown(_ kind: String) -> Binding<Bool> {
        Binding(get: { name?.hasPrefix(kind) == true }, set: { if !$0 { name = nil } })
    }

    private var today: DayPlan? {
        ((try? context.fetch(FetchDescriptor<DayPlan>())) ?? []).first { $0.day == model.today }
    }

    /// Semaine passée, entièrement suivie.
    private var past: WeeklyPlan? {
        ((try? context.fetch(FetchDescriptor<WeeklyPlan>())) ?? []).first { $0.endDay < model.today }
    }

    @ViewBuilder private func sheet(_ name: String) -> some View {
        if let day = today, let meal = day.sortedMeals.dropFirst().first {
            switch name.dropFirst(6) {
            case "options":
                WeekOptionsSheet(plan: day.plan, summaryPlan: day.plan, hasPlans: true, canPlan: true, historyCount: 8) { _ in }
            case "planifier": NewWeekSheet(today: model.today, activePlans: day.plan.map { [$0] } ?? []) { _, _, _, _ in }
            case "regenerer": RegenerateDaySheet(day: day, today: model.today) { _ in }
            case "erreur":
                ConfirmSheet(
                    glyph: .food("casserole"), title: Text("Génération impossible"),
                    message: Text("Le service ne répond pas. Réessaie dans un instant."), confirm: "OK", cancel: nil
                ) {}
            case "alertes": AlertsSheet(plan: day.plan)
            case "part": PartSheet(meal: meal, logger: DayLogger(), canReplace: true) {}
            case "eau": HydrationSheet(day: day.day)
            case "ecarts": ExtrasSheet(day: day) {}
            case "ecart": QuickAddView(day: day)
            case "modifier": MealEditView(meal: meal.dto) { _ in }
            case "signaler": ReportMealSheet(meal: meal.dto) {}
            case "remplacer": ReplaceMealSheet(mealName: meal.name, type: meal.type, preferences: nil) { _ in } pick: { _ in }
            case "saisie": AddExtraView(day: day)
            case "portion": PortionView(choice: PortionChoice(food: FoodSearch.search("chocolat noir")[0])) { _, _ in }
            case "pesee": WeighInSheet()
            default: Text(verbatim: name)
            }
        }
    }

    @ViewBuilder private func page(_ name: String) -> some View {
        if let day = today, let meal = day.sortedMeals.dropFirst().first, let plan = day.plan {
            switch name.dropFirst(5) {
            case "fiche": MealDetailView(meal: meal)
            case "cuisine": CookingModeView(steps: meal.steps, foods: meal.ingredients, title: meal.name, start: 1) { _ in }
            case "recette": SavedRecipeView(recipe: ((try? context.fetch(FetchDescriptor<SavedRecipe>())) ?? [])[0])
            case "batch": PrepSessionView(plan: plan)
            case "bilan": WeeklySummaryView(plan: past ?? plan)
            case "occupe": BusyOverlay(message: String(localized: "Recherche d'une alternative…"))
            case "generation": WeekGenerationPreview()
            case "historique": PlanHistoryView()
            case "profil": SettingsView()
            default: Text(verbatim: name)
            }
        }
    }
}
#endif
