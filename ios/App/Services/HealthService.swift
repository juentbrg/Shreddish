import Foundation
import HealthKit
import Observation
import ShreddishCore
import SwiftData

/// Apple Santé (spec 017, FR-1709), désactivé par défaut : pesées importées, dépense active lue,
/// apports du journal écrits (un total par jour, remplacé à chaque synchro). Hydratation activée (spec 034,
/// FR-3408) : eau des autres sources lue, eau saisie dans l'app écrite une fois par saisie.
@MainActor
@Observable
final class HealthService {
    static let enabledKey = "healthEnabled"
    /// Jours dont l'utilisateur a supprimé la pesée : jamais réimportés de Santé.
    static let ignoredDaysKey = "healthIgnoredWeightDays"

    private let store: HKHealthStore?
    private let defaults: UserDefaults
    /// Dépense active moyenne des 14 derniers jours, en kcal.
    private(set) var averageActiveKcal: Double?
    /// Dépense active du jour jusqu'ici, en kcal (bonus d'hydratation).
    private(set) var todayActiveKcal: Double?
    /// Eau bue par jour d'après Santé, autres sources que l'app (gourde connectée…), 7 derniers jours.
    private(set) var otherWater: [LocalDay: Int] = [:]
    /// Eau lue et écrite : hydratation activée (réglée par `HydrationService`).
    var includesWater = false
    private(set) var lastError: String?

    var isEnabled: Bool {
        didSet { defaults.set(isEnabled, forKey: Self.enabledKey) }
    }

    init(enabled: Bool, defaults: UserDefaults = .standard) {
        store = enabled && HKHealthStore.isHealthDataAvailable() ? HKHealthStore() : nil
        self.defaults = defaults
        isEnabled = enabled && defaults.bool(forKey: Self.enabledKey)
    }

    var isAvailable: Bool { store != nil }

    private static let readTypes: Set<HKObjectType> = [
        HKQuantityType(.bodyMass), HKQuantityType(.activeEnergyBurned),
    ]
    /// Apport écrit dans Santé : type, clé de synchro, unité, valeur tirée des totaux du jour.
    private struct Nutrient {
        let id: HKQuantityTypeIdentifier
        let key: String
        let unit: HKUnit
        let value: (MacroTotals) -> Double
    }

    private static let nutrients = [
        Nutrient(id: .dietaryEnergyConsumed, key: "kcal", unit: .kilocalorie(), value: \.kcal),
        Nutrient(id: .dietaryProtein, key: "protein", unit: .gram(), value: \.proteinG),
        Nutrient(id: .dietaryCarbohydrates, key: "carbs", unit: .gram(), value: \.carbsG),
        Nutrient(id: .dietaryFatTotal, key: "fat", unit: .gram(), value: \.fatG),
    ]

    private static let water = HKQuantityType(.dietaryWater)

    /// Active Santé : autorisations demandées (eau comprise si l'hydratation est active), puis première synchro.
    func enable(container: ModelContainer, clock: any AppClock) async {
        guard let store else { return }
        var share = Set(Self.nutrients.map { HKQuantityType($0.id) })
        var read = Self.readTypes
        if includesWater {
            share.insert(Self.water)
            read.insert(Self.water)
        }
        do {
            try await store.requestAuthorization(toShare: share, read: read)
            isEnabled = true
            await sync(container: container, clock: clock)
        } catch {
            lastError = String(localized: "Autorisation Santé refusée.")
        }
    }

    func disable() {
        isEnabled = false
        averageActiveKcal = nil
        todayActiveKcal = nil
        otherWater = [:]
    }

    /// Hydratation activée avec Santé déjà actif : autorisation de l'eau demandée (FR-3408), puis synchro.
    func requestWaterAuthorization(container: ModelContainer, clock: any AppClock) async {
        includesWater = true
        guard isEnabled, let store else { return }
        do {
            try await store.requestAuthorization(toShare: [Self.water], read: [Self.water])
        } catch {
            lastError = String(localized: "Autorisation Santé refusée.")
        }
        await sync(container: container, clock: clock)
    }

    /// Pesées importées, dépense active lue, apports des 7 derniers jours écrits.
    func sync(container: ModelContainer, clock: any AppClock) async {
        guard isEnabled, let store else { return }
        lastError = nil
        let context = container.mainContext
        await importWeights(store: store, context: context, clock: clock)
        averageActiveKcal = await activeEnergy(store: store, clock: clock)
        todayActiveKcal = await todayActiveEnergy(store: store, clock: clock)
        await exportIntake(store: store, context: context, clock: clock)
        if includesWater {
            let recent = WaterEntry.entries(from: clock.today.adding(days: -6), to: clock.today, in: context)
            await exportWater(recent, store: store, clock: clock)
            otherWater = await importWater(store: store, clock: clock)
        } else {
            otherWater = [:]
        }
    }

