import ShreddishCore
import SwiftData
import SwiftUI

/// Détail d'un repas : ingrédients, étapes une par une ou toutes, temps, coût, macros (FR-010, design « Marché »).
struct MealDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query var profiles: [Profile]
    @Query var allPreferences: [Preferences]
    let meal: Meal
    @Query var savedRecipes: [SavedRecipe]
    @Query var members: [HouseholdMember]
    /// Quantités pour tout le foyer plutôt que pour ta portion (spec 017).
    @State private var forHousehold = false
    @State private var editing = false
    /// « Remplacer ce repas » : feuille « Une envie particulière ? » avant de remplacer (repas déjà cuisiné, appui
    /// involontaire).
    @State private var confirmReplace = false
    /// Aliment tout juste banni : propose de remplacer ce repas.
    @State private var banned: String?
    /// Repas à venir qui contiennent l'aliment tout juste banni (celui-ci compris).
    @State private var bannedMeals: [Meal] = []
    /// Remplacement ou annulation lancé une fois la fiche refermée (feuille fermée, puis navigation finie) : ce repas
    /// est supprimé, jamais lu ensuite.
    @State private var afterClose: AfterClose?

    private enum AfterClose {
        case idea([Craving])
        case recipe(SavedRecipe)
        case undo
    }

    private var owned: [String] { allPreferences.first?.supplementList ?? [] }

    /// Feuille « Une envie particulière ? » fermée sur un choix : la fiche se referme à son tour, le remplacement suit
    /// (`runAfterClose`, à la fin de la navigation).
    private func closeAfterReplaceSheet() {
        if afterClose != nil { dismiss() }
    }

    /// Fiche refermée (navigation finie) : remplacement ou annulation demandé, fiche du nouveau repas ouverte ensuite
    /// plutôt qu'un retour à la semaine.
    private func runAfterClose() {
        guard let action = afterClose else { return }
        afterClose = nil
        let profile = profiles.first, preferences = allPreferences.first
        switch action {
        case .idea(let cravings):
            MealReplacement.run(
                meal: meal, profile: profile, preferences: preferences, cravings: cravings, showResult: true,
                model: model, context: context
            )
        case .recipe(let recipe):
            MealReplacement.use(
                recipe, for: meal, profile: profile, preferences: preferences, showResult: true, model: model,
                context: context
            )
        case .undo:
            MealReplacement.undo(model: model, context: context)
        }
    }

    var body: some View {
        RecipePage(
            type: meal.type, subtitle: [meal.type.label, meal.time].compactMap(\.self).joined(separator: " · "),
            name: meal.name, minutes: meal.prepMinutes, costEur: meal.costEUR, kcal: meal.kcal, proteinG: meal.proteinG,
            carbsG: meal.carbsG, fatG: meal.fatG, ingredientCount: meal.ingredients.count,
            steps: meal.needsRecipe ? [] : meal.steps
        ) {
            // Fiche ouverte après « Autre idée » : l'ancien repas peut être remis d'ici, comme depuis la semaine.
            if let replaced = model.undoableReplacement, replaced.replacementID == meal.persistentModelID {
                UndoReplacementCard(name: replaced.previous.name) {
                    // Fiche fermée d'abord : ce repas est supprimé par l'annulation, jamais lu ensuite.
                    afterClose = .undo
                    dismiss()
                } dismiss: {
                    model.undoableReplacement = nil
                }
            }
            if let conflict = AllergyGuard.conflict(in: meal.dto, preferences: allPreferences.first) {
                AllergyWarning(conflict: conflict)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            prepSessionLink
            riceLeftoverNote
        } ingredients: {
            ingredients
        } pending: {
            pendingRecipe
        } bottom: {
            // Même règle que « Remplacer ce repas » : planning en cours, jour d'aujourd'hui ou à venir.
            if meal.day?.plan?.isCurrent == true, let day = meal.day?.day, day >= model.today {
                Button {
                    confirmReplace = true
                } label: {
                    Label("Remplacer ce repas", systemImage: "arrow.triangle.2.circlepath")
                }
                .accessibilityIdentifier("replaceMeal")
                .buttonStyle(PillButtonStyle(prominent: false))
                .disabled(model.isBusy)
                .sheet(isPresented: $confirmReplace, onDismiss: closeAfterReplaceSheet) {
                    ReplaceMealSheet(
                        mealName: meal.name, type: meal.type, preferences: allPreferences.first,
                        replace: { cravings in afterClose = .idea(cravings) },
                        pick: { recipe in afterClose = .recipe(recipe) }
                    )
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
            }
        }
        .onDisappear(perform: runAfterClose)
        .sheet(isPresented: $editing) {
            MealEditView(meal: meal.dto) { dto in try? PlanStore.updateMeal(meal, with: dto, in: context) }
        }
        .toolbar {
            if meal.day?.plan?.isCurrent == true {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Modifier", systemImage: "pencil") { editing = true }
                        .disabled(meal.needsRecipe)
                        .accessibilityIdentifier("editMeal")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                let isSaved = savedRecipes.contains { RecipeBook.key($0.name) == RecipeBook.key(meal.name) }
                Button(isSaved ? String(localized: "Retirer des recettes") : String(localized: "Sauvegarder la recette"),
                    systemImage: isSaved ? "bookmark.fill" : "bookmark") {
                    RecipeBook.toggle(meal.dto, at: model.clock.now, in: context)
                }
                .disabled(meal.needsRecipe)
                .symbolEffect(.bounce, value: isSaved)
                .sensoryFeedback(.success, trigger: isSaved) { _, saved in saved }
                .accessibilityIdentifier("saveRecipe")
            }
        }
    }

    /// Spec 025, FR-2507 : repas préparé en session, étapes du jour J ; la session s'ouvre d'ici.
    @ViewBuilder private var prepSessionLink: some View {
        if let ref = meal.prepSessionRef, let plan = meal.day?.plan,
           let session = plan.prepSessions.first(where: { $0.index == ref }) {
            NavigationLink {
                PrepSessionView(plan: plan, session: ref)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "frying.pan.fill")
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: 32, height: 32)
                        .background(Theme.wheatInk, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text("Préparé pendant « \(session.title) »")
                        .font(Theme.text(.footnote, .semibold))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(Theme.text(.caption, .bold)).foregroundStyle(Theme.muted)
                }
                .padding(10)
                .background(Theme.wheat, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(PressableStyle())
            .accessibilityIdentifier("openPrepSession")
        }
    }

    /// Spec 033, FR-3307 : riz cuit une fois pour deux repas qui se suivent (quantités du foyer).
    @ViewBuilder private var riceLeftoverNote: some View {
        if let text = riceLeftoverText {
            Label(text, systemImage: "takeoutbag.and.cup.and.straw")
                .font(Theme.text(.footnote))
                .foregroundStyle(Theme.ink)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityIdentifier("riceLeftover")
        }
    }

    private var riceLeftoverText: String? {
        guard meal.ingredients.contains(where: { RigidStarch.kind(of: $0) == .rice }), let day = meal.day, let plan = day.plan,
              let index = day.sortedMeals.firstIndex(where: { $0 === meal }) else { return nil }
        let days = plan.sortedDays
        func label(_ offset: Int, _ position: Int) -> String? {
            guard let other = days.first(where: { $0.offset == offset }), other.sortedMeals.indices.contains(position) else { return nil }
            return "\(Format.weekdayName(other.day)) \(RecipeGenerator.mealPart(other.sortedMeals[position].type))"
        }
        let portions = Household.portions(members)
        for pair in RigidStarch.leftovers(in: days.map(\.dto)) {
            if pair.cookDay == day.offset, pair.cookIndex == index, let other = label(pair.reuseDay, pair.reuseIndex) {
                let extra = Format.quantity((pair.reuseRawG * portions).rounded(), unit: .g)
                let total = Format.quantity(((pair.cookRawG + pair.reuseRawG) * portions).rounded(), unit: .g)
                return String(localized: """
                    Restes prévus : cuis aussi le riz de \(other) (\(extra) cru, \(total) en tout). Refroidis le surplus en moins \
                    d'1 h, garde-le au réfrigérateur et mange-le dans les 24 h, réchauffé une seule fois.
                    """)
            }
            if pair.reuseDay == day.offset, pair.reuseIndex == index, let other = label(pair.cookDay, pair.cookIndex) {
                return String(localized: "Riz cuit en plus \(other) ? Réchauffe-le bien chaud à cœur, une seule fois, au lieu d'en cuire.")
            }
        }
        return nil
    }

    @ViewBuilder private var ingredients: some View {
        let portions = Household.portions(members)
        if !members.isEmpty {
            FittingPicker(title: "Quantités", selection: $forHousehold) {
                Text("Ma portion").tag(false)
                Text("Foyer · \(Format.portion(portions))").tag(true)
            }
            .padding(.horizontal, 20)
            .accessibilityIdentifier("householdQuantities")
        }
        IngredientGrid(
            ingredients: forHousehold ? Household.scaled(meal.ingredients, portions: portions) : meal.ingredients,
            owned: owned
        ) { food in
            guard let preferences = allPreferences.first else { return }
            preferences.ban(food)
            try? context.save()
            bannedMeals = PlanStore.upcomingMeals(containing: food, from: model.today, in: context)
            banned = food
        }
        .alert(
            String(localized: "« \(banned ?? "") » banni"),
            isPresented: Binding(get: { banned != nil }, set: { if !$0 { banned = nil } })
        ) {
            if !bannedMeals.isEmpty {
                Button(MealReplacement.label(count: bannedMeals.count)) {
                    MealReplacement.runAll(
                        meals: bannedMeals, profile: profiles.first, preferences: allPreferences.first, model: model, context: context
                    )
                    if bannedMeals.contains(where: { $0.persistentModelID == meal.persistentModelID }) { dismiss() }
                }
                .disabled(model.isBusy)
                Button("Plus tard", role: .cancel) {}
            } else {
                Button("OK", role: .cancel) {}
            }
        } message: {
            Text("Plus jamais proposé dans tes plannings. Tu le retrouves dans Préférences repas.")
        }
    }

    /// Recette pas encore rédigée : demandée en priorité (spec 010).
    private var pendingRecipe: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if model.recipes.isPreparing(meal) { ProgressView() }
                Text(model.recipes.isPreparing(meal)
                    ? String(localized: "Recette en préparation…")
                    : String(localized: "Recette indisponible pour l'instant."))
                    .font(Theme.text(.body))
                    .foregroundStyle(Theme.muted)
                if !model.recipes.isPreparing(meal) {
                    Spacer()
                    Button("Réessayer") { model.recipes.prioritize(meal, in: context) }
                        .font(Theme.text(.subheadline, .semibold))
                }
            }
            .card()
            .accessibilityIdentifier("pendingRecipe")
        }
        .padding(.horizontal, 20)
        .task { model.recipes.prioritize(meal, in: context) }
    }
}

