import ShreddishCore
import SwiftData
import SwiftUI

/// Contenu d'un jour : carte des macros, repas, régénération (US2, US3 ; design « Marché »).
struct DayContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query var profiles: [Profile]
    @Query var allPreferences: [Preferences]
    @Query var members: [HouseholdMember]
    let day: DayPlan
    @State private var confirmRegenerate = false
    /// Repas à remplacer, en attente de confirmation.
    /// Repas à remplacer : feuille « Une envie particulière ? ».
    @State private var mealToReplace: Meal?
    /// Zoom d'une carte de repas vers son détail.
    @Namespace private var mealZoom

    /// Planning en cours, jour d'aujourd'hui ou à venir : remplacer, régénérer (jour passé : repas seulement cochés).
    private var isEditable: Bool { day.plan?.isCurrent == true && day.day >= model.today }
    /// Allergies du foyer (dépend aussi de `members` : une allergie de membre ajoutée redessine la journée).
    private var allergies: [String] {
        Household.allergies(user: allPreferences.first?.allergyList ?? [], members: members)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DayHeroCard(day: day, targets: day.plan?.targets)
                .cascadeIn(0)
            if let plan = day.plan {
                ForEach(plan.prepSessions.filter { $0.dayOffset == day.offset }, id: \.index) { session in
                    PrepSessionBanner(plan: plan, session: session, isToday: day.day == model.today)
                        .cascadeIn(1)
                }
            }
            if let replaced = model.undoableReplacement, replaced.dayID == day.persistentModelID,
               day.meals.contains(where: { $0.persistentModelID == replaced.replacementID }) {
                UndoReplacementCard(name: replaced.previous.name) {
                    MealReplacement.undo(model: model, context: context)
                } dismiss: {
                    model.undoableReplacement = nil
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                SectionTitle(
                    title: "Au menu",
                    trailing: members.isEmpty
                        ? String(localized: "\(Format.cost(day.plannedCostEUR)) la journée")
                        : String(localized: "\(Format.cost(day.plannedCostEUR * Household.portions(members))) pour le foyer")
                )
                ForEach(Array(day.sortedMeals.enumerated()), id: \.element.id) { index, meal in
                    NavigationLink {
                        MealDetailView(meal: meal)
                            .navigationTransition(.zoom(sourceID: meal.id, in: mealZoom))
                    } label: {
                        MealCard(meal: meal, allergies: allergies)
                            .matchedTransitionSource(id: meal.id, in: mealZoom)
                    }
                    .buttonStyle(PressableStyle())
                    .cascadeIn(index + 1)
                    .contextMenu {
                        if isEditable {
                            Button("Remplacer ce repas", systemImage: "arrow.triangle.2.circlepath") { mealToReplace = meal }
                        }
                    }
                }
            }
            if isEditable {
                Button {
                    confirmRegenerate = true
                } label: {
                    Label("Régénérer la journée", systemImage: "arrow.clockwise")
                }
                .buttonStyle(PillButtonStyle(prominent: false))
                .disabled(model.isBusy)
                .accessibilityIdentifier("regenerateDay")
            }
        }
        .sheet(item: $mealToReplace) { meal in
            ReplaceMealSheet(
                mealName: meal.name, type: meal.type, preferences: allPreferences.first,
                replace: { cravings in replace(meal, cravings: cravings) },
                pick: { recipe in
                    // Feuille fermée d'abord : le repas remplacé est supprimé.
                    Task {
                        try? await Task.sleep(for: .milliseconds(450))
                        use(recipe, for: meal)
                    }
                }
            )
        }
        .sheet(isPresented: $confirmRegenerate) {
            RegenerateDaySheet(day: day, today: model.today) { pantry in
                confirmRegenerate = false
                regenerate(pantry: pantry)
            }
        }
    }

    private func regenerate(pantry: [IngredientDTO]) {
        guard let profile = profiles.first, let preferences = allPreferences.first else { return }
        let generator = model.generator
        let context = context
        let day = day
        Task {
            let message = String(localized: "Nouvelle journée en préparation…")
            let queued = day.plan.map { PendingAIAction.regenerateDay(planID: $0.id, dayKey: day.dayKey, pantry: pantry) }
            await model.run(message, recipesIn: context, queued: queued) { () async throws(AIError) -> [ValidationIssue] in
                try await generator.regenerateDay(day, profile: profile, preferences: preferences, pantry: pantry, in: context)
            }
        }
    }

    private func replace(_ meal: Meal, cravings: [Craving]) {
        MealReplacement.run(
            meal: meal, profile: profiles.first, preferences: allPreferences.first, cravings: cravings, model: model,
            context: context
        )
    }

    private func use(_ recipe: SavedRecipe, for meal: Meal) {
        MealReplacement.use(
            recipe, for: meal, profile: profiles.first, preferences: allPreferences.first, model: model, context: context
        )
    }
}

