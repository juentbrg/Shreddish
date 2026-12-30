import ShreddishCore
import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query var profiles: [Profile]

    private var profile: Profile? {
        profiles.first { $0.disclaimerAcceptedAt != nil }
    }

    var body: some View {
        if profile == nil || model.isRevealingTarget {
            OnboardingView()
                #if DEBUG
                .onAppear {
                    if model.isUITest { UITestAITransport.seedProfile(model: model, in: context) }
                    DemoData.seed(model: model, in: context)
                }
                #endif
        } else {
            tabs
                .task {
                    #if DEBUG
                    // UI tests du journal après coup : semaine finie hier déjà en base (2026-12-20).
                    if model.isUITest, ProcessInfo.processInfo.arguments.contains("-uitest-past-week"), let profile {
                        UITestAITransport.seedPastWeek(profile: profile, model: model, in: context)
                    }
                    #endif
                    Self.cleanUpStoredData(in: context, today: model.today)
                    Prices.shared.refresh(in: context)
                    // Une fois : recettes écrites avant l'ajustement des portions, réécrites aux bonnes quantités.
                    if !UserDefaults.standard.bool(forKey: "staleRecipesCleared") {
                        PlanStore.clearStaleRecipes(from: model.today, in: context)
                        UserDefaults.standard.set(true, forKey: "staleRecipesCleared")
                    }
                    model.recipes.fillMissing(in: context)
                    model.calibrateIfDue(context: context)
                    if model.network.isOnline, !model.pendingQueue.isEmpty { await model.resumePending(in: context) }
                    await model.refreshServerAccess()
                    // Après l'entretien de la base ci-dessus : prix et courses recalculés avant de comparer avec iCloud.
                    Task { await model.cloud.sync() }
                    await model.notifications.requestAuthorizationIfNeeded()
                    // Santé d'abord : eau d'une gourde connectée comptée avant de poser les rappels pour boire.
                    await model.health.sync(container: context.container, clock: model.clock)
                    await model.notifications.reschedule()
                }
                // Minuit passé, l'app ouverte : planning du nouveau jour.
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    model.refreshDay()
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        model.refreshDay()
                        Prices.shared.refresh(in: context)
                        model.calibrateIfDue(context: context)
                        Task {
                            await model.health.sync(container: context.container, clock: model.clock)
                            // Eau lue dans Santé : rappels pour boire recalculés (FR-3405).
                            if model.hydration.settings.enabled { await model.notifications.reschedule() }
                        }
                        Task { await model.refreshServerAccess() }
                        Task { await model.cloud.sync() }
                    }
                    // Rappels recalculés à l'ouverture et à la sortie : plannings, coches et pesées à jour.
                    if phase != .inactive {
                        Task { await model.notifications.reschedule() }
                        model.watch.push()
                    }
                    if phase == .background { model.cloud.enqueue() }
                }
                .onChange(of: model.network.isOnline) { _, online in
                    guard online else { return }
                    model.recipes.fillMissing(in: context)
                    Task { await model.resumePending(in: context) }
                }
        }
    }

    /// Fenêtre large et haute (iPad) : barre latérale à la place de la barre du bas (spec 035).
    @State private var hasSideRail = false

    private var tabs: some View {
        @Bindable var model = model
        return HStack(spacing: 0) {
            if hasSideRail { MarketSideRail() }
            TabPages()
        }
        .background(Theme.paper.ignoresSafeArea())
        .environment(\.hasSideRail, hasSideRail)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 && $0.size.height >= 620 } action: { hasSideRail = $0 }
        .overlay {
            if model.isAddMenuOpen {
                AddMenu { run($0) }
                    .environment(\.hasSideRail, hasSideRail)
            }
        }
        .overlay(alignment: .top) {
            if let toast = model.toast {
                ToastView(text: toast)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.4, bounce: 0.25), value: model.toast)
        .task(id: model.toast) {
            guard let toast = model.toast else { return }
            UIAccessibility.post(notification: .announcement, argument: toast)
            try? await Task.sleep(for: .seconds(2.2))
            if !Task.isCancelled { model.toast = nil }
        }
        .modifier(QuickActionSheets())
        // Widget ou complication touché (spec 036).
        .onOpenURL { url in
            guard let link = GlanceLink(url) else { return }
            model.open(link)
        }
        #if DEBUG
        .modifier(DemoScreens())
        .modifier(FrameProbe())
        #endif
        .overlay {
            Group {
                if let week = model.liveWeek, model.busyMessage != nil {
                    WeekGenerationView(week: week, meals: model.liveMeals, isReady: model.weekReady)
                        // Écran opaque : fondu léger sans zoom ; sortie brève, les textes de la génération ne restent
                        // pas superposés à la semaine.
                        .transition(.asymmetric(
                            insertion: .opacity,
                            removal: .opacity.animation(.easeOut(duration: 0.2))
                        ))
                } else if let message = model.busyMessage {
                    BusyOverlay(message: message, liveMeals: model.liveMeals.map(\.name))
                        .transition(.opacity)
                }
            }
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(duration: 0.55, bounce: 0.1), value: model.busyMessage != nil)
        }
        .sheet(isPresented: $model.needsAIConsent) { AIConsentView() }
        .sheet(isPresented: $model.needsPaywall) { PaywallView() }
        .sheet(isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
            ConfirmSheet(
                glyph: .food("casserole"), title: Text("Génération impossible"), message: Text(model.errorMessage ?? ""),
                confirm: "OK", cancel: nil
            ) { model.errorMessage = nil }
        }
    }
}