/// Répartition des kcal entre protéines, glucides et lipides : barre segmentée et grammes.
struct MacroSplit: View {
    let proteinG: Double
    let carbsG: Double
    let fatG: Double

    private struct Part {
        let name: String
        let grams: Double
        let kcal: Double
        let palette: MacroPalette
    }

    var body: some View {
        let parts = [
            Part(name: String(localized: "Protéines"), grams: proteinG, kcal: proteinG * 4, palette: Theme.protein),
            Part(name: String(localized: "Glucides"), grams: carbsG, kcal: carbsG * 4, palette: Theme.carbs),
            Part(name: String(localized: "Lipides"), grams: fatG, kcal: fatG * 9, palette: Theme.fat),
        ]
        let total = max(parts.reduce(0) { $0 + $1.kcal }, 1)
        let shares = Format.percentShares(parts.map(\.kcal))
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { proxy in
                HStack(spacing: 3) {
                    ForEach(parts.indices, id: \.self) { index in
                        Capsule()
                            .fill(parts[index].palette.bar)
                            .frame(width: max(6, (proxy.size.width - 6) * parts[index].kcal / total))
                    }
                }
            }
            .frame(height: 8)
            HStack(spacing: 6) {
                ForEach(parts.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Format.grams(parts[index].grams))
                            .font(Theme.text(.subheadline, .bold).monospacedDigit())
                            .foregroundStyle(parts[index].palette.ink)
                        Text("\(parts[index].name) · \(Format.percent(Double(shares[index]) / 100))")
                            .font(Theme.text(.caption2, .semibold))
                            .foregroundStyle(Theme.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Protéines \(Format.grams(proteinG)) · Glucides \(Format.grams(carbsG)) · Lipides \(Format.grams(fatG))"))
    }
}

/// Ingrédients d'un repas : liste à cocher pour la mise en place (pastille du rayon, quantité, prix).
struct IngredientGrid: View {
    let ingredients: [IngredientDTO]
    let owned: [String]
    /// Bannir un ingrédient (appui long) ; `nil` : pas de menu.
    var onBan: ((String) -> Void)?
    /// Ingrédients sortis (mise en place), le temps de la page.
    @State private var ready: Set<Int> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                ForEach(Array(ingredients.enumerated()), id: \.offset) { index, ingredient in
                    row(index, ingredient)
                    if index < ingredients.count - 1 {
                        Divider().overlay(Theme.line).padding(.leading, 44)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            if !ready.isEmpty {
                Text("\(ready.count) sur \(ingredients.count) sortis")
                    .font(Theme.text(.caption, .bold))
                    .foregroundStyle(Theme.success)
            }
            if onBan != nil {
                Text("Touche un ingrédient une fois sorti. Appui long pour ne plus jamais le voir dans tes plannings.")
                    .font(Theme.text(.caption))
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 20)
        .sensoryFeedback(.selection, trigger: ready)
    }

    private func row(_ index: Int, _ ingredient: IngredientDTO) -> some View {
        let isOwned = AIOutputValidator.isOwnedSupplement(ingredient.name, owned: owned)
        let isReady = ready.contains(index)
        let quantity = WholeProduce.pieces(of: ingredient).map(Format.pieces)
            ?? Format.quantity(ingredient.quantity, unit: ingredient.measureUnit ?? .g)
        return Button {
            withAnimation(Motion.snappy) {
                if isReady { ready.remove(index) } else { ready.insert(index) }
            }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().strokeBorder(isReady ? Theme.success : Theme.line, lineWidth: 2)
                    if isReady {
                        Circle().fill(Theme.success)
                        Image(systemName: "checkmark").font(Theme.text(.caption2, .heavy)).foregroundStyle(.white)
                    } else {
                        Circle().fill(AisleClassifier.corrected(name: ingredient.name, aisle: ingredient.aisle).dotColor)
                            .frame(width: 8, height: 8)
                    }
                }
                .frame(width: 26, height: 26)
                Text(ingredient.name)
                    .font(Theme.text(.subheadline, .semibold))
                    .foregroundStyle(isReady ? Theme.muted : Theme.ink)
                    .strikethrough(isReady)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 1) {
                    Text(quantity)
                        .font(Theme.text(.subheadline, .bold).monospacedDigit())
                        .foregroundStyle(isReady ? Theme.muted : Theme.ink)
                    Text(isOwned ? String(localized: "possédé") : Format.cost(ingredient.costEur))
                        .font(Theme.text(.caption2).monospacedDigit())
                        .foregroundStyle(isOwned ? Theme.success : Theme.muted)
                }
            }
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isReady ? .isSelected : [])
        .contextMenu {
            if let onBan {
                Button("Ne plus jamais proposer", systemImage: "nosign", role: .destructive) { onBan(ingredient.name) }
            }
        }
        .accessibilityAction(named: "Ne plus jamais proposer") { onBan?(ingredient.name) }
    }
}