/// Carte verte : kcal prévues et macros face aux cibles.
struct DayHeroCard: View {
    let day: DayPlan
    let targets: NutritionTargets?

    var body: some View {
        let totals = day.plannedTotals
        let deviation = Totals.deviation(totals, targetKcal: Double(targets?.targetKcal ?? 0))
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Prévu ce jour")
                        .font(Theme.text(.footnote, .medium))
                        .foregroundStyle(Theme.muted)
                    Text(Format.kcal(totals.kcal))
                        .font(Theme.display(38, .heavy, relativeTo: .largeTitle))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if targets != nil {
                    Text(Totals.isOffTarget(deviation)
                        ? String(localized: "Hors cible \(Format.percent(deviation, signed: true))")
                        : String(localized: "Dans la cible"))
                        .font(Theme.text(.caption, .bold))
                        .foregroundStyle(Totals.isOffTarget(deviation) ? Theme.tomatoInk : Theme.success)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Totals.isOffTarget(deviation) ? Theme.tomatoSoft : Theme.successSoft,
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                }
            }
            MacroSplitBar(proteinG: totals.proteinG, carbsG: totals.carbsG, fatG: totals.fatG)
            HStack(spacing: 8) {
                MacroTile(
                    title: "Protéines", value: totals.proteinG, target: targets.map { Double($0.proteinG) },
                    palette: Theme.protein
                )
                MacroTile(
                    title: "Glucides", value: totals.carbsG, target: targets.map { Double($0.carbsG) }, palette: Theme.carbs
                )
                MacroTile(title: "Lipides", value: totals.fatG, target: targets.map { Double($0.fatG) }, palette: Theme.fat)
            }
            .fixedSize(horizontal: false, vertical: true)
            DayBadges(day: day, targets: targets)
        }
        .foregroundStyle(Theme.ink)
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Titre sur une ligne, rétréci plutôt que coupé (« Kohlenhydrate » en allemand, grande police) ; tuiles d'une
/// rangée à la même hauteur (`.fixedSize` vertical sur la rangée).
struct MacroTile: View {
    let title: LocalizedStringKey
    let value: Double
    let target: Double?
    let palette: MacroPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.text(.caption, .bold)).foregroundStyle(palette.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(Format.grams(value)).font(Theme.text(.headline, .bold)).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
            if let target {
                Text("cible \(Int(target.rounded()))").font(Theme.text(.caption2, .medium)).foregroundStyle(Theme.muted)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(10)
        .background(palette.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Répartition des calories entre protéines, glucides et lipides (4 / 4 / 9 kcal par gramme).
struct MacroSplitBar: View {
    let proteinG: Double
    let carbsG: Double
    let fatG: Double

    var body: some View {
        let parts = [(proteinG * 4, Theme.protein.bar), (carbsG * 4, Theme.carbs.bar), (fatG * 9, Theme.fat.bar)]
        let total = max(parts.reduce(0) { $0 + $1.0 }, 1)
        GeometryReader { proxy in
            HStack(spacing: 3) {
                ForEach(parts.indices, id: \.self) { index in
                    Capsule()
                        .fill(parts[index].1)
                        .frame(width: max(0, (proxy.size.width - 6) * parts[index].0 / total))
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// Jour de batch cooking (spec 025) : ce que l'on prépare, pour combien de repas, ouvre la session.
struct PrepSessionBanner: View {
    let plan: WeeklyPlan
    let session: PrepSessionDTO
    let isToday: Bool

    var body: some View {
        let meals = plan.days.flatMap(\.meals).filter { $0.prepSessionRef == session.index }.count
        NavigationLink {
            PrepSessionView(plan: plan, session: session.index)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "frying.pan.fill")
                    .font(Theme.text(.title3, .semibold))
                    .foregroundStyle(Theme.wheatInk)
                    .frame(width: 44, height: 44)
                    .background(Theme.wheat, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isToday ? "Batch cooking aujourd'hui" : "Batch cooking ce jour")
                        .font(Theme.text(.caption, .bold))
                        .foregroundStyle(Theme.wheatInk)
                    Text(session.title)
                        .font(Theme.text(.subheadline, .semibold))
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading)
                    Text("\(meals) repas préparés · \(Format.shortDuration(session.displayDuration))")
                        .font(Theme.text(.caption))
                        .foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(Theme.text(.footnote, .semibold))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            .card(padding: 12)
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("prepSessionBanner")
    }
}

/// Carte d'un repas : icône, heure, nom, kcal, durée, coût.
struct MealCard: View {
    let meal: Meal
    /// Allergies du foyer : plat en conflit signalé (allergie ajoutée après la génération, plat modifié).
    var allergies: [String] = []

    var body: some View {
        // Repas supprimé avec son planning : la carte peut être redessinée une fois avant de disparaître ; ses données
        // ne sont plus lisibles (SwiftData s'arrête sur une propriété non chargée).
        if meal.isDeleted || meal.modelContext == nil {
            Color.clear.frame(height: 0)
        } else {
            card
        }
    }

    private var card: some View {
        HStack(spacing: 12) {
            MealTile(type: meal.type)
            VStack(alignment: .leading, spacing: 2) {
                Text([meal.time, meal.type.label].compactMap(\.self).joined(separator: " · "))
                    .font(Theme.text(.caption, .semibold))
                    .foregroundStyle(meal.type.tileColors.ink)
                Text(meal.name)
                    .font(Theme.text(.subheadline, .semibold))
                    .foregroundStyle(meal.status == .skipped ? Theme.muted : Theme.ink)
                    .strikethrough(meal.status == .skipped)
                    .multilineTextAlignment(.leading)
                Text("\(Format.kcal(meal.kcal)) · \(meal.prepMinutes) min · \(Format.cost(meal.costEUR))")
                    .font(Theme.text(.caption))
                    .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            if AllergyGuard.conflict(in: meal.dto, allergies: allergies) != nil {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.tomato)
                    .accessibilityLabel("Allergène possible")
            }
            switch meal.status {
            case .eaten:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Theme.success)
                    .accessibilityLabel("Mangé")
            case .skipped:
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(Theme.muted)
                    .accessibilityLabel("Sauté")
            case .planned:
                EmptyView()
            }
        }
        .padding(10)
        .padding(.trailing, 2)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Remplacement d'un repas, partagé entre la journée et le détail du repas.
@MainActor
enum MealReplacement {
    /// `showResult` : remplacement demandé depuis la fiche du repas, la fiche du nouveau repas s'ouvre ensuite.
    static func run(
        meal: Meal, profile: Profile?, preferences: Preferences?, cravings: [Craving] = [], showResult: Bool = false,
        model: AppModel, context: ModelContext
    ) {
        guard let profile, let preferences, let day = meal.day else { return }
        let generator = model.generator
        let order = meal.order
        var previous = ReplacedMeal(
            dayID: day.persistentModelID, previous: meal.dto, status: meal.status, eatenFraction: meal.eatenFraction,
            statusChangedAt: meal.statusChangedAt
        )
        let queued = day.plan.map {
            PendingAIAction.replaceMeal(
                planID: $0.id, dayKey: day.dayKey, order: order, name: meal.name, cravings: cravings.isEmpty ? nil : cravings
            )
        }
        Task {
            var replaced = false
            let message = String(localized: "Recherche d'une alternative…")
            await model.run(message, recipesIn: context, queued: queued) { () async throws(AIError) -> [ValidationIssue] in
                let warnings = try await generator.replaceMeal(
                    meal, profile: profile, preferences: preferences, cravings: cravings, in: context
                )
                replaced = true
                return warnings
            }
            guard replaced else { return }
            // Nouveau repas au même rang, juste après le remplacement.
            previous.replacementID = day.meals.first { $0.order == order }?.persistentModelID
            model.undoableReplacement = previous
            if showResult { open(MealRef(dayKey: day.dayKey, order: order), model: model) }
        }
    }

    /// Recette sauvegardée à la place du repas (« Une envie particulière ? »), sans IA ; annulable comme un remplacement.
    static func use(
        _ recipe: SavedRecipe, for meal: Meal, profile: Profile?, preferences: Preferences?, showResult: Bool = false,
        model: AppModel, context: ModelContext
    ) {
        guard let profile, let preferences, !meal.isDeleted, let day = meal.day, !model.isBusy else { return }
        let order = meal.order
        var previous = ReplacedMeal(
            dayID: day.persistentModelID, previous: meal.dto, status: meal.status, eatenFraction: meal.eatenFraction,
            statusChangedAt: meal.statusChangedAt
        )
        do {
            let warnings = try model.generator.placeRecipe(
                recipe.dto, replacing: meal, profile: profile, preferences: preferences, in: context
            )
            model.warningMessage = AppModel.describe(warnings)
            previous.replacementID = day.meals.first { $0.order == order }?.persistentModelID
            model.undoableReplacement = previous
            if showResult { open(MealRef(dayKey: day.dayKey, order: order), model: model) }
            // Étapes à réécrire si les quantités ont trop changé (au retour du réseau sinon).
            model.recipes.fillMissing(in: context)
        } catch {
            model.errorMessage = error.userMessage
        }
    }

    /// Fiche du nouveau repas, une fois la fiche remplacée refermée (navigation finie : jamais deux en même temps).
    private static func open(_ ref: MealRef, model: AppModel) {
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            model.deepLink = .meal(ref)
        }
    }

    /// Remet le repas d'avant le dernier remplacement, recette et statut compris.
    static func undo(model: AppModel, context: ModelContext) {
        guard let replaced = model.undoableReplacement else { return }
        model.undoableReplacement = nil
        guard let day = context.model(for: replaced.dayID) as? DayPlan,
              let current = day.meals.first(where: { $0.persistentModelID == replaced.replacementID }),
              let restored = try? PlanStore.replaceMeal(current, with: replaced.previous, in: context) else { return }
        restored.status = replaced.status
        restored.eatenFraction = replaced.eatenFraction
        restored.statusChangedAt = replaced.statusChangedAt
        try? context.save()
    }

    /// « Remplacer ce repas » ou « Remplacer les 3 repas ».
    static func label(count: Int) -> String {
        count == 1 ? String(localized: "Remplacer ce repas") : String(localized: "Remplacer les \(count) repas")
    }

    /// Remplace un à un les repas qui contiennent un aliment banni.
    static func runAll(meals: [Meal], profile: Profile?, preferences: Preferences?, model: AppModel, context: ModelContext) {
        guard let profile, let preferences, !meals.isEmpty else { return }
        let generator = model.generator
        let total = meals.count
        Task {
            await model.run(String(localized: "Remplacement de \(total) repas…")) { () async throws(AIError) -> [ValidationIssue] in
                var warnings: [ValidationIssue] = []
                for (index, meal) in meals.enumerated() where !meal.isDeleted && meal.day != nil {
                    model.busyMessage = String(localized: "Remplacement du repas \(index + 1) sur \(total)…")
                    warnings += try await generator.replaceMeal(meal, profile: profile, preferences: preferences, in: context)
                }
                return warnings
            }
        }
    }
}
