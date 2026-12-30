import ShreddishCore
import SwiftData
import SwiftUI

/// Écran ouvert depuis le menu de la semaine.
enum MealsRoute: Hashable {
    case summary(UUID)
    case history
}

/// Onglet Repas (2026-12-27, FR-018f ; refonte spec 035) : jours de la semaine, assiette du jour à faire tourner, repas à
/// cocher, eau, écarts, chiffres de la semaine. 7 jours en arrière au plus, aujourd'hui même sans planning (FR-018c,
/// FR-018e), lecture seule avant.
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
    @State private var path = NavigationPath()
    @State private var logger = DayLogger()
    @State private var sheet: MealsSheet?
    /// Feuille ou action qui suit la fermeture de la feuille ouverte : une seule à la fois.
    @State private var afterSheet: (() -> Void)?
    @State private var width: CGFloat = 0
    @Namespace private var zoom

    private var plans: [WeeklyPlan] { allPlans.filter(\.isCurrent) }
    private var activePlans: [WeeklyPlan] { plans.sorted { $0.startDay < $1.startDay } }

    /// Semaines parcourables : historique (sans chevauchement, avant les plannings actifs) puis plannings actifs.
    private var weeks: [WeeklyPlan] {
        PlanStore.browsableWeeks(active: activePlans, history: allPlans.filter { !$0.isCurrent })
    }

    /// Plus aucun repas prévu aujourd'hui ni après (dernier planning terminé) : invitation à planifier.
    private var hasPlanAhead: Bool { activePlans.contains { $0.endDay >= model.today } }

    /// Allergies du foyer (dépend aussi de `members` : une allergie de membre ajoutée redessine la journée).
    private var allergies: [String] {
        Household.allergies(user: allPreferences.first?.allergyList ?? [], members: members)
    }

    var body: some View {
        let today = model.today
        let days = journalDays
        let day = selectedDay(in: days)
        let shownPlan = day.flatMap { PlanStore.week(of: $0.day, in: weeks) }
        NavigationStack(path: $path) {
            Group {
                if let day {
                    if width >= 860 {
                        splitPage(day, plan: shownPlan, days: days)
                    } else {
                        page(day, plan: shownPlan, days: days)
                    }
                } else {
                    emptyPage
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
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
            .navigationDestination(for: MealRef.self) { ref in
                if let meal = meal(ref) { MealDetailView(meal: meal) }
            }
            .navigationDestination(for: PrepRoute.self) { route in
                if let plan = activePlans.first(where: { $0.startDayKey == route.planStartKey }) {
                    PrepSessionView(plan: plan)
                }
            }
            .navigationDestination(for: MealsRoute.self) { route in
                switch route {
                case .summary(let id):
                    if let plan = allPlans.first(where: { $0.id == id }) { WeeklySummaryView(plan: plan) }
                case .history: PlanHistoryView()
                }
            }
            .sheet(item: $sheet, onDismiss: runAfterSheet) { sheet in
                content(of: sheet, day: day, plan: shownPlan)
            }
            .onAppear(perform: openDeepLink)
            .onChange(of: model.deepLink) { openDeepLink() }
        }
    }

    /// Jours qui se suivent (7 derniers jours, aujourd'hui, à venir), jours libres compris.
    private var journalDays: [DayPlan] {
        PlanStore.journalDays(allPlans, free: looseDays.filter(\.meals.isEmpty), today: model.today)
    }

    /// Jour par défaut : aujourd'hui, sinon le premier jour à venir (spec 006), sinon le dernier jour passé. Jour choisi
    /// disparu (nouvelle semaine, planning supprimé) : retour au jour par défaut.
    private func selectedDay(in days: [DayPlan]) -> DayPlan? {
        days.first { $0.dayKey == selectedKey }
            // Jour d'une semaine plus ancienne : lecture seule.
            ?? weeks.flatMap(\.days).first { $0.dayKey == selectedKey }
            ?? days.first { $0.day >= model.today } ?? days.last
    }

    // MARK: Page

    private func access(_ day: DayPlan, days: [DayPlan]) -> DayAccess {
        DayAccess(
            logs: days.contains { $0.dayKey == day.dayKey },
            isEditable: day.plan?.isCurrent == true && day.day >= model.today
        )
    }

    /// Cibles du planning ; du profil un jour sans planning (FR-018e).
    private func targets(_ day: DayPlan) -> NutritionTargets? {
        day.plan?.targets ?? profiles.first?.targets(clock: model.clock)
    }

    /// Teinte du repas servi.
    private func palette(_ day: DayPlan) -> MacroPalette {
        logger.servedMeal(in: day, today: model.today)?.type.palette ?? Theme.budget
    }

    private func page(_ day: DayPlan, plan: WeeklyPlan?, days: [DayPlan]) -> some View {
        RootPage(tab: .meals, palette: palette(day), overlap: 178, spacing: 28) {
            header(day, plan: plan, days: days)
        } content: {
            VStack(spacing: 12) {
                plate(day)
                served(day, days: days)
                DayMacros(day: day, targets: targets(day)).padding(.top, 2)
            }
            details(day, plan: plan, days: days)
        }
    }

    /// Grande fenêtre : assiette à gauche, repas et suivi à droite (spec 021 FR-2117).
    private func splitPage(_ day: DayPlan, plan: WeeklyPlan?, days: [DayPlan]) -> some View {
        let palette = palette(day)
        return HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 22) {
                    header(day, plan: plan, days: days)
                    plate(day, side: 380)
                    DayMacros(day: day, targets: targets(day)).padding(.top, 14)
                }
                .marketColumn(560)
                .padding(.bottom, 32)
            }
            .scrollBounceBehavior(.basedOnSize)
            .background(palette.soft.ignoresSafeArea().motion(value: palette.key))
            .frame(maxWidth: .infinity)
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    served(day, days: days, points: false)
                    details(day, plan: plan, days: days)
                }
                .marketColumn(560)
                .padding(.vertical, 24)
            }
            .frame(maxWidth: .infinity)
        }
        .background(Theme.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .modifier(RailProfile(tab: .meals))
    }

    private func header(_ day: DayPlan, plan: WeeklyPlan?, days: [DayPlan]) -> some View {
        let palette = palette(day)
        let strip = plan.map { PlanStore.stripDays(of: $0, weeks: weeks, journal: days) } ?? days
        return VStack(spacing: 6) {
            title(Format.weekdayLong(day.day).capitalizedFirst)
            if let plan {
                WeekNavigator(
                    weeks: weeks, selected: plan, today: model.today, palette: palette,
                    planNext: canPlanAfter(plan) ? { sheet = .week(.new) } : nil
                ) { id in
                    withAnimation(Motion.snappy) { select(weekID: id) }
                }
            }
            JournalDayStrip(days: strip, selected: day.dayKey, today: model.today) { key in
                withAnimation(Motion.snappy) { selectedKey = key }
            }
            VStack(spacing: 8) {
                OfflinePill()
                AlertPill(alerts: MealsAlert.all(
                    plan: day.plan, preferences: allPreferences.first, members: members, model: model, context: context
                )) { sheet = .alerts }
            }
            .padding(.top, 6)
        }
        .padding(.horizontal, -6)
        .padding(.bottom, 12)
        .contentShape(Rectangle())
        .simultaneousGesture(weekSwipe(from: plan))
    }

    private func title(_ text: String) -> some View {
        RootTitle(title: Text(verbatim: text), size: 27) {
            RoundButton("Options", icon: "dots", kind: .clear) { sheet = .week(.options) }
                .accessibilityIdentifier("weekMenu")
        }
        .padding(.horizontal, 6)
    }

    private func plate(_ day: DayPlan, side: CGFloat = 300) -> some View {
        DayPlate(day: day, logger: logger, targets: targets(day), side: side)
            .id(day.dayKey)
            .transition(.opacity)
            .frame(maxWidth: .infinity)
            // Place des fanes, au-dessus de l'assiette.
            .padding(.top, 26 * side / 300)
            .padding(.bottom, 12)
    }

    @ViewBuilder private func served(_ day: DayPlan, days: [DayPlan], points: Bool = true) -> some View {
        if let meal = logger.servedMeal(in: day, today: model.today) {
            ServedMealCard(
                meal: meal, logger: logger, access: access(day, days: days), allergies: allergies, zoom: zoom, points: points,
                replace: { sheet = .replace($0) }, choosePart: { sheet = .part($0) }
            )
        }
        if let replaced = model.undoableReplacement, replaced.dayID == day.persistentModelID,
           day.meals.contains(where: { $0.persistentModelID == replaced.replacementID }) {
            UndoReplacementCard(name: replaced.previous.name) {
                MealReplacement.undo(model: model, context: context)
            } dismiss: {
                model.undoableReplacement = nil
            }
        }
    }

    @ViewBuilder private func details(_ day: DayPlan, plan: WeeklyPlan?, days: [DayPlan]) -> some View {
        let access = access(day, days: days)
        if !hasPlanAhead { planPrompt }
        if let plan = day.plan {
            ForEach(plan.prepSessions.filter { $0.dayOffset == day.offset }, id: \.index) { session in
                PrepRow(plan: plan, session: session, isToday: day.day == model.today)
            }
        }
        if !day.meals.isEmpty {
            DayMenu(
                day: day, logger: logger, access: access, allergies: allergies, zoom: zoom, cost: cost(of: day),
                replace: { sheet = .replace($0) }, choosePart: { sheet = .part($0) }, regenerate: { sheet = .day(.regenerate) }
            )
        }
        if access.logs { sideNotes(day) }
        if let plan {
            VStack(alignment: .leading, spacing: 8) {
                WeekCard(plan: plan)
                if canPlanAfter(plan) {
                    PlanNextButton(start: plan.endDay.adding(days: 1)) { sheet = .week(.new) }.padding(.top, 4)
                }
            }
            if plan.isCurrent { SavingTipCard(today: model.today) }
        }
    }

    /// Eau et écarts, côte à côte jusqu'à aujourd'hui ; un jour à venir, l'écart prévu seul.
    @ViewBuilder private func sideNotes(_ day: DayPlan) -> some View {
        let add = { sheet = .day(.addExtra) }
        let open = { sheet = .day(.extras) }
        if day.day > model.today || !model.hydration.settings.enabled {
            ExtrasCard(day: day, isSquare: false, add: add, open: open)
        } else {
            EvenRow(spacing: 12) {
                HydrationCard(day: day.day) { sheet = .day(.water) }
                ExtrasCard(day: day, add: add, open: open)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func cost(of day: DayPlan) -> String {
        Format.cost(day.plannedCostEUR * (members.isEmpty ? 1 : Household.portions(members)))
    }

    /// Semaine terminée : planifier la suite, au-dessus du jour libre.
    private var planPrompt: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Ta semaine est terminée").font(Theme.display(22, .heavy, relativeTo: .title3)).foregroundStyle(Theme.ink)
                emptyMessage.font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            generateButton("Planifier la suite")
        }
        .marketCard()
    }

    /// Jamais de planning : assiette vide, invitation à planifier ; l'eau se suit quand même (spec 034).
    private var emptyPage: some View {
        RootPage(tab: .meals, palette: Theme.gold, overlap: 0, spacing: 20) {
            VStack(spacing: 18) {
                title(Format.weekdayLong(model.today).capitalizedFirst)
                OfflinePill()
                RadishView(height: 300, mood: .asleep).rotationEffect(.degrees(32)).modifier(Bob()).padding(.bottom, 14)
            }
        } content: {
            VStack(spacing: 8) {
                Text(plans.isEmpty ? "Pas de planning" : "Ta semaine est terminée")
                    .font(Theme.display(34, .heavy, relativeTo: .largeTitle)).tracking(-0.8).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                emptyMessage.font(Theme.text(.body)).foregroundStyle(Theme.muted).padding(.horizontal, 12)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .padding(.top, 10)
            generateButton("Planifier une semaine")
            if model.hydration.settings.enabled {
                HydrationCard(day: model.today) { sheet = .day(.water) }
            }
        }
    }

    // MARK: Feuilles

    /// Feuille demandée depuis une autre : ouverte une fois la première refermée.
    private func then(_ action: @escaping () -> Void) {
        afterSheet = action
        sheet = nil
    }

    private func runAfterSheet() {
        guard let action = afterSheet else { return }
        afterSheet = nil
        action()
    }

    @ViewBuilder private func content(of shown: MealsSheet, day: DayPlan?, plan: WeeklyPlan?) -> some View {
        switch shown {
        case .week(let sheet): weekSheet(sheet, day: day, plan: plan)
        case .part(let meal):
            PartSheet(meal: meal, logger: logger, canReplace: meal.day?.plan?.isCurrent == true && (meal.day?.day ?? model.today) >= model.today) {
                then { self.sheet = .replace(meal) }
            }
        case .replace(let meal): replaceSheet(meal)
        case .alerts: AlertsSheet(plan: day?.plan)
        case .day(let sheet):
            if let day { daySheet(sheet, day: day) } else { HydrationSheet(day: model.today) }
        }
    }

    @ViewBuilder private func daySheet(_ shown: MealsSheet.OfDay, day: DayPlan) -> some View {
        switch shown {
        case .water: HydrationSheet(day: day.day)
        case .extras: ExtrasSheet(day: day) { then { sheet = .day(.addExtra) } }
        case .addExtra: QuickAddView(day: day)
        case .regenerate:
            RegenerateDaySheet(day: day, today: model.today) { pantry in
                sheet = nil
                regenerate(day, pantry: pantry)
            }
        }
    }

    @ViewBuilder private func weekSheet(_ shown: MealsSheet.OfWeek, day: DayPlan?, plan: WeeklyPlan?) -> some View {
        switch shown {
        case .options:
            WeekOptionsSheet(
                plan: plan, summaryPlan: day?.plan ?? plan, hasPlans: !plans.isEmpty, canPlan: model.hasAPIKey && !model.isBusy,
                historyCount: allPlans.count
            ) { option in then { choose(option, day: day, plan: plan) } }
        case .new:
            NewWeekSheet(today: model.today, activePlans: activePlans) { start, dayCount, pantry, recipes in
                sheet = nil
                generate(from: start, dayCount: dayCount, pantry: pantry, recipes: recipes)
            }
        case .share:
            if let plan {
                WeekShareSheet(
                    plan: plan, summary: PlanStore.fullShoppingSummary(for: plan, in: context),
                    budget: allPreferences.first?.budget(days: plan.days.count, portions: Household.portions(members)) ?? 0,
                    goal: profiles.first?.goal ?? .cut
                )
            }
        case .delete:
            ConfirmSheet(
                glyph: .food("panier"), title: Text("Supprimer ce planning ?"),
                message: Text("Repas, courses et journal de ces jours supprimés. Pesées conservées."),
                confirm: "Supprimer le planning", confirmKind: .danger, confirmID: "confirmDeletePlan"
            ) {
                guard let plan else { return }
                then {
                    showToday()
                    try? PlanStore.deletePlan(plan, in: context)
                    model.undoableReplacement = nil
                    Task { await model.notifications.reschedule() }
                }
            }
        }
    }

    private func choose(_ option: WeekOptionsSheet.Option, day: DayPlan?, plan: WeeklyPlan?) {
        switch option {
        case .summary: if let plan = day?.plan ?? plan { path.append(MealsRoute.summary(plan.id)) }
        case .plan: sheet = .week(.new)
        case .share: sheet = .week(.share)
        case .history: path.append(MealsRoute.history)
        case .delete: sheet = .week(.delete)
        }
    }

    private func replaceSheet(_ meal: Meal) -> some View {
        ReplaceMealSheet(
            mealName: meal.name, type: meal.type, preferences: allPreferences.first,
            replace: { cravings in
                MealReplacement.run(
                    meal: meal, profile: profiles.first, preferences: allPreferences.first, cravings: cravings, model: model,
                    context: context
                )
            },
            pick: { recipe in
                // Feuille fermée d'abord : le repas remplacé est supprimé.
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    MealReplacement.use(
                        recipe, for: meal, profile: profiles.first, preferences: allPreferences.first, model: model, context: context
                    )
                }
            }
        )
    }

    private func regenerate(_ day: DayPlan, pantry: [IngredientDTO]) {
        guard let profile = profiles.first, let preferences = allPreferences.first else { return }
        let generator = model.generator
        let context = context
        Task {
            let message = String(localized: "Nouvelle journée en préparation…")
            let queued = day.plan.map { PendingAIAction.regenerateDay(planID: $0.id, dayKey: day.dayKey, pantry: pantry) }
            await model.run(message, recipesIn: context, queued: queued) { () async throws(AIError) -> [ValidationIssue] in
                try await generator.regenerateDay(day, profile: profile, preferences: preferences, pantry: pantry, in: context)
            }
        }
    }

    // MARK: Navigation

    private func showToday() { selectedKey = nil }

    /// Semaine choisie dans la barre : aujourd'hui si elle le montre (jour libre compris).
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
            if sheet == nil { sheet = .week(.new) } else { then { sheet = .week(.new) } }
        case .weighIn, .shopping, nil:
            break
        }
    }

    // MARK: Planifier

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

    @ViewBuilder private func generateButton(_ label: LocalizedStringKey) -> some View {
        if model.hasAPIKey {
            Button { sheet = .week(.new) } label: { IconText(label, icon: "cal") }
                .buttonStyle(.market)
                .disabled(model.isBusy)
                .accessibilityIdentifier("generateWeek")
        }
    }

    /// Balayage horizontal sous le titre : semaine précédente (vers la droite) ou suivante (vers la gauche).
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
            let message = String(localized: "Je tranche ton menu…")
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