/// Étapes d'une recette : frise à cocher, étape en cours mise en avant (repas et recettes sauvegardées).
struct RecipeSteps: View {
    let steps: [String]
    @Binding var done: Set<Int>

    var body: some View {
        let current = steps.indices.first { !done.contains($0) }
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    TimelineStep(
                        number: index + 1, text: step, isDone: done.contains(index), isCurrent: index == current,
                        isLast: index == steps.count - 1
                    ) {
                        withAnimation(Motion.snappy) {
                            if done.contains(index) { done.remove(index) } else { done.insert(index) }
                        }
                    }
                }
            }
            .card(padding: 16, radius: 24)
            .accessibilityIdentifier("recipeSteps")
            Text(done.isEmpty ? "Touche une étape une fois faite." : "\(done.count) sur \(steps.count) faites")
                .font(Theme.text(.caption, done.isEmpty ? .regular : .bold))
                .foregroundStyle(done.isEmpty ? Theme.muted : Theme.success)
        }
        .padding(.horizontal, 20)
        .sensoryFeedback(.success, trigger: done.count == steps.count && !steps.isEmpty) { _, finished in finished }
    }
}

/// Mode cuisine : une étape à la fois en grand, au doigt ou aux boutons ; écran gardé allumé.
struct CookingModeView: View {
    let steps: [String]
    let title: String
    let start: Int
    /// Étapes passées, cochées dans la frise au retour.
    let onClose: (Set<Int>) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var scrolledStep: Int?
    @State private var step = 0