    private func todayActiveEnergy(store: HKHealthStore, clock: any AppClock) async -> Double? {
        let start = clock.calendar.startOfDay(for: clock.now)
        return await dailyActiveEnergy(from: start, to: clock.now, store: store, calendar: clock.calendar)[clock.today]
    }

    /// Eau des 7 derniers jours, source de l'app exclue (jamais comptée deux fois).
    private func importWater(store: HKHealthStore, clock: any AppClock) async -> [LocalDay: Int] {
        let start = clock.today.adding(days: -6).startDate(calendar: clock.calendar)
        var daily: [LocalDay: Double] = [:]
        for sample in await quantitySamples(.dietaryWater, since: start, store: store) where !Self.isOwn(sample) {
            daily[LocalDay(date: sample.startDate, calendar: clock.calendar), default: 0]
                += sample.quantity.doubleValue(for: .literUnit(with: .milli))
        }
        return daily.mapValues { Int($0.rounded()) }
    }

    /// Échantillon écrit par l'app : même bundle, ou identifiant de synchro d'une saisie (réinstallation, Watch).
    private static func isOwn(_ sample: HKQuantitySample) -> Bool {
        sample.sourceRevision.source.bundleIdentifier == Bundle.main.bundleIdentifier
            || (sample.metadata?[HKMetadataKeySyncIdentifier] as? String)?.hasPrefix(WaterEntry.syncPrefix) == true
    }

    /// Saisies de l'app écrites dans Santé, une fois chacune (identifiant de synchro, version fixe).
    func exportWater(_ entries: [WaterEntry], clock: any AppClock) async {
        guard isEnabled, includesWater, let store else { return }
        await exportWater(entries, store: store, clock: clock)
    }

    private func exportWater(_ entries: [WaterEntry], store: HKHealthStore, clock: any AppClock) async {
        guard !entries.isEmpty, store.authorizationStatus(for: Self.water) == .sharingAuthorized else { return }
        let samples = entries.map { entry in
            HKQuantitySample(
                type: Self.water, quantity: HKQuantity(unit: .literUnit(with: .milli), doubleValue: Double(entry.ml)),
                start: entry.drankAt, end: entry.drankAt,
                metadata: [HKMetadataKeySyncIdentifier: entry.syncIdentifier, HKMetadataKeySyncVersion: 1]
            )
        }
        do { try await store.save(samples) } catch { lastError = String(localized: "Écriture dans Santé impossible.") }
    }

