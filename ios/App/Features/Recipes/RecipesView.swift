import ShreddishCore
import SwiftData
import SwiftUI

/// Recettes sauvegardées depuis les repas qui ont plu, à replacer dans une semaine suivante (spec 014).
struct RecipesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedRecipe.savedAt, order: .reverse) var recipes: [SavedRecipe]
    @State private var creating = false
    @State private var search = ""
    @State private var filter = RecipeFilter.all
    /// Recette à retirer, en attente de confirmation (appui long).
    @State private var recipeToDelete: SavedRecipe?

    /// Recette perso vide (spec 017, FR-1705).
    static let blank = MealDTO(
        type: .lunch, name: "", ingredients: [], steps: [""], prepMinutes: 15, costEur: 0,
        kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, prepSessionRef: nil, time: nil
    )

    var body: some View {
        NavigationStack {
            Group {
                if recipes.isEmpty {
                    EmptyState(
                        title: "Aucune recette sauvegardée", systemImage: "bookmark",
                        message: "Un repas t'a plu ? Ouvre-le et touche le signet pour le garder ici, ou crée ta recette."
                    )
                    .paperBackground()
                } else {
                    list
                }
            }
            .navigationTitle("Recettes")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Créer une recette", systemImage: "plus") { creating = true }
                        .accessibilityIdentifier("createRecipe")
                }
            }
            .sheet(isPresented: $creating) {
                MealEditView(meal: Self.blank, title: "Nouvelle recette", namePlaceholder: "Nom de la recette") { meal in
                    context.insert(SavedRecipe(meal: meal, savedAt: model.clock.now))
                    try? context.save()
                }
            }
        }
    }

    private var filtered: [SavedRecipe] {
        let query = TextNormalizer.basic(search.trimmingCharacters(in: .whitespaces))
        return recipes.filter { recipe in
            filter.matches(recipe.type) && (query.isEmpty || TextNormalizer.basic(recipe.name).contains(query))
        }
    }

    private var list: some View {
        let queued = recipes.filter(\.isQueued).count
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                let saved = recipes.count == 1
                    ? String(localized: "1 recette sauvegardée")
                    : String(localized: "\(recipes.count) recettes sauvegardées")
                Text(queued == 0 ? saved : String(localized: "\(saved) · \(queued) pour la semaine prochaine"))
                    .font(Theme.text(.subheadline))
                    .foregroundStyle(Theme.muted)
                searchField
                FittingPicker(title: "Moment du repas", selection: $filter) {
                    ForEach(RecipeFilter.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(filtered) { recipe in
                        NavigationLink {
                            SavedRecipeView(recipe: recipe)
                        } label: {
                            RecipeCard(recipe: recipe)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Retirer des recettes", systemImage: "trash", role: .destructive) { recipeToDelete = recipe }
                        }
                        .accessibilityIdentifier("savedRecipe")
                        // Confirmation, comme depuis la fiche de la recette ; ancrée à la carte (bulle sur iPad).
                        .confirmationDialog(
                            "Retirer cette recette ?",
                            isPresented: Binding(get: { recipeToDelete === recipe }, set: { if !$0 { recipeToDelete = nil } }),
                            titleVisibility: .visible
                        ) {
                            Button("Retirer", role: .destructive) {
                                context.delete(recipe)
                                try? context.save()
                            }
                        }
                    }
                    Button {
                        creating = true
                    } label: {
                        Label("Créer une recette", systemImage: "plus")
                            .labelStyle(VerticalLabelStyle())
                            .font(Theme.text(.subheadline, .bold))
                            .foregroundStyle(Theme.tomatoInk)
                            .frame(maxWidth: .infinity, minHeight: 150)
                            .overlay(
                                RoundedRectangle(cornerRadius: 22, style: .continuous)
                                    .strokeBorder(Theme.muted.opacity(0.4), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                            )
                    }
                    .buttonStyle(.plain)
                }
                Text("Dans une recette, « Pour la semaine prochaine » la propose en planifiant la suite.")
                    .font(Theme.text(.footnote))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .paperBackground(columns: true)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.muted).accessibilityHidden(true)
            TextField("Chercher une recette", text: $search)
                .font(Theme.text(.body))
                .submitLabel(.search)
                .accessibilityIdentifier("recipeSearch")
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 44)
        .background(Theme.card, in: Capsule())
    }
}

/// Filtre des recettes par moment du repas.
enum RecipeFilter: CaseIterable {
    case all, morning, meals, snacks

    var label: LocalizedStringKey {
        switch self {
        case .all: "Toutes"
        case .morning: "Petit-déjeuner"
        case .meals: "Déjeuner, dîner"
        case .snacks: "Collation"
        }
    }

    func matches(_ type: MealType) -> Bool {
        switch self {
        case .all: true
        case .morning: type == .breakfast
        case .meals: type == .lunch || type == .dinner
        case .snacks: type == .snack
        }
    }
}

/// Icône au-dessus du titre.
struct VerticalLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 6) {
            configuration.icon.font(.title2)
            configuration.title
        }
    }
}

/// Carte d'une recette : bandeau teinté par moment du repas, macros et prix.
struct RecipeCard: View {
    let recipe: SavedRecipe