/// Feuille de l'onglet Repas, une à la fois.
enum MealsSheet: Identifiable {
    enum OfWeek { case options, new, share, delete }
    enum OfDay { case water, extras, addExtra, regenerate }

    case alerts
    case week(OfWeek)
    case day(OfDay)
    case part(Meal)
    case replace(Meal)

    var id: String {
        switch self {
        case .alerts: "alerts"
        case .week(let sheet): "week-\(sheet)"
        case .day(let sheet): "day-\(sheet)"
        case .part(let meal): "part-\(meal.id)"
        case .replace(let meal): "replace-\(meal.id)"
        }
    }
}

/// « Ta semaine » : bilan, planifier, partager, historique, supprimer.
struct WeekOptionsSheet: View {
    enum Option { case summary, plan, share, history, delete }

    let plan: WeeklyPlan?
    /// Semaine du bilan : celle du jour affiché, finie comprise.
    let summaryPlan: WeeklyPlan?
    let hasPlans: Bool
    let canPlan: Bool
    let historyCount: Int
    let choose: (Option) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = typeSize.tileColumns(spacing: 10)
        MarketSheet("Ta semaine", subtitle: plan.map { Format.shortRange($0) }) {
            LazyVGrid(columns: columns, spacing: 10) {
                if let summaryPlan {
                    let meals = summaryPlan.days.flatMap(\.meals)
                    tile("Bilan de la semaine", detail: String(localized: "\(meals.filter { $0.status == .eaten }.count) repas sur \(meals.count)"),
                        art: "oeuf", palette: Theme.leaf, id: "weeklySummary", option: .summary)
                }
                if hasPlans {
                    tile("Planifier une semaine", detail: String(localized: "Une nouvelle semaine"), art: "panier", palette: Theme.budget,
                        id: "newWeek", option: .plan)
                        .disabled(!canPlan)
                        .opacity(canPlan ? 1 : 0.5)
                }
                if hasPlans, plan != nil {
                    tile("Partager", detail: String(localized: "Menu, macros, budget"), art: "ticket", palette: Theme.action,
                        id: "shareWeek", option: .share)
                }
                tile("Historique", detail: String(localized: "\(historyCount) semaines"), art: "bocal", palette: Theme.plum,
                    id: "planHistory", option: .history)
            }
            // Action destructive toujours en dernier.
            if hasPlans, plan != nil {
                Button { choose(.delete) } label: { IconText("Supprimer ce planning", icon: "trash") }
                    .buttonStyle(.market(.calm))
                    .foregroundStyle(Theme.radishInk)
                    .accessibilityIdentifier("deletePlan")
            }
        }
    }

    private func tile(
        _ title: LocalizedStringKey, detail: String, art: String, palette: MacroPalette, id: String, option: Option
    ) -> some View {
        Button { choose(option) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.display(20, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                Text(verbatim: detail).font(Theme.text(.footnote)).foregroundStyle(palette.ink)
                Spacer(minLength: 6)
                FoodImage(art, size: 52).frame(maxWidth: .infinity, alignment: .trailing)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 116, maxHeight: .infinity, alignment: .topLeading)
            .softCard(palette, padding: 16)
        }
        .buttonStyle(SpringPressStyle())
        .accessibilityIdentifier(id)
    }
}
