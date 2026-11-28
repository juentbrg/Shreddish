#if DEBUG
import ShreddishCore
import SwiftUI

/// Aperçu de l'écran de génération sans IA (argument `-previewGeneration`, Debug seulement) : plats
/// simulés toutes les 0,35 s, puis « semaine prête ». Pour régler le motion design au simulateur.
struct WeekGenerationPreview: View {
    @State private var meals: [LiveMeal] = []
    @State private var ready = false
    private let week = LiveWeek(startDay: LocalDay(year: 2026, month: 11, day: 28), dayCount: 7, mealsPerDay: 4, targetKcal: 2200)
    private static let names = ["Porridge banane", "Poulet riz brocoli", "Skyr miel noix", "Saumon patate douce",
                                "Omelette épinards", "Pâtes thon tomate", "Fromage blanc fruits", "Dahl de lentilles"]

    var body: some View {
        WeekGenerationView(week: week, meals: meals, isReady: ready)
            .task {
                let types: [MealType] = [.breakfast, .lunch, .snack, .dinner]
                for index in 0..<28 {
                    try? await Task.sleep(for: .milliseconds(350))
                    meals.append(LiveMeal(day: index / 4, type: types[index % 4], name: Self.names[index % Self.names.count],
                                          kcal: [450, 650, 300, 600][index % 4]))
                }
                try? await Task.sleep(for: .milliseconds(300))
                ready = true
            }
    }
}
#endif
