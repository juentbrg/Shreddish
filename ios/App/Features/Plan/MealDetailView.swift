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
    @State private var reporting = false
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
            carbsG: meal.carbsG, fatG: meal.fatG, foods: meal.ingredients,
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
            }
            prepSessionLink
            riceLeftoverNote
        } ingredients: { ready in
            ingredients(ready)
        } pending: {
            pendingRecipe
        } bottom: {
            actions
        }
        .onDisappear(perform: runAfterClose)
        .sheet(isPresented: $editing) {
            MealEditView(meal: meal.dto) { dto in try? PlanStore.updateMeal(meal, with: dto, in: context) }
        }
        .sheet(isPresented: $reporting) {
            ReportMealSheet(meal: meal.dto, replace: canReplace ? { confirmReplace = true } : nil)
        }
        .sheet(isPresented: $confirmReplace, onDismiss: closeAfterReplaceSheet) {
            ReplaceMealSheet(
                mealName: meal.name, type: meal.type, preferences: allPreferences.first,
                replace: { cravings in afterClose = .idea(cravings) },
                pick: { recipe in afterClose = .recipe(recipe) }
            )
        }
        .sheet(isPresented: Binding(get: { banned != nil }, set: { if !$0 { banned = nil } })) { bannedSheet }
        .toolbar {
            if meal.day?.plan?.isCurrent == true {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { editing = true } label: { BarLabel(title: "Modifier", icon: "pen") }
                        .tint(Theme.ink)
                        .disabled(meal.needsRecipe)
                        .accessibilityIdentifier("editMeal")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                let isSaved = savedRecipes.contains { RecipeBook.key($0.name) == RecipeBook.key(meal.name) }
                Button { RecipeBook.toggle(meal.dto, at: model.clock.now, in: context) } label: {
                    BarLabel(
                        title: isSaved ? "Retirer des recettes" : "Sauvegarder la recette", icon: isSaved ? "bookf" : "book", tint: Theme.accent
                    )
                    .phaseAnimator([1.0, 1.35, 1.0], trigger: isSaved) { view, scale in view.scaleEffect(scale) } animation: { _ in Motion.snappy }
                }
                .disabled(meal.needsRecipe)
                .sensoryFeedback(.success, trigger: isSaved) { _, saved in saved }
                .accessibilityIdentifier("saveRecipe")
            }
        }
    }

    /// Même règle partout : pas encore mangé ni sauté, planning en cours, jour d'aujourd'hui ou à venir.
    private var canReplace: Bool {
        guard meal.status == .planned, meal.day?.plan?.isCurrent == true, let day = meal.day?.day else { return false }
        return day >= model.today
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 10) {
            if canReplace {
                Button { confirmReplace = true } label: { IconText("Remplacer ce repas", icon: "swap") }
                    .buttonStyle(.market(.card))
                    .disabled(model.isBusy)
                    .accessibilityIdentifier("replaceMeal")
                if model.canReportMeals {
                    RoundButton("Signaler ce repas", icon: "flag", side: 56) { reporting = true }.accessibilityIdentifier("reportMeal")
                }
            } else if model.canReportMeals {
                Button { reporting = true } label: { IconText("Signaler ce repas", icon: "flag") }
                    .buttonStyle(.market(.card))
                    .accessibilityIdentifier("reportMeal")
            }
        }
        .padding(.top, 4)
    }

    /// Aliment tout juste banni : repas à venir qui en contiennent, à remplacer d'un coup.
    private var bannedSheet: some View {
        let count = bannedMeals.count
        let note = count == 0 ? Text(verbatim: "") : Text(verbatim: "\n") + Text("\(count) repas à venir en contiennent.")
        return ConfirmSheet(
            glyph: .food(FoodArt.art(for: banned ?? "")), title: Text("« \(banned ?? "") » banni"),
            message: Text("Plus jamais proposé dans tes plannings. Tu le retrouves dans Préférences repas.") + note,
            confirm: count == 0 ? "OK" : "\(MealReplacement.label(count: count))", cancel: count == 0 ? nil : "Plus tard"
        ) {
            guard count > 0, !model.isBusy else { return }
            MealReplacement.runAll(
                meals: bannedMeals, profile: profiles.first, preferences: allPreferences.first, model: model, context: context
            )
            if bannedMeals.contains(where: { $0.persistentModelID == meal.persistentModelID }) { dismiss() }
        }
    }

    /// Spec 025, FR-2507 : repas préparé en session, étapes du jour J ; la session s'ouvre d'ici.
    @ViewBuilder private var prepSessionLink: some View {
        if let ref = meal.prepSessionRef, let plan = meal.day?.plan,
           let session = plan.prepSessions.first(where: { $0.index == ref }) {
            NavigationLink {
                PrepSessionView(plan: plan, session: ref)
            } label: {
                MarketRow(title: Text("Préparé pendant « \(session.title) »").font(Theme.text(.subheadline, .semibold)), minHeight: 44) {
                    FoodImage("casserole", size: 36)
                } trailing: { RowChevron() }
                .softCard(Theme.leaf, padding: 12)
            }
            .buttonStyle(PressableStyle())
            .accessibilityIdentifier("openPrepSession")
        }
    }

    /// Spec 033 : riz cuit une fois pour deux repas qui se suivent (FR-3307, quantités du foyer), riz d'un repas de batch
    /// cooking cuit le jour même (FR-3313).
    @ViewBuilder private var riceLeftoverNote: some View {
        if let text = riceLeftoverText {
            HStack(alignment: .top, spacing: 12) {
                FoodImage("riz", size: 38)
                Text(text).font(Theme.text(.subheadline)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .softCard(Theme.fat, padding: 14)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("riceLeftover")
        }
    }

    private var riceLeftoverText: String? {
        RiceLeftoverText.meal(meal, portions: Household.portions(members))
    }

    @ViewBuilder private func ingredients(_ ready: Binding<Set<Int>>) -> some View {
        let portions = Household.portions(members)
        VStack(alignment: .leading, spacing: 14) {
            if !members.isEmpty {
                SegmentBar(options: [
                    .init(false, "Ma portion"), .init(true, "Foyer · \(Format.portion(portions))"),
                ], selection: $forHousehold)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Quantités")
                .accessibilityIdentifier("householdQuantities")
            }
            IngredientGrid(
                ingredients: forHousehold ? Household.scaled(meal.ingredients, portions: portions) : meal.ingredients,
                owned: owned, ready: ready
            ) { food in
                guard let preferences = allPreferences.first else { return }
                preferences.ban(food)
                try? context.save()
                bannedMeals = PlanStore.upcomingMeals(containing: food, from: model.today, in: context)
                banned = food
            }
        }
    }

    /// Recette pas encore rédigée : demandée en priorité (spec 010).
    private var pendingRecipe: some View {
        let isPreparing = model.recipes.isPreparing(meal)
        return VStack(spacing: 8) {
            if isPreparing {
                FoodImage("toque", size: 92).modifier(Sway())
                Text("Recette en préparation…").font(Theme.display(20, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                NoteText("Elle s'écrit en arrière-plan.")
            } else {
                FoodImage("casserole", size: 92)
                Text("Recette indisponible pour l'instant.").font(Theme.display(20, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                Button {
                    // Accord retiré : redemandé, la recette part ensuite.
                    if AIConsent.isGranted { model.recipes.prioritize(meal, in: context) } else { model.needsAIConsent = true }
                } label: { IconText("Réessayer", icon: "refresh") }
                    .buttonStyle(.market(.calm))
                    .padding(.top, 8)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .marketCard(padding: 22)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pendingRecipe")
        .task { model.recipes.prioritize(meal, in: context) }
    }
}

/// Ingrédients d'un repas : tuiles à cocher pour la mise en place (dessin, quantité, nom, prix).
struct IngredientGrid: View {
    let ingredients: [IngredientDTO]
    let owned: [String]
    /// Ingrédients sortis (mise en place), le temps de la page.
    @Binding var ready: Set<Int>
    /// Bannir un ingrédient (appui long) ; `nil` : pas de menu.
    var onBan: ((String) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ready.isEmpty ? "Touche ce que tu as sorti." : "\(ready.count) sur \(ingredients.count) sortis")
                .font(Theme.text(.subheadline, .bold))
                .foregroundStyle(ready.isEmpty ? Theme.muted : Theme.ink)
                .contentTransition(.numericText())
                .padding(.horizontal, 4)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10, alignment: .top)], spacing: 10) {
                ForEach(Array(ingredients.enumerated()), id: \.offset) { index, ingredient in tile(index, ingredient) }
            }
            if onBan != nil { NoteText("Appui long sur un ingrédient pour ne plus jamais le voir dans tes plannings.").padding(.horizontal, 4) }
        }
        .sensoryFeedback(.selection, trigger: ready)
    }

    private func tile(_ index: Int, _ ingredient: IngredientDTO) -> some View {
        let isOwned = AIOutputValidator.isOwnedSupplement(ingredient.name, owned: owned)
        let isReady = ready.contains(index)
        let quantity = WholeProduce.pieces(of: ingredient).map(Format.pieces)
            ?? Format.quantity(ingredient.quantity, unit: ingredient.measureUnit ?? .g)
        return Button {
            withAnimation(Motion.snappy) {
                if isReady { ready.remove(index) } else { ready.insert(index) }
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .top) {
                    FoodImage(FoodArt.art(for: ingredient.name, aisle: ingredient.aisle), size: 50)
                    Spacer(minLength: 0)
                    CheckCircle(isOn: isReady)
                }
                .padding(.bottom, 6)
                Text(quantity).font(Theme.display(22, .heavy, relativeTo: .title3)).foregroundStyle(Theme.ink)
                Text(ingredient.name).font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Text(isOwned ? String(localized: "possédé") : Format.cost(ingredient.costEur))
                    .font(Theme.text(.footnote)).foregroundStyle(isOwned ? Theme.leaf.ink : Theme.muted)
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 150, maxHeight: .infinity, alignment: .topLeading)
            .background { RoundedRectangle(cornerRadius: 24, style: .continuous).fill(isReady ? Theme.leaf.soft : Theme.card).marketShadow() }
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(SpringPressStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isReady ? .isSelected : [])
        .contextMenu {
            if let onBan {
                Button("Ne plus jamais proposer", systemImage: "nosign", role: .destructive) { onBan(ingredient.name) }
            }
        }
        .accessibilityActions {
            if let onBan { Button("Ne plus jamais proposer") { onBan(ingredient.name) } }
        }
    }
}

/// Étapes d'une recette : frise à cocher, étape en cours mise en avant (repas et recettes sauvegardées).
struct RecipeSteps: View {
    let steps: [String]
    @Binding var done: Set<Int>

    var body: some View {
        let current = steps.indices.first { !done.contains($0) }
        VStack(alignment: .leading, spacing: 14) {
            Text(done.isEmpty ? "Touche une étape une fois faite." : "\(done.count) sur \(steps.count) faites")
                .font(Theme.text(.subheadline, .bold))
                .foregroundStyle(done.isEmpty ? Theme.muted : Theme.ink)
                .padding(.horizontal, 4)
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
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("recipeSteps")
        }
        .sensoryFeedback(.success, trigger: done.count == steps.count && !steps.isEmpty) { _, finished in finished }
    }
}