    var body: some View {
        let count = steps.count
        let index = min(step, max(count - 1, 0))
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Étape \(index + 1) sur \(count)")
                        .font(Theme.text(.footnote, .bold))
                        .foregroundStyle(Theme.accent)
                    if !title.isEmpty {
                        Text(title)
                            .font(Theme.display(20, .heavy, relativeTo: .title3))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(2)
                    }
                }
                Spacer()
                Button("Fermer", systemImage: "xmark") { close(upTo: index) }
                    .labelStyle(.iconOnly)
                    .font(Theme.text(.headline, .bold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .background(Theme.card, in: Circle())
                    .accessibilityIdentifier("closeCookingMode")
            }
            HStack(spacing: 6) {
                ForEach(steps.indices, id: \.self) { dot in
                    Capsule()
                        .fill(dot <= index ? Theme.accent : Theme.line)
                        .frame(height: 5)
                }
            }
            .accessibilityHidden(true)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(steps.indices, id: \.self) { position in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 14) {
                                Text("\(position + 1)")
                                    .font(Theme.display(72, .heavy, relativeTo: .largeTitle))
                                    .foregroundStyle(Theme.accent.opacity(0.25))
                                    .accessibilityHidden(true)
                                Text(steps[position])
                                    .font(Theme.display(26, .semibold, relativeTo: .title))
                                    .foregroundStyle(Theme.ink)
                                    .lineSpacing(6)
                            }
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .padding(22)
                        }
                        .scrollIndicators(.hidden)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .containerRelativeFrame(.horizontal) { width, _ in width - 40 }
                        .id(position)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $scrolledStep)
            .contentMargins(.horizontal, 20, for: .scrollContent)
            .padding(.horizontal, -20)
            .onChange(of: scrolledStep) { _, new in step = new ?? 0 }
            .accessibilityIdentifier("currentStep")
            HStack(spacing: 10) {
                Button("Précédente") { go(to: index - 1) }
                    .buttonStyle(PillButtonStyle(prominent: false))
                    .disabled(index == 0)
                Button(index == count - 1 ? String(localized: "Terminé") : String(localized: "Étape suivante")) {
                    if index == count - 1 { close(upTo: count) } else { go(to: index + 1) }
                }
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("nextStep")
            }
        }
        .padding(20)
        .paperBackground()
        .motion(value: step)
        .onAppear {
            step = start
            scrolledStep = start
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func go(to target: Int) {
        guard steps.indices.contains(target) else { return }
        withAnimation(Motion.snappy) { scrolledStep = target }
    }

    /// Étapes avant `upTo` comptées comme faites.
    private func close(upTo: Int) {
        onClose(Set(0..<min(upTo, steps.count)))
        dismiss()
    }
}

/// Pastilles sur plusieurs lignes si besoin.
struct FlowPills: View {
    let items: [String]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { pills }
            VStack(alignment: .leading, spacing: 8) { pills }
        }
    }

    @ViewBuilder private var pills: some View {
        ForEach(items, id: \.self) { InfoPill(text: $0) }
    }
}
