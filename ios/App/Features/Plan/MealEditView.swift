import ShreddishCore
import SwiftData
import SwiftUI

/// Repas ou recette modifié par l'utilisateur (spec 017, FR-1705) : nom, ingrédients pris dans Ciqual,
/// quantités, étapes. Macros et coût recalculés sur l'appareil, sans IA.
struct MealEditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Query var allPreferences: [Preferences]
    @Query(sort: \DayPlan.dayKey, order: .reverse) private var recentDays: [DayPlan]
    let title: String
    /// « Nom de la recette » pour une recette, « Nom du repas » pour un repas du planning.
    let namePlaceholder: LocalizedStringKey
    let onSave: (MealDTO) -> Void

    @State private var draft: MealDTO
    /// Contenu à l'ouverture : la feuille ne se ferme pas d'un geste une fois modifiée.
    private let original: MealDTO
    private var isNew: Bool { original.name.isEmpty }
    @State private var searching = false
    /// Ingrédient dont l'aliment Ciqual est en cours de choix ; nil = ajout.
    @State private var replacing: Int?
    /// Enregistrement d'un plat qui touche une allergie du foyer : confirmation demandée.
    @State private var confirmAllergy = false

    init(
        meal: MealDTO, title: String = "Modifier le repas", namePlaceholder: LocalizedStringKey = "Nom du repas",
        onSave: @escaping (MealDTO) -> Void
    ) {
        _draft = State(initialValue: meal)
        original = meal
        self.title = title
        self.namePlaceholder = namePlaceholder
        self.onSave = onSave
    }

    private var resolver: NutritionResolver {
        NutritionResolver(
            cache: model.generator.matchCache, supplements: allPreferences.first?.ownedSupplementDetails ?? []
        )
    }

    /// Repas recalculé : macros Ciqual et prix de la table.
    private var resolved: (meal: MealDTO, verified: Bool) { resolver.resolve(draft, keepCodes: true) }

    private var isValid: Bool {
        !draft.name.trimmingCharacters(in: .whitespaces).isEmpty && !draft.ingredients.isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                VStack(alignment: .leading, spacing: 28) {
                    VStack(spacing: 12) {
                        totals
                        if let conflict = AllergyGuard.conflict(in: draft, preferences: allPreferences.first) {
                            AllergyWarning(conflict: conflict)
                        }
                    }
                    momentSection
                    ingredientsSection
                    stepsSection
                }
                .marketColumn()
                .padding(.top, 20)
                .padding(.bottom, 32)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.paper.ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) { bar }
        .animation(.easeInOut(duration: 0.35), value: draft.type)
        .keyboardDoneButton()
        .presentationBackground(Theme.paper)
        .presentationCornerRadius(36)
        .interactiveDismissDisabled(draft != original)
        .sheet(isPresented: $searching) {
            FoodSearchView { food in withAnimation(Motion.snappy) { pick(food) } }
        }
        .sheet(isPresented: $confirmAllergy) {
            ConfirmSheet(
                glyph: .icon("alert"), title: Text("Allergène possible"),
                message: Text("Ce repas contient peut-être un allergène du foyer."), confirm: "Enregistrer quand même", confirmKind: .danger
            ) { save() }
        }
    }

    private var bar: some View {
        HStack {
            RoundButton("Annuler", icon: "x") { dismiss() }
            Text(LocalizedStringKey(title)).font(Theme.text(.body, .bold)).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
            Button("Enregistrer") {
                if AllergyGuard.conflict(in: draft, preferences: allPreferences.first) != nil { confirmAllergy = true } else { save() }
            }
            .buttonStyle(.market(.ink, small: true, hugging: true))
            .disabled(!isValid)
            .accessibilityIdentifier("saveMealEdit")
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .background(draft.type.palette.soft)
    }

    /// Nom en grand sur la teinte du moment, assiette qui se remplit avec les ingrédients.
    private var header: some View {
        VStack(spacing: 14) {
            TextField(namePlaceholder, text: $draft.name, axis: .vertical)
                .font(Theme.display(30, .heavy, relativeTo: .largeTitle))
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("editMealName")
            StillPlate(
                items: draft.ingredients.isEmpty ? [] : StillPlate.arrange(FoodArt.meal(name: draft.name, ingredients: draft.ingredients, limit: 5)),
                side: 200
            )
            .motion(.spring(duration: 0.45, bounce: 0.35), value: draft.ingredients.map(\.name))
            .accessibilityHidden(true)
        }
        .marketColumn()
        .background(alignment: .bottom) {
            VStack(spacing: 0) {
                draft.type.palette.soft.padding(.top, -1400)
                FieldEdge(palette: draft.type.palette)
            }
            .padding(.bottom, 32)
        }
    }

    private func save() {
        var meal = resolved.meal
        meal.name = meal.name.trimmingCharacters(in: .whitespaces)
        meal.steps = meal.steps.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        onSave(meal)
        dismiss()
    }

    private var totals: some View {
        let resolved = resolved
        let meal = resolved.meal
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.number(meal.kcal, digits: 0))
                    .font(Theme.display(40, .heavy, relativeTo: .largeTitle)).tracking(-1)
                    .rollingNumber(meal.kcal)
                Text(verbatim: "kcal").font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
                Spacer(minLength: 8)
                Text(Format.cost(meal.costEur)).font(Theme.display(20, .bold, relativeTo: .headline))
                    .accessibilityLabel("Coût \(Format.cost(meal.costEur))")
            }
            .foregroundStyle(Theme.ink)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("editMealKcal")
            MacroTileRow {
                MacroTile(title: "Protéines", value: meal.macros.proteinG, target: nil, palette: Theme.protein)
                MacroTile(title: "Glucides", value: meal.macros.carbsG, target: nil, palette: Theme.carbs)
                MacroTile(title: "Lipides", value: meal.macros.fatG, target: nil, palette: Theme.fat)
            }
            if !resolved.verified, !draft.ingredients.isEmpty {
                Text("Un ingrédient n'est pas reconnu : macros précédentes conservées. Choisis-le dans Ciqual.")
                    .font(Theme.text(.footnote)).foregroundStyle(Theme.radishInk).fixedSize(horizontal: false, vertical: true)
            }
        }
        .marketCard()
    }

    private var momentSection: some View {
        VStack(spacing: 12) {
            SegmentBar(options: MealType.allCases.map { .init($0, verbatim: $0.shortLabel) }, selection: $draft.type)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Type")
            RowCard {
                MarketRow(title: Text("Durée")) {
                    MarketStepper(label: "Durée", value: $draft.prepMinutes, range: 0...180, step: 5) { Format.shortDuration($0) }
                }
            }
        }
    }

    private static let none = IngredientDTO(name: "", quantity: 0, unit: MeasureUnit.g.rawValue, aisle: .autre, costEur: 0)

    private var ingredientsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Ingrédients")
            if !quickPicks.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(quickPicks, id: \.name) { item in
                            ChipButton(verbatim: item.name, art: FoodArt.art(for: item.name, aisle: item.aisle), icon: "plus") {
                                withAnimation(Motion.snappy) { draft.ingredients.append(item) }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, -20)
            }
            if !draft.ingredients.isEmpty {
                RowCard(padding: 14) {
                    ForEach(draft.ingredients.indices, id: \.self) { index in
                        // Ligne retirée, encore dessinée le temps de l'animation : ni lue ni écrite hors de la liste.
                        IngredientEditRow(ingredient: Binding(
                            get: { draft.ingredients.indices.contains(index) ? draft.ingredients[index] : Self.none },
                            set: { if draft.ingredients.indices.contains(index) { draft.ingredients[index] = $0 } }
                        )) {
                            replacing = index
                            searching = true
                        } remove: {
                            guard draft.ingredients.indices.contains(index) else { return }
                            withAnimation(Motion.snappy) { _ = draft.ingredients.remove(at: index) }
                        }
                    }
                }
            }
            Button {
                replacing = nil
                searching = true
            } label: { IconText("Ajouter un ingrédient", icon: "plus") }
                .buttonStyle(.market(.card))
                .accessibilityIdentifier("addIngredient")
            NoteText("Quantités pour ta portion, pesées crues. Touche un nom pour le choisir dans la table Ciqual.").padding(.horizontal, 4)
        }
    }

    /// Ingrédients des repas récents reconnus dans Ciqual, à ajouter d'un toucher.
    private var quickPicks: [IngredientDTO] {
        guard isNew else { return [] }
        let used = Set(draft.ingredients.compactMap(\.foodCode))
        var seen = used
        return recentDays.prefix(7).flatMap(\.meals).flatMap(\.ingredients)
            .filter { item in item.foodCode.map { seen.insert($0).inserted } ?? false }
            .prefix(10).map(\.self)
    }

    private var stepsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Préparation")
            if !draft.steps.isEmpty {
                RowCard(padding: 14) {
                    ForEach(draft.steps.indices, id: \.self) { index in stepRow(index) }
                }
            }
            Button { withAnimation(Motion.snappy) { draft.steps.append("") } } label: { IconText("Ajouter une étape", icon: "plus") }
                .buttonStyle(.market(.card))
                .accessibilityIdentifier("addStep")
        }
    }

    private func stepRow(_ index: Int) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(verbatim: "\(index + 1)").font(Theme.text(.subheadline, .bold)).foregroundStyle(draft.type.palette.ink)
                .frame(width: 30, height: 30).background(draft.type.palette.soft, in: Circle())
                .accessibilityHidden(true)
            TextField("Étape \(index + 1)", text: Binding(
                get: { draft.steps.indices.contains(index) ? draft.steps[index] : "" },
                set: { if draft.steps.indices.contains(index) { draft.steps[index] = $0 } }
            ), axis: .vertical)
            .font(Theme.text(.body))
            .padding(.vertical, 12)
            RoundButton("Supprimer l'étape \(index + 1)", icon: "x", kind: .clear, tint: Theme.muted, side: 36) {
                guard draft.steps.indices.contains(index) else { return }
                withAnimation(Motion.snappy) { _ = draft.steps.remove(at: index) }
            }
            if draft.steps.count > 1 {
                ReorderGrip(index: index, count: draft.steps.count) { from, to in
                    let step = draft.steps.remove(at: from)
                    draft.steps.insert(step, at: to)
                }
            }
        }
        .frame(minHeight: 56)
    }

    private func pick(_ food: Food) {
        if let index = replacing, draft.ingredients.indices.contains(index) {
            draft.ingredients[index].name = food.name
            draft.ingredients[index].foodCode = food.code
        } else {
            draft.ingredients.append(IngredientDTO(
                name: food.name, quantity: 100, unit: MeasureUnit.g.rawValue,
                aisle: AisleClassifier.corrected(name: food.name, aisle: .autre), costEur: 0, foodCode: food.code
            ))
        }
    }
}

