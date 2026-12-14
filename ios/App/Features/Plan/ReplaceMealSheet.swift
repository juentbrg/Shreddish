import ShreddishCore
import SwiftData
import SwiftUI

/// « Une envie particulière ? » (spec 014, FR-1410 et FR-1411) : envies tirées d'une liste fermée par autocomplétion,
/// puis autre idée de l'IA ; ou recette sauvegardée placée sans IA. `type` : moment du repas remplacé (valeur, le repas
/// est supprimé ensuite). `replace` et `pick` sont appelés feuille fermée.
struct ReplaceMealSheet: View {
    let mealName: String
    let type: MealType
    let preferences: Preferences?
    let replace: ([Craving]) -> Void
    let pick: (SavedRecipe) -> Void
    @Query(sort: \SavedRecipe.savedAt, order: .reverse) private var recipes: [SavedRecipe]
    @State private var query = ""
    @State private var picked: [Craving] = []
    @FocusState private var typing: Bool
    @Environment(\.dismiss) private var dismiss

    /// Suggestions montrées au plus.
    static let maxSuggestions = 5

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("« \(mealName) » et sa recette seront remplacés.")
                        .font(Theme.text(.footnote))
                        .foregroundStyle(Theme.muted)
                    cravingField
                    Button(picked.isEmpty ? String(localized: "Autre idée, au hasard") : String(localized: "Trouver une idée")) {
                        dismiss()
                        replace(picked)
                    }
                    .buttonStyle(PillButtonStyle())
                    .accessibilityIdentifier("replaceWithIdea")
                    savedRecipes
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .paperBackground()
            .sheetTitle("Une envie particulière ?")
            .navigationBarTitleDisplayMode(.inline)
            // Feuille presque vide : mi-hauteur d'abord, plein écran en tirant (QA 2026-12-14).
            .presentationDetents([.medium, .large])
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCancelButton { dismiss() } }
            }
        }
    }

    private var cravingField: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !picked.isEmpty {
                HStack(spacing: 6) {
                    ForEach(picked, id: \.self) { craving in
                        Button {
                            picked.removeAll { $0 == craving }
                        } label: {
                            Label(CravingText.label(craving), systemImage: "xmark")
                                .labelStyle(TrailingIconLabelStyle())
                                .font(Theme.text(.subheadline, .semibold))
                                .padding(.horizontal, 12)
                                .frame(minHeight: 36)
                                .background(Theme.wheat.opacity(0.5), in: Capsule())
                                .foregroundStyle(Theme.ink)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "Retirer l'envie \(CravingText.label(craving))"))
                    }
                }
            }
            if picked.count < Craving.maxPicked {
                TextField("Épicé, asiatique, rapide…", text: $query)
                    .focused($typing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { suggestions.first.map(add) }
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityIdentifier("cravingField")
                ForEach(suggestions, id: \.self) { craving in
                    Button { add(craving) } label: {
                        Text(CravingText.label(craving))
                            .font(Theme.text(.body))
                            .foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                            .padding(.horizontal, 12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("craving-\(craving.rawValue)")
                }
            }
        }
    }

    @ViewBuilder private var savedRecipes: some View {
        let allowed = recipes.filter { CravingText.allowed($0.dto, preferences: preferences) }
        let sorted = allowed.filter { $0.type == type } + allowed.filter { $0.type != type }
        if !sorted.isEmpty {
            SectionTitle(title: "Ou une de tes recettes")
                .padding(.top, 8)
            Text("Sans IA, quantités ajustées à ce qu'il te reste à manger ce jour-là.")
                .font(Theme.text(.footnote))
                .foregroundStyle(Theme.muted)
            ForEach(sorted) { recipe in
                Button {
                    dismiss()
                    pick(recipe)
                } label: {
                    HStack(spacing: 12) {
                        MealTile(type: recipe.type)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(recipe.name).font(Theme.text(.subheadline, .semibold))
                            Text("\(recipe.type.label) · \(Format.kcal(recipe.kcal))").font(Theme.text(.caption))
                                .foregroundStyle(Theme.muted)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.muted)
                    }
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .card()
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chooseRecipe")
            }
        }
    }

    /// Envies dont le nom contient le texte tapé (accents et casse ignorés), compatibles avec les régimes et
    /// aliments bannis, pas déjà choisies.
    private var suggestions: [Craving] {
        let typed = TextNormalizer.basic(query)
        guard !typed.isEmpty else { return [] }
        let diets = preferences?.diets ?? [], excluded = preferences?.excludedFoods ?? []
        return Craving.allCases
            .filter { !picked.contains($0) && $0.allowed(diets: diets, excluded: excluded) }
            .map { ($0, TextNormalizer.basic(CravingText.label($0))) }
            .filter { $0.1.contains(typed) }
            .sorted { ($0.1.hasPrefix(typed) ? 0 : 1, $0.1) < ($1.1.hasPrefix(typed) ? 0 : 1, $1.1) }
            .prefix(Self.maxSuggestions)
            .map(\.0)
    }

    private func add(_ craving: Craving) {
        guard picked.count < Craving.maxPicked, !picked.contains(craving) else { return }
        picked.append(craving)
        query = ""
        typing = picked.count < Craving.maxPicked
    }
}

/// Libellé d'abord, icône ensuite (« Épicé ✕ »).
private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon.font(.caption.weight(.bold))
        }
    }
}

/// Textes des envies et filtre des recettes proposées.
enum CravingText {
    static func label(_ craving: Craving) -> String {
        labels[craving] ?? craving.rawValue
    }

    private static var labels: [Craving: String] {
        [
        .spicy: String(localized: "Épicé"),
        .quick: String(localized: "Rapide"),
        .comforting: String(localized: "Réconfortant"),
        .light: String(localized: "Léger"),
        .fresh: String(localized: "Frais"),
        .crunchy: String(localized: "Croquant"),
        .creamy: String(localized: "Crémeux"),
        .noCooking: String(localized: "Sans cuisson"),
        .onePot: String(localized: "Tout en une casserole"),
        .oven: String(localized: "Au four"),
        .grilled: String(localized: "Grillé"),
        .soup: String(localized: "Soupe"),
        .salad: String(localized: "Salade"),
        .pasta: String(localized: "Pâtes"),
        .rice: String(localized: "Riz"),
        .potatoes: String(localized: "Pommes de terre"),
        .eggs: String(localized: "Œufs"),
        .fish: String(localized: "Poisson"),
        .chicken: String(localized: "Poulet"),
        .beef: String(localized: "Bœuf"),
        .pork: String(localized: "Porc"),
        .vegetarian: String(localized: "Végétarien"),
        .legumes: String(localized: "Légumineuses"),
        .cheese: String(localized: "Fromage"),
        .sweet: String(localized: "Sucré"),
        .asian: String(localized: "Asiatique"),
        .italian: String(localized: "Italien"),
        .mexican: String(localized: "Mexicain"),
        .indian: String(localized: "Indien"),
        .mediterranean: String(localized: "Méditerranéen"),
        .oriental: String(localized: "Oriental"),
        .french: String(localized: "Cuisine française"),
        ]
    }

    /// Ni allergie du foyer, ni régime enfreint, ni aliment banni.
    static func allowed(_ meal: MealDTO, preferences: Preferences?) -> Bool {
        guard let preferences else { return true }
        return AllergyGuard.conflict(in: meal, preferences: preferences) == nil
            && Diet.violation(in: meal, diets: preferences.diets) == nil
            && AIOutputValidator.excludedFood(in: meal, excluded: preferences.excludedFoods) == nil
    }
}
