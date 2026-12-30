import ShreddishCore
import SwiftData
import SwiftUI

/// Préférences de génération (FR-007, FR-008, FR-014 ; spec 003 ; spec 035) : cinq thèmes, chacun sa page.
struct PreferencesView: View {
    @Environment(\.modelContext) private var context
    @Query var allPreferences: [Preferences]
    @AppStorage(Variety.storageKey) private var variety = Variety.autoRawValue
    @AppStorage(ShoppingHabits.storeKey) private var store = ShoppingHabits.Store.supermarket

    var body: some View {
        SubPage("Préférences repas", subtitle: String(localized: "L'IA les respecte à chaque génération."), palette: Theme.neutral, spacing: 12) {
            if let preferences = allPreferences.first {
                tile("Rythme", rhythm(preferences), Theme.carbs, ["oeuf", "avoine"], id: "prefRhythm") { RhythmPage(preferences: preferences) }
                tile("Goûts", tastes(preferences), Theme.leaf, ["avocat", "tomate"], id: "prefTastes") { TastesPage(preferences: preferences) }
                tile("Santé", health(preferences), Theme.action, ["epinard", "eau"], id: "prefHealth") { HealthPreferencesPage(preferences: preferences) }
                tile("Budget", budget(preferences), Theme.budget, ["ticket", "panier"], id: "prefBudget") { BudgetPreferencesPage() }
                tile("Cuisine", kitchen(preferences), Theme.plum, ["toque", "casserole"], id: "prefKitchen") { KitchenPage(preferences: preferences) }
            }
        }
        .onAppear { if allPreferences.isEmpty { context.insert(Prices.shared.newPreferences()) } }
    }

    private func tile(
        _ title: LocalizedStringKey, _ detail: String, _ palette: MacroPalette, _ arts: [String], id: String,
        @ViewBuilder destination: @escaping () -> some View
    ) -> some View {
        NavigationLink(destination: destination) {
            ThemeTile(title: title, detail: detail, palette: palette, minHeight: 122, inset: 126) {
                ZStack {
                    FoodImage(arts[0], size: 56).offset(x: -32, y: 4)
                    FoodImage(arts[1], size: 64).offset(x: 30, y: 8)
                }
                .frame(width: 142, height: 122)
            }
        }
        .buttonStyle(SpringPressStyle())
        .accessibilityIdentifier(id)
    }

    // MARK: Résumés

    private func rhythm(_ preferences: Preferences) -> String {
        [
            String(localized: "\(preferences.mealsPerDay) repas"), String(localized: "\(preferences.maxPrepMinutes) min au plus"),
            preferences.eatingWindow != nil ? String(localized: "jeûne")
                : preferences.dayStructure == nil ? String(localized: "heures automatiques") : String(localized: "heures choisies"),
        ].joined(separator: ", ")
    }

    private func tastes(_ preferences: Preferences) -> String {
        let style = switch Variety(rawValue: variety) {
        case .routine: String(localized: "Routine")
        case .balanced: String(localized: "Équilibré")
        case .varied: String(localized: "Varié")
        case nil: String(localized: "Variété automatique")
        }
        return [
            style, String(localized: "\(preferences.likedFoods.count) aimés"), String(localized: "\(preferences.excludedFoods.count) bannis"),
        ].joined(separator: ", ")
    }

    private func health(_ preferences: Preferences) -> String {
        [
            preferences.diets.isEmpty ? String(localized: "Sans régime") : preferences.diets.map(\.label).joined(separator: ", "),
            String(localized: "\(preferences.allergyList.count) allergies"), String(localized: "\(preferences.supplementList.count) compléments"),
        ].joined(separator: ", ")
    }

    private func budget(_ preferences: Preferences) -> String {
        [
            String(localized: "\(Format.money(preferences.weeklyBudget, whole: true)) par semaine"),
            store == .supermarket ? String(localized: "hypermarché") : String(localized: "proximité"),
        ].joined(separator: ", ")
    }

    private func kitchen(_ preferences: Preferences) -> String {
        let equipment = String(localized: "\(KitchenPage.owned(preferences).count) équipements")
        return preferences.batchCooking ? String(localized: "Batch cooking") + ", " + equipment : equipment
    }
}

extension IngredientAvailability {
    var label: String {
        switch self {
        case .everywhere: String(localized: "Trouvables partout")
        case .supermarket: String(localized: "Grand supermarché")
        case .specialty: String(localized: "Magasins spécialisés acceptés")
        }
    }

    var detail: String {
        switch self {
        case .everywhere: String(localized: "Basiques, dispo même en hard discount.")
        case .supermarket: String(localized: "Rayon d'un grand supermarché.")
        case .specialty: String(localized: "Bio et spécialisé acceptés.")
        }
    }
}
