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
        if profile == nil {
            OnboardingView()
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
                    }
                    // Rappels recalculés à l'ouverture et à la sortie : plannings, coches et pesées à jour.
                    if phase != .inactive {
                        Task { await model.notifications.reschedule() }
                        model.watch.push()
                    }
                }
                .onChange(of: model.network.isOnline) { _, online in
                    guard online else { return }
                    model.recipes.fillMissing(in: context)
                    Task { await model.resumePending(in: context) }
                }
        }
    }

    private var tabs: some View {
        @Bindable var model = model
        return TabView(selection: $model.selectedTab) {
            Tab("Repas", systemImage: "fork.knife", value: AppModel.Tab.meals) {
                MealsView()
            }
            Tab("Courses", systemImage: "cart", value: AppModel.Tab.shopping) {
                ShoppingListView()
            }
            Tab("Recettes", systemImage: "bookmark", value: AppModel.Tab.recipes) {
                RecipesView()
            }
            Tab("Suivi", systemImage: "chart.line.uptrend.xyaxis", value: AppModel.Tab.tracking) {
                TrackingView()
            }
            Tab("Profil", systemImage: "person.crop.circle", value: AppModel.Tab.profile) {
                NavigationStack { SettingsView() }
            }
        }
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
        .safeAreaInset(edge: .top, spacing: 0) {
            if !model.network.isOnline {
                Label("Hors ligne : planning, journal et courses restent disponibles", systemImage: "wifi.slash")
                    .font(Theme.text(.caption, .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(Theme.wheat)
                    .accessibilityIdentifier("offlineBanner")
            }
        }
        .sheet(isPresented: $model.needsAIConsent) { AIConsentView() }
        .sheet(isPresented: $model.needsPaywall) { PaywallView() }
        .alert(
            String(localized: "Génération impossible"),
            isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

extension RootView {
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

struct BusyOverlay: View {
    let message: String
    /// Plats déjà reçus (génération de la semaine en flux).
    var liveMeals: [String] = []

    var body: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.large)
                Text(message)
                    .font(Theme.display(20, .bold, relativeTo: .headline))
                    .multilineTextAlignment(.center)
                if liveMeals.isEmpty {
                    Text("Ça peut prendre jusqu'à une minute.")
                        .font(Theme.text(.footnote))
                        .foregroundStyle(Theme.muted)
                } else {
                    Text("\(liveMeals.count) repas au menu")
                        .font(Theme.text(.subheadline, .semibold))
                        .foregroundStyle(Theme.accent)
                        .contentTransition(.numericText())
                    VStack(alignment: .leading, spacing: 6) {
                        // Plats de batch cooking au même nom : identifiés par leur rang.
                        ForEach(Array(liveMeals.suffix(5).enumerated()), id: \.offset) { _, name in
                            Label(name, systemImage: "checkmark.circle.fill")
                                .font(Theme.text(.footnote))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(1)
                                .transition(Motion.riseIn)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .motion(value: liveMeals)
                }
            }
            .padding(24)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .padding(32)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("busy")
    }
}