    /// Saisie annulée : retirée de Santé aussi.
    func deleteWater(syncIdentifier: String) async {
        guard isEnabled, includesWater, let store,
              store.authorizationStatus(for: Self.water) == .sharingAuthorized else { return }
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeySyncIdentifier, allowedValues: [syncIdentifier])
        _ = try? await store.deleteObjects(of: Self.water, predicate: predicate)
    }

    /// Pesée supprimée dans l'app : celle de Santé, laissée en place, ne revient pas à la prochaine synchro.
    func ignoreWeight(on day: LocalDay) {
        let days = Set(defaults.array(forKey: Self.ignoredDaysKey) as? [Int] ?? []).union([day.key])
        defaults.set(days.sorted().suffix(120).map { $0 }, forKey: Self.ignoredDaysKey)
    }

    private func importWeights(store: HKHealthStore, context: ModelContext, clock: any AppClock) async {
        let since = clock.calendar.date(byAdding: .day, value: -60, to: clock.now) ?? clock.now
        let samples = await quantitySamples(.bodyMass, since: since, store: store)
            .filter { $0.sourceRevision.source.bundleIdentifier != Bundle.main.bundleIdentifier }
            .map { (date: $0.endDate, kg: $0.quantity.doubleValue(for: .gramUnit(with: .kilo))) }
        let existing = Set(((try? context.fetch(FetchDescriptor<WeightEntry>())) ?? []).map(\.day))
            .union((defaults.array(forKey: Self.ignoredDaysKey) as? [Int] ?? []).map(LocalDay.init(key:)))
        let points = HealthImport.newWeights(samples: samples, existing: existing, calendar: clock.calendar)
        for point in points {
            context.insert(WeightEntry(day: point.day, weightKg: point.weightKg, recordedAt: clock.now))
        }
        if !points.isEmpty { try? context.save() }
    }

    /// Moyenne par jour renseigné, nil sous 10 jours sur 14 (FR-1709).
    private func activeEnergy(store: HKHealthStore, clock: any AppClock) async -> Double? {
        let days = EnergyCalibration.activeWindowDays
        let start = clock.calendar.startOfDay(for: clock.calendar.date(byAdding: .day, value: -days, to: clock.now) ?? clock.now)
        let end = clock.calendar.startOfDay(for: clock.now)
        let daily = await dailyActiveEnergy(from: start, to: end, store: store, calendar: clock.calendar)
        return EnergyCalibration.averageActiveKcal(daily: daily, today: clock.today)
    }

    private func exportIntake(store: HKHealthStore, context: ModelContext, clock: any AppClock) async {
        let today = clock.today
        let planned = PlanStore.activePlans(in: context).flatMap(\.days)
        // Jours sans planning (FR-018e) : leurs écarts aussi, sans doubler un jour de planning.
        let covered = Set(planned.map(\.dayKey))
        let days = (planned + PlanStore.freeDays(in: context).filter { !covered.contains($0.dayKey) })
            .filter { $0.day <= today && $0.day >= today.adding(days: -6) }
        // Types refusés dans Santé laissés de côté : un refus partiel n'empêche pas d'écrire le reste.
        let nutrients = Self.nutrients.filter { store.authorizationStatus(for: HKQuantityType($0.id)) == .sharingAuthorized }
        guard !nutrients.isEmpty else { return }
        await clearEmptyDays(days.filter { $0.actualTotals.kcal <= 0 }.map(\.day), nutrients: nutrients, store: store)
        var samples: [HKQuantitySample] = []
        let version = Int(clock.now.timeIntervalSince1970)
        for day in days {
            let totals = day.actualTotals
            guard totals.kcal > 0 else { continue }
            let start = day.day.startDate(calendar: clock.calendar)
            let end = min(clock.now, clock.calendar.date(byAdding: .day, value: 1, to: start) ?? start)
            for nutrient in nutrients {
                let metadata: [String: Any] = [
                    HKMetadataKeySyncIdentifier: HealthImport.syncIdentifier(day: day.day, nutrient: nutrient.key),
                    HKMetadataKeySyncVersion: version,
                ]
                samples.append(HKQuantitySample(
                    type: HKQuantityType(nutrient.id), quantity: HKQuantity(unit: nutrient.unit, doubleValue: nutrient.value(totals)),
                    start: start, end: max(start, end), metadata: metadata
                ))
            }
        }
        guard !samples.isEmpty else { return }
        do { try await store.save(samples) } catch { lastError = String(localized: "Écriture dans Santé impossible.") }
    }

    /// Journal vidé (repas décoché, écart supprimé) : le total déjà écrit ce jour-là est retiré de Santé.
    private func clearEmptyDays(_ days: [LocalDay], nutrients: [Nutrient], store: HKHealthStore) async {
        guard !days.isEmpty else { return }
        for nutrient in nutrients {
            let written = HKQuery.predicateForObjects(
                withMetadataKey: HKMetadataKeySyncIdentifier,
                allowedValues: days.map { HealthImport.syncIdentifier(day: $0, nutrient: nutrient.key) }
            )
            _ = try? await store.deleteObjects(of: HKQuantityType(nutrient.id), predicate: written)
        }
    }

    /// Dépense active par jour, calculée par Santé : iPhone et Apple Watch portés ensemble ne comptent qu'une fois.
    private func dailyActiveEnergy(
        from start: Date, to end: Date, store: HKHealthStore, calendar: Calendar
    ) async -> [LocalDay: Double] {
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.activeEnergyBurned), predicate: HKQuery.predicateForSamples(
                withStart: start, end: end
            )),
            options: .cumulativeSum, anchorDate: calendar.startOfDay(for: start), intervalComponents: DateComponents(day: 1)
        )
        guard let result = try? await descriptor.result(for: store) else { return [:] }
        var daily: [LocalDay: Double] = [:]
        for day in result.statistics() {
            guard let sum = day.sumQuantity() else { continue }
            daily[LocalDay(date: day.startDate, calendar: calendar)] = sum.doubleValue(for: .kilocalorie())
        }
        return daily
    }

    private func quantitySamples(
        _ identifier: HKQuantityTypeIdentifier, since start: Date, store: HKHealthStore
    ) async -> [HKQuantitySample] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(identifier), predicate: HKQuery.predicateForSamples(
                withStart: start, end: nil
            ))],
            sortDescriptors: [SortDescriptor(\.endDate)]
        )
        return (try? await descriptor.result(for: store)) ?? []
    }
}
