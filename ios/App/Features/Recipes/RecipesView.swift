import ShreddishCore
import SwiftData
import SwiftUI

/// Recettes sauvegardées depuis les repas qui ont plu, à replacer dans une semaine suivante (spec 014) : cartes de couleur sur
/// deux colonnes décalées, calendrier à toucher pour la semaine prochaine.
struct RecipesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \SavedRecipe.savedAt, order: .reverse) var recipes: [SavedRecipe]
    @State private var creating = false
    @State private var search = ""
    @State private var filter = RecipeFilter.all
    /// Recette à retirer, en attente de confirmation (appui long).
    @State private var recipeToDelete: SavedRecipe?
    @State private var width: CGFloat = 390

    /// Recette perso vide (spec 017, FR-1705).
    static let blank = MealDTO(
        type: .lunch, name: "", ingredients: [], steps: [""], prepMinutes: 15, costEur: 0,
        kcal: 0, proteinG: 0, carbsG: 0, fatG: 0, prepSessionRef: nil, time: nil
    )

    /// Première ouverture : cartes juste après le reste, l'onglet répond sans les attendre.
    @State private var isSettled = false

    var body: some View {
        NavigationStack {
            RootPage(tab: .recipes, palette: Theme.gold, columns: true, spacing: 18) {
                VStack(spacing: 14) {
                    RootTitle(title: Text("Recettes"), subtitle: subtitle, ink: Theme.gold.ink) {
                        RoundButton("Créer une recette", icon: "plus") { creating = true }.accessibilityIdentifier("createRecipe")
                    }
                    if !recipes.isEmpty { searchField }
                }
                .padding(.bottom, 14)
            } content: {
                if recipes.isEmpty { empty } else { list }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .settles($isSettled)
            .sheet(isPresented: $creating) {
                MealEditView(meal: Self.blank, title: "Nouvelle recette", namePlaceholder: "Nom de la recette") { meal in
                    context.insert(SavedRecipe(meal: meal, savedAt: model.clock.now))
                    try? context.save()
                }
            }
            .sheet(item: $recipeToDelete) { recipe in
                RemoveRecipeSheet(recipe: recipe) {
                    withAnimation(Motion.snappy) { context.delete(recipe) }
                    try? context.save()
                }
            }
        }
        .onChange(of: model.quickAction, initial: true) { _, action in
            guard action == .recipe else { return }
            model.quickAction = nil
            creating = true
        }
    }

    private var subtitle: String {
        if recipes.isEmpty { return String(localized: "Tes plats à refaire") }
        if !search.isEmpty || filter != .all { return String(localized: "\(filtered.count) sur \(recipes.count)") }
        return recipes.count == 1
            ? String(localized: "1 recette sauvegardée") : String(localized: "\(recipes.count) recettes sauvegardées")
    }

    private var filtered: [SavedRecipe] {
        let query = TextNormalizer.basic(search.trimmingCharacters(in: .whitespaces))
        return recipes.filter { recipe in
            filter.matches(recipe.type) && (query.isEmpty || TextNormalizer.basic(recipe.name).contains(query))
        }
    }

    @ViewBuilder private var list: some View {
        let shown = filtered
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(RecipeFilter.allCases, id: \.self) { item in
                    ChipButton(item.label, isOn: filter == item, art: item.art) { withAnimation(Motion.snappy) { filter = item } }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.hidden)
        .padding(.horizontal, -20)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Moment du repas")
        if search.isEmpty, filter == .all { queued }
        if !isSettled {
            EmptyView()
        } else if shown.isEmpty {
            EmptyPlate(
                mood: search.isEmpty ? .asleep : .surprised, title: search.isEmpty ? "Rien ici pour l'instant" : "Pas de recette « \(search) »",
                message: search.isEmpty ? Text("Aucune recette pour ce moment.") : Text("Crée-la, ou efface la recherche.")
            ) { createButton }
            .padding(.top, 12)
        } else {
            columns(shown)
            NoteText("Touche le calendrier d'une recette pour la proposer en planifiant la suite.").frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
        }
    }

    /// Deux colonnes décalées (davantage sur iPad) : hauteurs selon le contenu, tuile de création à la fin.
    private func columns(_ shown: [SavedRecipe]) -> some View {
        let count = max(2, min(4, Int(min(width, Theme.readableWidth * 2) / 210)))
        return HStack(alignment: .top, spacing: 12) {
            ForEach(0..<count, id: \.self) { column in
                VStack(spacing: 12) {
                    ForEach(Array(shown.enumerated()).filter { $0.offset % count == column }, id: \.element.id) { index, recipe in
                        card(recipe, isTall: (index / count + column).isMultiple(of: 2) == false)
                    }
                    if shown.count % count == column { createTile }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func card(_ recipe: SavedRecipe, isTall: Bool) -> some View {
        NavigationLink { SavedRecipeView(recipe: recipe) } label: { RecipeCard(recipe: recipe, isTall: isTall) }
            .buttonStyle(SpringPressStyle())
            .contextMenu {
                Button("Retirer des recettes", systemImage: "trash", role: .destructive) { recipeToDelete = recipe }
            }
            .accessibilityAction(named: "Retirer des recettes") { recipeToDelete = recipe }
            .accessibilityIdentifier("savedRecipe")
            .overlay(alignment: .topTrailing) {
                RoundButton(
                    "Pour la semaine prochaine", icon: "cal", kind: recipe.isQueued ? .clear : .card,
                    tint: recipe.isQueued ? .white : recipe.type.palette.ink
                ) {
                    withAnimation(Motion.snappy) { recipe.isQueued.toggle() }
                    try? context.save()
                }
                .background(recipe.isQueued ? Theme.check : .clear, in: Circle())
                .accessibilityAddTraits(recipe.isQueued ? .isSelected : [])
                .sensoryFeedback(.selection, trigger: recipe.isQueued)
                .padding(8)
            }
            .transition(.scale(scale: 0.85).combined(with: .opacity))
    }

    /// Recettes mises de côté pour la suite.
    @ViewBuilder private var queued: some View {
        let next = recipes.filter(\.isQueued)
        if !next.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHead("Au menu la semaine prochaine", size: 18) { Tag("\(next.count)", palette: Theme.action) }.padding(.horizontal, -4)
                ForEach(next) { recipe in
                    NavigationLink { SavedRecipeView(recipe: recipe) } label: {
                        MarketRow(title: Text(recipe.name), minHeight: 48) {
                            PairArt(arts: recipe.arts(2), size: 44).background(recipe.type.palette.soft, in: Circle())
                        } trailing: { Text(Format.kcal(recipe.kcal)).font(Theme.text(.footnote)).foregroundStyle(Theme.muted) }
                    }
                    .buttonStyle(PressableStyle())
                }
            }
            .marketCard()
            .transition(.opacity)
        }
    }

    private var createButton: some View {
        Button { creating = true } label: { IconText("Créer une recette", icon: "plus") }.buttonStyle(.market)
    }

    private var createTile: some View {
        Button { creating = true } label: {
            VStack(spacing: 12) {
                RoundLabel(icon: "plus", kind: .accent)
                Text("Créer une recette").font(Theme.text(.subheadline, .bold)).foregroundStyle(Theme.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 150)
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(Theme.muted.opacity(0.45), style: StrokeStyle(lineWidth: 2, dash: [7, 6]))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(SpringPressStyle())
    }

    private var empty: some View {
        VStack(spacing: 14) {
            let samples: [(MealType, [String])] = [
                (.lunch, ["poulet", "riz"]), (.breakfast, ["avoine", "banane"]), (.snack, ["skyr", "pomme"]), (.dinner, ["pates", "tomate"]),
            ]
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(samples.indices, id: \.self) { index in
                    HStack(spacing: 10) { ForEach(samples[index].1, id: \.self) { FoodImage($0, size: 58) } }
                        .frame(maxWidth: .infinity, minHeight: 128)
                        .background(samples[index].0.palette.soft, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .rotationEffect(.degrees([-2, 1.5, 1.5, -1.5][index]))
                        .modifier(Bob(distance: index.isMultiple(of: 2) ? 4 : 6))
                }
            }
            .accessibilityHidden(true)
            Text("Garde tes préférés").font(Theme.display(30, .heavy, relativeTo: .title)).tracking(-0.6).foregroundStyle(Theme.ink)
                .padding(.top, 12)
            Text("Un repas t'a plu ? Ouvre-le et touche le signet pour le garder ici, ou crée ta recette.")
                .font(Theme.text(.body)).foregroundStyle(Theme.muted)
            createButton.padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 14)
    }

    private var searchField: some View {
        FieldBox(icon: "search") {
            TextField("Chercher une recette", text: $search)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .accessibilityIdentifier("recipeSearch")
            if !search.isEmpty { RoundButton("Effacer", icon: "x", kind: .clear, tint: Theme.muted) { search = "" }.padding(.trailing, -12) }
        }
    }
}

/// Retirer une recette : les plannings ne changent pas.
private struct RemoveRecipeSheet: View {
    let recipe: SavedRecipe
    let remove: () -> Void

    var body: some View {
        ConfirmSheet(
            glyph: .food(recipe.arts(1).first ?? "plat"), palette: recipe.type.palette, title: Text("Retirer cette recette ?"),
            message: Text("« \(recipe.name) » quitte tes recettes. Tes plannings ne changent pas."), confirm: "Retirer", action: remove
        )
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

    var art: String {
        switch self {
        case .all: "panier"
        case .morning: "avoine"
        case .meals: "poulet"
        case .snacks: "skyr"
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

/// Carte d'une recette : teinte du moment, trois aliments, kcal, prix et macros.
struct RecipeCard: View {
    let recipe: SavedRecipe
    var isTall = false

    private var macros: String {
        Format.macros(
            protein: Format.number(recipe.proteinG, digits: 0), carbs: Format.number(recipe.carbsG, digits: 0),
            fat: Format.number(recipe.fatG, digits: 0)
        )
    }

    var body: some View {
        let palette = recipe.type.palette
        VStack(alignment: .leading, spacing: 3) {
            scene.padding(.bottom, 10)
            Text(recipe.name)
                .font(Theme.text(.body, .bold))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Group {
                Text("\(Format.kcal(recipe.kcal)) · \(Format.cost(recipe.costEUR))")
                Text(macros)
            }
            .font(Theme.text(.footnote))
            .foregroundStyle(palette.ink)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.soft, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var scene: some View {
        let arts = recipe.arts(3)
        let spots: [(x: CGFloat, y: CGFloat, size: CGFloat)] = arts.count == 1
            ? [(0.4, 0.5, 76)] : arts.count == 2 ? [(0.26, 0.55, 66), (0.62, 0.42, 58)] : [(0.22, 0.5, 60), (0.56, 0.3, 50), (0.6, 0.78, 46)]
        return GeometryReader { box in
            ForEach(Array(zip(arts, spots).enumerated()), id: \.offset) { _, item in
                FoodImage(item.0, size: item.1.size).position(x: box.size.width * item.1.x, y: box.size.height * item.1.y)
            }
        }
        .frame(height: isTall ? 128 : 104)
        .accessibilityHidden(true)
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
            foods: recipe.ingredients, steps: recipe.steps
        ) {
            Toggle(isOn: $recipe.isQueued) {
                HStack(spacing: 12) {
                    Ico("cal", size: 22).foregroundStyle(Theme.budget.ink)
                    Text("Pour la semaine prochaine").font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                }
            }
            .tint(Theme.leaf.bar)
            .softCard(Theme.budget, padding: 14)
            .accessibilityIdentifier("queueRecipe")
            if let conflict = AllergyGuard.conflict(in: recipe.dto, preferences: allPreferences.first) { AllergyWarning(conflict: conflict) }
        } ingredients: { ready in
            VStack(alignment: .leading, spacing: 12) {
                IngredientGrid(ingredients: recipe.ingredients, owned: allPreferences.first?.supplementList ?? [], ready: ready)
                NoteText("Quantités de la semaine où tu l'as sauvegardée ; ajustées à tes cibles quand elle revient.").padding(.horizontal, 4)
            }
        } pending: {
            EmptyView()
        } bottom: {
            Button { confirmDelete = true } label: { Text("Retirer des recettes").foregroundStyle(Theme.radishInk) }
                .buttonStyle(.market(.calm))
                .padding(.top, 4)
        }
        .onChange(of: recipe.isQueued) { try? context.save() }
        .sensoryFeedback(.selection, trigger: recipe.isQueued)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { editing = true } label: { BarLabel(title: "Modifier", icon: "pen") }
                    .tint(Theme.ink)
                    .accessibilityIdentifier("editRecipe")
            }
        }
        .sheet(isPresented: $confirmDelete) {
            RemoveRecipeSheet(recipe: recipe) {
                // Page fermée d'abord : la recette supprimée n'est plus jamais lue.
                dismiss()
                Task {
                    try? await Task.sleep(for: .milliseconds(500))
                    context.delete(recipe)
                    try? context.save()
                }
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