    private var macros: String {
        Format.macros(
            protein: Format.number(recipe.proteinG, digits: 0), carbs: Format.number(recipe.carbsG, digits: 0),
            fat: Format.number(recipe.fatG, digits: 0)
        )
    }

    var body: some View {
        let colors = recipe.type.tileColors
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topLeading) {
                Image(systemName: recipe.type.symbol)
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(colors.ink)
                    .frame(maxWidth: .infinity, minHeight: 76)
                    .background(colors.background)
                    .accessibilityHidden(true)
                if recipe.isQueued {
                    Text("Sem. prochaine")
                        .font(Theme.text(.caption2, .bold))
                        .foregroundStyle(Theme.paper)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Theme.ink, in: Capsule())
                        .padding(8)
                        .accessibilityLabel("Pour la semaine prochaine")
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(recipe.name)
                    .font(Theme.text(.subheadline, .bold))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Text("\(Format.kcal(recipe.kcal)) · \(Format.cost(recipe.costEUR))")
                    .font(Theme.text(.caption))
                    .foregroundStyle(Theme.muted)
                Text(macros)
                    .font(Theme.text(.caption))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Recette sauvegardée : ingrédients, étapes, mise en attente pour la semaine suivante.
struct SavedRecipeView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query var allPreferences: [Preferences]
    @Bindable var recipe: SavedRecipe
    @State private var confirmDelete = false
    @State private var editing = false

    var body: some View {
        RecipePage(
            type: recipe.type, subtitle: recipe.type.label, name: recipe.name, minutes: recipe.prepMinutes,
            costEur: recipe.costEUR, kcal: recipe.kcal, proteinG: recipe.proteinG, carbsG: recipe.carbsG, fatG: recipe.fatG,
            ingredientCount: recipe.ingredients.count, steps: recipe.steps
        ) {
            Toggle(isOn: $recipe.isQueued) {
                Label("Pour la semaine prochaine", systemImage: "calendar.badge.plus")
                    .font(Theme.text(.subheadline, .semibold))
            }
            .tint(Theme.accent)
            .card()
            .accessibilityIdentifier("queueRecipe")
        } ingredients: { ready in
            VStack(alignment: .leading, spacing: 8) {
                IngredientGrid(
                    ingredients: recipe.ingredients, owned: allPreferences.first?.supplementList ?? [], ready: ready
                )
                Text("Quantités de la semaine où tu l'as sauvegardée ; ajustées à tes cibles quand elle revient.")
                    .font(Theme.text(.caption))
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 20)
            }
        } pending: {
            EmptyView()
        } bottom: {
            Button("Retirer des recettes", systemImage: "trash", role: .destructive) { confirmDelete = true }
                .buttonStyle(PillButtonStyle(prominent: false))
                .confirmationDialog("Retirer cette recette ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Retirer", role: .destructive) {
                        context.delete(recipe)
                        try? context.save()
                        dismiss()
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
        }
        .onChange(of: recipe.isQueued) { try? context.save() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Modifier", systemImage: "pencil") { editing = true }
                    .accessibilityIdentifier("editRecipe")
            }
        }
        .sheet(isPresented: $editing) {
            MealEditView(meal: recipe.dto, title: "Modifier la recette", namePlaceholder: "Nom de la recette") { meal in
                recipe.apply(meal)
                try? context.save()
            }
        }
    }
}

/// Recettes sauvegardées à replacer dans la semaine (spec 014).
struct RecipePicker: View {
    let recipes: [SavedRecipe]
    @Binding var picked: Set<UUID>

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHead("Recettes à replacer") {
                if !picked.isEmpty { Tag(String(localized: "\(picked.count) choisies"), palette: Theme.action) }
            }
            NoteText("L'IA les place dans la semaine, quantités ajustées à tes cibles.").padding(.horizontal, 4)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(recipes) { recipe in
                        let isPicked = picked.contains(recipe.id)
                        Button {
                            if isPicked { picked.remove(recipe.id) } else { picked.insert(recipe.id) }
                        } label: {
                            card(recipe, isPicked: isPicked)
                        }
                        .buttonStyle(SpringPressStyle())
                        .accessibilityLabel("\(recipe.name), \(recipe.type.label), \(Format.kcal(recipe.kcal))")
                        .accessibilityAddTraits(isPicked ? .isSelected : [])
                        .accessibilityIdentifier("pickRecipe")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .padding(.horizontal, -20)
            .sensoryFeedback(.selection, trigger: picked)
        }
    }

    private func card(_ recipe: SavedRecipe, isPicked: Bool) -> some View {
        VStack(spacing: 6) {
            PairArt(arts: recipe.arts(2), size: 84)
                .background(recipe.type.palette.soft, in: Circle())
                .overlay(Circle().strokeBorder(Theme.check, lineWidth: isPicked ? 3 : 0))
                .overlay(alignment: .topTrailing) {
                    if isPicked { CheckCircle(isOn: true).offset(x: 4, y: -2).transition(.scale.combined(with: .opacity)) }
                }
                .motion(.spring(duration: 0.35, bounce: 0.5), value: isPicked)
            Text(recipe.name)
                .font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.ink)
                .lineLimit(2).multilineTextAlignment(.center)
        }
        .frame(width: 96)
    }
}
