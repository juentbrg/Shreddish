import Foundation
import Observation
import ShreddishCore
import SwiftData

/// Hydratation (spec 034), désactivée par défaut : objectif du jour, saisies, rappels pour boire, eau de Santé.
@MainActor
@Observable
final class HydrationService {
    static let settingsKey = "hydrationSettings"
    static let snoozeKey = "hydrationSnoozedUntil"

    private let defaults: UserDefaults
    private weak var model: AppModel?
    private var container: ModelContainer?

    var settings: HydrationSettings {
        didSet {
            guard settings != oldValue else { return }
            if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.settingsKey) }
            model?.health.includesWater = settings.enabled
            if settings.enabled, !oldValue.enabled, let model, let container {
                // Santé déjà actif : autorisation de l'eau demandée à l'activation (FR-3408).
                Task { await model.health.requestWaterAuthorization(container: container, clock: model.clock) }
            }
            if !settings.enabled { snoozedUntil = nil }
            Task { await model?.notifications.reschedule() }
        }
    }

    /// « Plus tard » touché sur un rappel : aucun rappel pour boire avant (gardé entre deux reprogrammations).
    private(set) var snoozedUntil: Date? {
        didSet { defaults.set(snoozedUntil, forKey: Self.snoozeKey) }
    }

    /// Incrémenté à chaque saisie ou annulation : carte et journal recalculés.
    private(set) var revision = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        settings = defaults.data(forKey: Self.settingsKey)
            .flatMap { try? JSONDecoder().decode(HydrationSettings.self, from: $0) } ?? HydrationSettings()
        snoozedUntil = defaults.object(forKey: Self.snoozeKey) as? Date
    }

    func attach(model: AppModel, container: ModelContainer) {
        self.model = model
        self.container = container
        model.health.includesWater = settings.enabled
    }

    // MARK: Objectif et bu

    /// Objectif du jour (FR-3402) : poids le plus récent, sport moyen du jour, dépense active Santé.
    /// `manual` faux : calcul automatique même si un objectif manuel est posé (réglages).
    func goalMl(in context: ModelContext, includeTodayActivity: Bool = true, manual: Bool = true) -> Int {
        let profile = (try? context.fetch(FetchDescriptor<Profile>()))?.first
        let latest = (try? context.fetch(FetchDescriptor<WeightEntry>(sortBy: [SortDescriptor(\.dayKey, order: .reverse)])))?.first
        let weight = latest?.weightKg ?? profile?.weightKg
        // Pas de jours d'entraînement dans le profil : charge de la semaine répartie sur 7 jours (spec 034, note).
        let training = profile?.training.map { $0.sessionsPerWeek * $0.minutesPerSession / 7 } ?? 0
        var extra = 0
        if includeTodayActivity, let health = model?.health, let today = health.todayActiveKcal, let average = health.averageActiveKcal {
            extra = Int((today - average).rounded())
        }
        return HydrationGoal.dailyMl(
            weightKg: weight, trainingMinutes: training, extraActiveKcal: extra, manualMl: manual ? settings.manualGoalMl : nil
        )
    }

    /// Bu par jour : saisies de l'app et eau des autres sources Santé (comptée une fois).
    func drunk(from: LocalDay, to: LocalDay, in context: ModelContext) -> [LocalDay: Int] {
        var totals = WaterEntry.totals(WaterEntry.entries(from: from, to: to, in: context))
        for (day, ml) in model?.health.otherWater ?? [:] where day >= from && day <= to {
            totals[day, default: 0] += ml
        }
        return totals
    }

    func input(in context: ModelContext, clock: any AppClock) -> HydrationInput {
        let today = clock.today
        return HydrationInput(
            settings: settings, goalTodayMl: goalMl(in: context), goalLaterMl: goalMl(in: context, includeTodayActivity: false),
            drunkTodayMl: drunk(from: today, to: today, in: context)[today] ?? 0,
            snoozedUntil: snoozedUntil.flatMap { $0 > clock.now ? $0 : nil }
        )
    }

    // MARK: Saisies

    /// Eau bue (carte du jour, action « J'ai bu ») : enregistrée, écrite dans Santé, rappels recalculés.
    func add(ml: Int, context: ModelContext) async {
        guard let model, ml > 0 else { return }
        let entry = WaterEntry(day: model.clock.today, ml: ml, at: model.clock.now)
        context.insert(entry)
        try? context.save()
        snoozedUntil = nil
        revision += 1
        await model.health.exportWater([entry], clock: model.clock)
        await model.notifications.reschedule()
    }

    /// Dernière saisie du jour retirée, de Santé aussi.
    func undoLast(context: ModelContext) async {
        guard let model, let last = WaterEntry.entries(from: model.clock.today, to: model.clock.today, in: context).first else { return }
        let identifier = last.syncIdentifier
        context.delete(last)
        try? context.save()
        revision += 1
        await model.health.deleteWater(syncIdentifier: identifier)
        await model.notifications.reschedule()
    }

    /// « Plus tard » : 30 min sans rappel pour boire.
    func snooze() async {
        guard let model else { return }
        snoozedUntil = model.clock.now.addingTimeInterval(TimeInterval(HydrationPlan.snoozeMinutes * 60))
        await model.notifications.reschedule()
    }

    /// « Tout supprimer » : réglages par défaut (désactivée), report oublié.
    func reset() {
        settings = HydrationSettings()
        snoozedUntil = nil
        defaults.removeObject(forKey: Self.settingsKey)
        defaults.removeObject(forKey: Self.snoozeKey)
    }

    /// Action « J'ai bu » d'une notification.
    func addGlass() async {
        guard let container else { return }
        await add(ml: settings.glassMl, context: container.mainContext)
    }
}