extension RootView {
    /// Choix du menu « + » : verre d'eau noté tout de suite, planification dans l'onglet Repas, saisies en feuille.
    private func run(_ action: QuickAction) {
        switch action {
        case .water:
            let glass = model.hydration.settings.glassMl
            Task {
                await model.hydration.add(ml: glass, context: context)
                model.toast = String(localized: "Un verre ajouté, \(Format.ml(glass))")
            }
        case .plan:
            model.selectedTab = .meals
            model.deepLink = .planNext
        case .recipe:
            model.selectedTab = .recipes
            model.quickAction = .recipe
        case .weigh, .extra:
            model.quickAction = action
        }
    }

    /// Nettoyage complet des données (textes, prix, listes d'anciennes versions) une fois par installation de
    /// l'app : il parcourt tout l'historique. Courses passées validées à chaque lancement (dépend du jour).
    static func cleanUpStoredData(in context: ModelContext, today: LocalDay) {
        let key = "storedDataCleanedFor"
        let build = (try? Bundle.main.executableURL?.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate.map { String($0.timeIntervalSince1970) } ?? "?"
        if UserDefaults.standard.string(forKey: key) == build {
            PlanStore.validatePastShopping(today: today, in: context)
            if context.hasChanges { try? context.save() }
        } else {
            PlanStore.cleanUpStoredData(in: context, today: today)
            UserDefaults.standard.set(build, forKey: key)
        }
    }
}

/// Les quatre onglets : chacun garde son défilement et sa navigation, barre dessinée par chaque page racine.
private struct TabPages: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            ForEach(AppModel.Tab.allCases, id: \.self) { tab in
                Tab(value: tab) { TabPage(tab: tab).toolbar(.hidden, for: .tabBar) }
            }
        }
    }
}

/// Page d'un onglet, sans autre entrée que l'onglet : changer d'onglet, ouvrir le menu « + » ou montrer un mot bref ne redessine
/// aucune page.
private struct TabPage: View {
    let tab: AppModel.Tab

    var body: some View {
        switch tab {
        case .meals: MealsView()
        case .shopping: ShoppingListView()
        case .recipes: RecipesView()
        case .tracking: TrackingView()
        }
    }
}

struct BusyOverlay: View {
    let message: String
    /// Plats déjà reçus (génération de la semaine en flux).
    var liveMeals: [String] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turn = 0.0

    var body: some View {
        VStack(spacing: 14) {
            StillPlate(items: Self.foods, side: 236, turn: turn)
                .padding(.bottom, 16)
            Text(message)
                .font(Theme.display(28, .heavy, relativeTo: .title)).tracking(-0.4)
                .foregroundStyle(Theme.ink)
            if let last = liveMeals.last {
                Text("\(liveMeals.count) repas au menu")
                    .contentTransition(.numericText())
                Text(last).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                    .lineLimit(1).id(last).transition(Motion.riseIn)
            } else {
                Text("Ça peut prendre jusqu'à une minute.")
            }
        }
        .font(Theme.text(.body))
        .foregroundStyle(Theme.budget.ink)
        .multilineTextAlignment(.center)
        .motion(value: liveMeals)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.budget.soft.ignoresSafeArea())
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 9).repeatForever(autoreverses: false)) { turn = 360 }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("busy")
    }

    private static let foods = StillPlate.arrange(["saumon", "tomate", "oeuf", "pates", "avocat"])
}

/// Feuilles ouvertes par le bouton « + » : pesée et écart du jour.
private struct QuickActionSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: shown(.weigh)) { WeighInSheet() }
            .sheet(isPresented: shown(.extra)) {
                if let day = today { QuickAddView(day: day) }
            }
    }

    /// Jour d'aujourd'hui : du planning, sinon jour libre, créé s'il manque (écart noté avant tout planning compris).
    private var today: DayPlan? {
        let today = model.today
        PlanStore.ensureFreeDay(today: today, in: context)
        let plans = (try? context.fetch(FetchDescriptor<WeeklyPlan>())) ?? []
        return PlanStore.journalDays(plans, free: PlanStore.freeDays(in: context), today: today).first { $0.day == today }
    }

    private func shown(_ action: QuickAction) -> Binding<Bool> {
        Binding(get: { model.quickAction == action }, set: { if !$0, model.quickAction == action { model.quickAction = nil } })
    }
}