/// Ligne d'ingrédient : nom (choix Ciqual), quantité, unité, poids d'une pièce, retrait.
private struct IngredientEditRow: View {
    @Binding var ingredient: IngredientDTO
    let chooseFood: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button(action: chooseFood) {
                    HStack(spacing: 10) {
                        FoodImage(FoodArt.art(for: ingredient.name, aisle: ingredient.aisle), size: 38)
                        Text(ingredient.name).font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.ink)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Choisir dans la table Ciqual")
                HStack(spacing: 2) {
                    TextField("Quantité", value: $ingredient.quantity, format: .number.precision(.fractionLength(0...1)))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(Theme.text(.body, .bold))
                        .frame(minWidth: 34)
                        .fixedSize()
                        .accessibilityIdentifier("quantity-\(ingredient.name)")
                    Menu {
                        Picker("Unité", selection: $ingredient.unit) {
                            Text("g").tag(MeasureUnit.g.rawValue)
                            Text("ml").tag(MeasureUnit.ml.rawValue)
                            Text("pièce").tag(MeasureUnit.piece.rawValue)
                        }
                    } label: {
                        Text(ingredient.measureUnit == .piece ? String(localized: "pièce") : ingredient.unit)
                            .font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.muted)
                            .frame(minWidth: 24, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Unité")
                }
                .padding(.leading, 12)
                .padding(.trailing, 8)
                .background(Theme.well, in: Capsule())
                RoundButton("Retirer", icon: "x", kind: .clear, tint: Theme.muted, side: 36, action: remove)
            }
            if ingredient.measureUnit == .piece {
                HStack(spacing: 6) {
                    Text("Poids d'une pièce").font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    TextField("g", value: Binding(
                        get: { ingredient.pieceG ?? 0 }, set: { ingredient.pieceG = $0 > 0 ? $0 : nil }
                    ), format: .number.precision(.fractionLength(0)))
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(Theme.text(.subheadline, .bold))
                    .frame(minWidth: 30, minHeight: 36)
                    .fixedSize()
                    Text("g").font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                }
                .padding(.leading, 48)
                .padding(.trailing, 46)
            }
        }
        .padding(.vertical, 8)
    }
}

/// Recherche d'un aliment dans la table Ciqual (éditeur de repas).
struct FoodSearchView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var focused: Bool
    let onPick: (Food) -> Void

    var body: some View {
        let foods = query.count < 2 ? [] : FoodSearch.search(query)
        MarketSheet("Aliment", closeLabel: "Annuler", isTall: true) {
            FieldBox(icon: "search") {
                TextField("ex. riz basmati", text: $query)
                    .focused($focused)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .accessibilityIdentifier("foodSearch")
            }
            if !foods.isEmpty {
                RowCard {
                    ForEach(foods, id: \.code) { food in
                        Button {
                            onPick(food)
                            dismiss()
                        } label: { FoodRow(name: food.name, per100g: food.per100g, highlight: query) }
                            .buttonStyle(PressableStyle())
                            .accessibilityIdentifier("food-\(food.code)")
                    }
                }
            } else if query.count >= 2 {
                EmptyPlate(title: "Rien trouvé", message: Text("Essaie un autre mot.")) { EmptyView() }.padding(.top, 20)
            }
            NoteText("Table Ciqual : plus de 3 000 aliments.").padding(.horizontal, 4)
        } footer: {}
        .onAppear { focused = true }
    }
}
