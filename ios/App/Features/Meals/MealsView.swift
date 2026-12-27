import ShreddishCore
import SwiftData
import SwiftUI

/// Vue de l'onglet Repas : un jour à suivre, ou la semaine d'un coup d'œil.
enum MealsMode: Hashable { case day, week }

/// Jour hors de la fenêtre du journal, ouvert depuis la vue semaine (lecture seule).
private struct PastDayRoute: Hashable {
    let planID: UUID
    let dayKey: Int
}

/// Onglet Repas (2026-12-27, FR-018f) : anciens onglets Semaine et Journal réunis. Jour : repas à cocher, eau, écarts,
/// remplacement ; de 7 jours en arrière au dernier jour planifié, aujourd'hui même sans planning (FR-018c, FR-018e).
/// Semaine : plannings actifs et passés (US2, spec 006), chiffres et suite à planifier.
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
    @State private var selectedKey: Int?
    /// Semaine choisie dans la vue semaine ; `nil` : celle du jour choisi.
    @State private var selectedPlanID: UUID?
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
        let days = PlanStore.journalDays(allPlans, free: looseDays.filter(\.meals.isEmpty), today: today)
        let day = selectedDay(in: days)
        let shownPlan = shownPlan(for: day)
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
                if days.isEmpty {
                    noPlanPage
                } else if model.mealsMode == .week {
                    weekPage(shownPlan)
                } else {
                    dayPage(days, selected: day)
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
            .navigationDestination(for: PastDayRoute.self) { route in
                if let day = allPlans.first(where: { $0.id == route.planID })?.days.first(where: { $0.dayKey == route.dayKey }) {
                    PastDayPage(day: day)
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

    // MARK: Jour

    /// Jour par défaut : aujourd'hui, sinon le premier jour à venir (spec 006), sinon le dernier jour passé. Jour choisi
    /// disparu (nouvelle semaine, planning supprimé) : retour au jour par défaut.
    private func selectedDay(in days: [DayPlan]) -> DayPlan? {
        days.first { $0.dayKey == selectedKey } ?? days.first { $0.day >= model.today } ?? days.last
    }

    private func dayPage(_ days: [DayPlan], selected: DayPlan?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PlanBanners(plan: selected?.plan, showsTip: false)
                JournalDayStrip(days: days, selected: selected?.dayKey, today: model.today) { key in
                    withAnimation(Motion.snappy) { selectedKey = key }
                }
                if !hasPlanAhead { planPrompt }
                if let selected {
                    // Grande fenêtre : bilan du jour, eau et écarts à gauche, repas à droite.
                    SideColumns(spacing: 18) {
                        // Changement de jour : fondu croisé, le nouveau jour glisse à peine.
                        DayContent(day: selected, logs: true)
                            .id(selected.dayKey)
                            .transition(.opacity.combined(with: .offset(y: 8)))
                    }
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

    /// Semaine choisie, sinon celle du jour choisi, sinon celle du jour.
    private func shownPlan(for day: DayPlan?) -> WeeklyPlan? {
        let weeks = weeks
        return weeks.first { $0.id == selectedPlanID } ?? weeks.first { $0.id == day?.plan?.id }
            ?? PlanStore.focusPlan(activePlans, today: model.today) ?? weeks.last
    }

    @ViewBuilder private func weekPage(_ plan: WeeklyPlan?) -> some View {
        if let plan {
            let planNext = canPlanAfter(plan) ? { showNewWeek = true } : nil
            WeekNavigator(weeks: weeks, selected: plan, today: model.today, planNext: planNext) { id in
                withAnimation(Motion.snappy) { selectedPlanID = id }
            }
            // Aligné sur les cartes (colonne de lecture moins les marges).
            .frame(maxWidth: Theme.readableWidth - 40)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            if !hasPlanAhead {
                planPrompt
                    .frame(maxWidth: Theme.readableWidth - 40)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
            }
            WeekOverview(plan: plan, planNext: planNext, open: open)
                .id(plan.id)
                .transition(.opacity)
                .simultaneousGesture(weekSwipe(from: plan))
        } else {
            emptyState
        }
    }

    /// Jour touché dans la vue semaine : vue jour s'il se suit encore, sinon sa page en lecture seule.
    private func open(_ day: DayPlan) {
        let days = PlanStore.journalDays(allPlans, free: [], today: model.today)
        if days.contains(where: { $0.persistentModelID == day.persistentModelID }) {
            selectedPlanID = nil
            selectedKey = day.dayKey
            withAnimation(Motion.snappy) { model.mealsMode = .day }
        } else if let planID = day.plan?.id {
            path.append(PastDayRoute(planID: planID, dayKey: day.dayKey))
        }
    }

    // MARK: Navigation

    private func showToday() {
        selectedKey = nil
        selectedPlanID = nil
        model.mealsMode = .day
    }

    /// Planning à montrer : aujourd'hui s'il le contient, sinon sa semaine.
    private func show(planID: UUID) {
        guard let plan = activePlans.first(where: { $0.id == planID }) else { return }
        if plan.contains(model.today) {
            if selectedKey.map({ key in !plan.days.contains { $0.dayKey == key } }) == true { selectedKey = nil }
            selectedPlanID = nil
        } else if !(model.mealsMode == .day && plan.days.contains { $0.dayKey == selectedKey }) {
            selectedPlanID = planID
            model.mealsMode = .week
        }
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
            selectedPlanID = plan.id
            model.mealsMode = .week
            path = NavigationPath([PrepRoute(planStartKey: startKey)])
        case .planNext:
            model.deepLink = nil
            path = NavigationPath()
            selectedPlanID = activePlans.max { $0.endDay < $1.endDay }?.id
            model.mealsMode = .week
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
                // Partage et suppression : dans la vue semaine, où la période visée est affichée.
                let inWeek = model.mealsMode == .week && !plans.isEmpty && shownPlan != nil
                if inWeek {
                    Button("Partager", systemImage: "square.and.arrow.up") { sharing = true }
                        .accessibilityIdentifier("shareWeek")
                }
                NavigationLink {
                    PlanHistoryView()
                } label: {
                    Label("Historique", systemImage: "clock.arrow.circlepath")
                }
                // Action destructive toujours en dernier.
                if inWeek {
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
    private func weekSwipe(from plan: WeeklyPlan) -> some Gesture {
        DragGesture(minimumDistance: 40).onEnded { value in
            let dx = value.translation.width
            guard abs(dx) > 80, abs(dx) > abs(value.translation.height) * 2,
                  let index = weeks.firstIndex(where: { $0.id == plan.id }) else { return }
            let target = dx < 0 ? index + 1 : index - 1
            guard weeks.indices.contains(target) else { return }
            withAnimation(Motion.snappy) { selectedPlanID = weeks[target].id }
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

/// Jour trop ancien pour être coché : repas en lecture seule.
private struct PastDayPage: View {
    let day: DayPlan

    var body: some View {
        ScrollView {
            SideColumns(spacing: 18) { DayContent(day: day) }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
        }
        .paperBackground(columns: true)
        .navigationTitle(Format.weekdayLong(day.day).capitalizedFirst)
        .navigationBarTitleDisplayMode(.inline)
    }
}
