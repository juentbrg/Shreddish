import ShreddishCore
import SwiftData
import SwiftUI

/// Vue de l'onglet Repas : un jour à suivre, ou la semaine d'un coup d'œil.
enum MealsMode: Hashable { case day, week }

/// Onglet Repas (2026-12-27, FR-018f) : anciens onglets Semaine et Journal réunis. Jour : repas à cocher, eau, écarts,
/// remplacement ; 7 jours en arrière au plus, aujourd'hui même sans planning (FR-018c, FR-018e), lecture seule avant.
/// Semaine : ses jours d'un coup d'œil, chiffres et suite à planifier. Même barre de semaine dans les deux vues.
struct MealsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    /// Tous les plannings, historique compris : jours passés d'une semaine finie encore à cocher.
    @Query(sort: \WeeklyPlan.createdAt, order: .reverse) var allPlans: [WeeklyPlan]
    @Query(filter: #Predicate<DayPlan> { $0.plan == nil }) private var looseDays: [DayPlan]
    @Query var profiles: [Profile]
    @Query var allPreferences: [Preferences]
    /// Foyer : budget saisi par portion × portions (2026-12-15).
    @Query var members: [HouseholdMember]
    /// Jour choisi, et avec lui la semaine affichée ; `nil` : aujourd'hui.
    @State private var selectedKey: Int?
    @State private var showNewWeek = false
    @State private var confirmDelete = false
    @State private var path = NavigationPath()
    @State private var sharing = false

    private var plans: [WeeklyPlan] { allPlans.filter(\.isCurrent) }
    private var activePlans: [WeeklyPlan] { plans.sorted { $0.startDay < $1.startDay } }

    /// Semaines parcourables : historique (sans chevauchement, avant les plannings actifs) puis plannings actifs.
    private var weeks: [WeeklyPlan] {
        PlanStore.browsableWeeks(active: activePlans, history: allPlans.filter { !$0.isCurrent })
    }

    /// Plus aucun repas prévu aujourd'hui ni après (dernier planning terminé) : invitation à planifier.
    private var hasPlanAhead: Bool { activePlans.contains { $0.endDay >= model.today } }

    var body: some View {
        @Bindable var model = model
        let today = model.today
        let days = journalDays
        let day = selectedDay(in: days)
        let shownPlan = day.flatMap { PlanStore.week(of: $0.day, in: weeks) }
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                if !days.isEmpty {
                    FittingPicker(title: "Repas", selection: $model.mealsMode) {
                        Text("Jour").tag(MealsMode.day)
                        Text("Semaine").tag(MealsMode.week)
                    }
                    .accessibilityIdentifier("mealsMode")
                    .frame(maxWidth: Theme.readableWidth - 40)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 10)
                }
                if !days.isEmpty, let shownPlan { weekBar(shownPlan) }
                if days.isEmpty {
                    noPlanPage
                } else if model.mealsMode == .week {
                    weekPage(shownPlan)
                } else {
                    dayPage(shownPlan, days: days, selected: day)
                }
            }
            .paperBackground()
            .navigationTitle("Repas")
            // Nouveau jour : retour à aujourd'hui, choix d'un autre jour ou d'une autre semaine oublié.
            .onChange(of: model.dayKey) { showToday() }
            // Aucun planning aujourd'hui : jour libre créé (jour changé, planning supprimé ou fini).
            .onChange(of: !allPlans.isEmpty && !days.contains { $0.day == today }, initial: true) { _, missing in
                if missing { PlanStore.ensureFreeDay(today: today, in: context) }
            }
            // Planning visé par une alerte (budget, allergène, jour hors cible) : affiché avec son avertissement.
            // Sans alerte, le jour et la semaine affichés ne changent pas.
            .onChange(of: model.alertPlanID) { _, id in
                if let id { show(planID: id) }
            }
            .toolbar { toolbar(day: day, shownPlan: shownPlan) }
            .navigationDestination(for: MealRef.self) { ref in
                if let meal = meal(ref) { MealDetailView(meal: meal) }
            }
            .navigationDestination(for: PrepRoute.self) { route in
                if let plan = activePlans.first(where: { $0.startDayKey == route.planStartKey }) {
                    PrepSessionView(plan: plan)
                }
            }
            .sheet(isPresented: $sharing) {
                if let plan = shownPlan {
                    WeekShareSheet(
                        plan: plan, cost: PlanStore.fullShoppingSummary(for: plan, in: context).checkoutEur,
                        budget: allPreferences.first?.budget(days: plan.days.count, portions: Household.portions(members)) ?? 0,
                        goal: profiles.first?.goal ?? .cut
                    )
                }
            }
            .onAppear(perform: openDeepLink)
            .onChange(of: model.deepLink) { openDeepLink() }
            .sheet(isPresented: $showNewWeek) {
                NewWeekSheet(today: model.today, activePlans: activePlans) { start, dayCount, pantry, recipes in
                    showNewWeek = false
                    generate(from: start, dayCount: dayCount, pantry: pantry, recipes: recipes)
                }
                .presentationDetents([.medium, .large])
            }
        }
    }

    /// Jours qui se suivent (7 derniers jours, aujourd'hui, à venir), jours libres compris.
    private var journalDays: [DayPlan] {
        PlanStore.journalDays(allPlans, free: looseDays.filter(\.meals.isEmpty), today: model.today)
    }

    private func weekBar(_ plan: WeeklyPlan) -> some View {
        WeekNavigator(
            weeks: weeks, selected: plan, today: model.today, planNext: canPlanAfter(plan) ? { showNewWeek = true } : nil
        ) { id in
            withAnimation(Motion.snappy) { select(weekID: id) }
        }
        // Aligné sur les cartes (colonne de lecture moins les marges).
        .frame(maxWidth: Theme.readableWidth - 40)
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
    }

    // MARK: Jour

    /// Jour par défaut : aujourd'hui, sinon le premier jour à venir (spec 006), sinon le dernier jour passé. Jour choisi
    /// disparu (nouvelle semaine, planning supprimé) : retour au jour par défaut.
    private func selectedDay(in days: [DayPlan]) -> DayPlan? {
        days.first { $0.dayKey == selectedKey }
            // Jour d'une semaine plus ancienne : lecture seule.
            ?? weeks.flatMap(\.days).first { $0.dayKey == selectedKey }
            ?? days.first { $0.day >= model.today } ?? days.last
    }

    private func dayPage(_ plan: WeeklyPlan?, days: [DayPlan], selected: DayPlan?) -> some View {
        let strip = plan.map { PlanStore.stripDays(of: $0, weeks: weeks, journal: days) } ?? days
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PlanBanners(plan: selected?.plan, showsTip: false)
                JournalDayStrip(days: strip, selected: selected?.dayKey, today: model.today) { key in
                    withAnimation(Motion.snappy) { selectedKey = key }
                }
                if !hasPlanAhead { planPrompt }
                if let selected {
                    // Grande fenêtre : bilan du jour, eau et écarts à gauche, repas à droite.
                    SideColumns(spacing: 18) {
                        // Changement de jour : fondu croisé, le nouveau jour glisse à peine.
                        DayContent(day: selected, logs: days.contains { $0.dayKey == selected.dayKey })
                            .id(selected.dayKey)
                            .transition(.opacity.combined(with: .offset(y: 8)))
                    }
                    .simultaneousGesture(weekSwipe(from: plan))
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .paperBackground(columns: true)
    }

    /// Semaine terminée : planifier la suite, au-dessus du jour libre.
    private var planPrompt: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ta semaine est terminée").font(Theme.text(.headline, .bold)).foregroundStyle(Theme.ink)
                emptyMessage.font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
            }
            generateButton
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 16, radius: 22)
    }

    /// Jamais de planning : invitation à planifier ; l'eau se suit quand même (spec 034).
    @ViewBuilder private var noPlanPage: some View {
        if model.hydration.settings.enabled {
            ScrollView {
                VStack(spacing: 18) {
                    HydrationCard(day: model.today)
                    emptyState
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        } else {
            emptyState
        }
    }

    // MARK: Semaine

    @ViewBuilder private func weekPage(_ plan: WeeklyPlan?) -> some View {
        if let plan {
            if !hasPlanAhead {
                planPrompt
                    .frame(maxWidth: Theme.readableWidth - 40)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }
            WeekOverview(plan: plan, planNext: canPlanAfter(plan) ? { showNewWeek = true } : nil, open: open)
                .id(plan.id)
                .transition(.opacity)
                .simultaneousGesture(weekSwipe(from: plan))
        } else {
            emptyState
        }
    }

    /// Jour touché dans la vue semaine : vue jour.
    private func open(_ day: DayPlan) {
        selectedKey = day.dayKey
        withAnimation(Motion.snappy) { model.mealsMode = .day }
    }

    // MARK: Navigation

    private func showToday() {
        selectedKey = nil
        model.mealsMode = .day
    }

    /// Semaine choisie dans la barre : aujourd'hui si elle le montre (jour libre compris). La vue ne change pas.
    private func select(weekID: UUID?) {
        let weeks = weeks
        guard let plan = weeks.first(where: { $0.id == weekID }) else { return }
        let strip = PlanStore.stripDays(of: plan, weeks: weeks, journal: journalDays)
        if strip.contains(where: { $0.day == model.today }) { selectedKey = nil } else { showWeek(plan) }
    }

    /// Aujourd'hui si le planning le contient, sinon son jour le plus proche : dernier d'une semaine passée, premier d'une
    /// semaine à venir.
    private func showWeek(_ plan: WeeklyPlan) {
        selectedKey = plan.contains(model.today) ? nil : (plan.startDay > model.today ? plan.startDay : plan.endDay).key
    }

    /// Planning à montrer, sauf si le jour choisi en fait déjà partie.
    private func show(planID: UUID) {
        guard let plan = activePlans.first(where: { $0.id == planID }) else { return }
        let key = selectedKey ?? model.today.key
        if !plan.days.contains(where: { $0.dayKey == key }) { showWeek(plan) }
    }

    private func meal(_ ref: MealRef) -> Meal? {
        activePlans.flatMap(\.days).first { $0.dayKey == ref.dayKey }?.meals.first { $0.order == ref.order }
    }

    /// Rappel touché : jour à suivre, recette du repas, sessions de batch cooking ou planification de la suite.
    private func openDeepLink() {
        switch model.deepLink {
        case .today:
            model.deepLink = nil
            path = NavigationPath()
            showToday()
        case .meal(let ref):
            model.deepLink = nil
            guard meal(ref) != nil else { return }
            showToday()
            selectedKey = ref.dayKey
            path = NavigationPath([ref])
        case .prep(let startKey):
            model.deepLink = nil
            guard let plan = activePlans.first(where: { $0.startDayKey == startKey }) else { return }
            showWeek(plan)
            path = NavigationPath([PrepRoute(planStartKey: startKey)])
        case .planNext:
            model.deepLink = nil
            path = NavigationPath()
            if let last = activePlans.max(by: { $0.endDay < $1.endDay }) { showWeek(last) }
            showNewWeek = true
        case .weighIn, .shopping, nil:
            break
        }
    }

    @ToolbarContentBuilder
    private func toolbar(day: DayPlan?, shownPlan: WeeklyPlan?) -> some ToolbarContent {
        // Bilan de la semaine affichée (semaine finie pour un jour passé).
        if let plan = model.mealsMode == .day ? (day?.plan ?? shownPlan) : shownPlan {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    WeeklySummaryView(plan: plan)
                } label: {
                    Label("Bilan de la semaine", systemImage: "chart.bar")
                }
                .accessibilityIdentifier("weeklySummary")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                if !plans.isEmpty {
                    Button("Planifier une semaine", systemImage: "calendar.badge.plus") { showNewWeek = true }
                        .disabled(model.isBusy || !model.hasAPIKey)
                        .accessibilityIdentifier("newWeek")
                }
                // Partage et suppression : semaine affichée dans la barre.
                let hasWeek = !plans.isEmpty && shownPlan != nil
                if hasWeek {
                    Button("Partager", systemImage: "square.and.arrow.up") { sharing = true }
                        .accessibilityIdentifier("shareWeek")
                }
                NavigationLink {
                    PlanHistoryView()
                } label: {
                    Label("Historique", systemImage: "clock.arrow.circlepath")
                }
                // Action destructive toujours en dernier.
                if hasWeek {
                    Divider()
                    Button("Supprimer", systemImage: "trash", role: .destructive) { confirmDelete = true }
                        .disabled(model.isBusy)
                        .accessibilityIdentifier("deletePlan")
                }
            } label: {
                Label("Options", systemImage: "ellipsis.circle")
            }
            .confirmationDialog(
                "Supprimer ce planning ?", isPresented: $confirmDelete, titleVisibility: .visible
            ) {
                Button("Supprimer le planning", role: .destructive) {
                    if let plan = shownPlan {
                        showToday()
                        try? PlanStore.deletePlan(plan, in: context)
                        model.undoableReplacement = nil
                        Task { await model.notifications.reschedule() }
                    }
                }
            } message: {
                Text("Repas, courses et journal de ces jours supprimés. Pesées conservées.")
            }
            .accessibilityIdentifier("weekMenu")
        }
    }

    // MARK: Planifier

    private var emptyState: some View {
        ContentUnavailableView {
            EmptyLabel(
                title: plans.isEmpty ? LocalizedStringKey("Pas de planning") : LocalizedStringKey("Ta semaine est terminée"),
                systemImage: "fork.knife"
            )
        } description: {
            emptyMessage
        } actions: {
            generateButton
        }
    }

    @ViewBuilder private var emptyMessage: some View {
        if model.hasAPIKey {
            Text(plans.isEmpty
                ? LocalizedStringKey("7 jours de repas simples, calés sur tes cibles.")
                : LocalizedStringKey(
                    "Plus aucun repas prévu à partir d'aujourd'hui. Planifie la suite : 7 jours calés sur tes cibles."
                ))
        } else {
            Text(AIError.serviceUnavailable.userMessage)
                .accessibilityIdentifier("aiUnavailable")
        }
    }

    @ViewBuilder private var generateButton: some View {
        if model.hasAPIKey {
            Button("Planifier une semaine") { showNewWeek = true }
                .buttonStyle(PillButtonStyle())
                .frame(maxWidth: 280)
                .disabled(model.isBusy)
                .accessibilityIdentifier("generateWeek")
        }
    }

    /// Balayage horizontal : semaine précédente (vers la droite) ou suivante (vers la gauche).
    private func weekSwipe(from plan: WeeklyPlan?) -> some Gesture {
        DragGesture(minimumDistance: 40).onEnded { value in
            let dx = value.translation.width
            guard abs(dx) > 80, abs(dx) > abs(value.translation.height) * 2,
                  let index = weeks.firstIndex(where: { $0.id == plan?.id }) else { return }
            let target = dx < 0 ? index + 1 : index - 1
            guard weeks.indices.contains(target) else { return }
            withAnimation(Motion.snappy) { select(weekID: weeks[target].id) }
        }
    }

    /// Bouton « Planifier la suite » : seulement sous le dernier planning actif, s'il n'est pas terminé.
    private func canPlanAfter(_ plan: WeeklyPlan) -> Bool {
        model.hasAPIKey && !model.isBusy && plan.id == activePlans.last?.id && plan.endDay >= model.today
    }

    private func generate(from start: LocalDay, dayCount: Int, pantry: [IngredientDTO], recipes: [SavedRecipe]) {
        guard let profile = profiles.first, let preferences = allPreferences.first else { return }
        let generator = model.generator
        let context = context
        let live = model.liveMealsHandler
        showToday()
        let liveWeek = LiveWeek(
            startDay: max(start, model.today), dayCount: min(max(dayCount, 1), 7),
            mealsPerDay: preferences.mealsPerDay, targetKcal: profile.targets(clock: model.clock)?.targetKcal
        )
        let model = model
        Task {
            let message = String(localized: "Préparation de ta semaine…")
            let queued = PendingAIAction.generateWeek(
                startDayKey: start.key, dayCount: dayCount, pantry: pantry, recipeNames: recipes.map(\.name)
            )
            await model.run(message, recipesIn: context, liveWeek: liveWeek, queued: queued) { () async throws(AIError) -> [ValidationIssue] in
                let warnings = try await generator.generateWeek(
                    profile: profile, preferences: preferences, startDay: start, dayCount: dayCount, pantry: pantry,
                    recipes: recipes.map(\.dto), in: context, onText: live
                )
                // Écran « semaine prête » : tous les plats enregistrés, kcal après ajustement des portions (le flux
                // lu par tranches peut manquer la fin de la réponse).
                if let plan = PlanStore.activePlans(in: context).first(where: { $0.startDay == liveWeek.startDay }) {
                    model.warningPlanID = plan.id
                    model.liveMeals = plan.sortedDays.flatMap { day in
                        day.sortedMeals.map { LiveMeal(day: day.offset, type: $0.type, name: $0.name, kcal: $0.kcal, time: $0.time) }
                    }
                }
                // Recettes replacées : plus en attente.
                for recipe in recipes { recipe.isQueued = false }
                try? context.save()
                return warnings
            }
            // Rien de prévu aujourd'hui : la semaine créée est montrée, plutôt qu'un jour vide.
            let active = PlanStore.activePlans(in: context)
            if selectedKey == nil, !active.contains(where: { $0.contains(model.today) }),
               let plan = active.first(where: { $0.startDay == liveWeek.startDay }) {
                show(planID: plan.id)
            }
        }
    }
}
