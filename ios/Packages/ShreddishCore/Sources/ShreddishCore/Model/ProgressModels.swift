import Foundation
import SwiftData

/// Mensurations d'un jour, en cm (spec 017, FR-1708). Prêt pour CloudKit.
@Model
public final class BodyMeasurement {
    public var id = UUID()
    public var dayKey = 0
    public var waistCm: Double?
    public var hipsCm: Double?
    public var chestCm: Double?
    public var armCm: Double?
    public var thighCm: Double?
    public var recordedAt = Date()

    public init(day: LocalDay, recordedAt: Date) {
        dayKey = day.key
        self.recordedAt = recordedAt
    }

    public var day: LocalDay { LocalDay(key: dayKey) }
    public var isEmpty: Bool { [waistCm, hipsCm, chestCm, armCm, thighCm].allSatisfy { $0 == nil } }
}

/// Photo de progrès privée : sur l'appareil (et iCloud plus tard), jamais envoyée à l'IA (FR-1708).
@Model
public final class ProgressPhoto {
    public var id = UUID()
    public var dayKey = 0
    /// Face, profil, dos.
    public var poseRaw = "front"
    @Attribute(.externalStorage) public var imageData: Data?
    public var createdAt = Date()

    public init(day: LocalDay, pose: String, imageData: Data, createdAt: Date) {
        dayKey = day.key
        poseRaw = pose
        self.imageData = imageData
        self.createdAt = createdAt
    }

    public var day: LocalDay { LocalDay(key: dayKey) }
}

/// Bilan d'un mois : poids, tour de taille, adhérence au plan.
public struct MonthlyReport: Equatable, Sendable {
    public var firstWeight: Double?
    public var lastWeight: Double?
    public var waistChange: Double?
    /// Repas cochés « mangé » ÷ repas prévus jusqu'à aujourd'hui.
    public var adherence: Double?
    public var mealsEaten: Int
    public var mealsPlanned: Int
    public var weighIns: Int
    /// Courbe des pesées du mois ramenée à [0, 1] sur les deux axes (FR-1718) : forme seule, sans kilos,
    /// partageable sans donnée sensible. Vide sous 2 pesées.
    public var curve: [CurvePoint] = []

    public var weightChange: Double? {
        guard let firstWeight, let lastWeight else { return nil }
        return lastWeight - firstWeight
    }

    /// Bilan des 30 derniers jours jusqu'à `today` inclus.
    public static func make(
        today: LocalDay, weights: [WeightPoint], measurements: [(day: LocalDay, waist: Double?)],
        meals: [(day: LocalDay, status: MealStatus)]
    ) -> MonthlyReport {
        let start = today.adding(days: -29)
        let inRange: (LocalDay) -> Bool = { start <= $0 && $0 <= today }
        let monthWeights = weights.filter { inRange($0.day) }.sorted { $0.day < $1.day }
        let waists = measurements.filter { inRange($0.day) }.sorted { $0.day < $1.day }.compactMap(\.waist)
        let pastMeals = meals.filter { inRange($0.day) }
        let eaten = pastMeals.filter { $0.status == .eaten }.count
        return MonthlyReport(
            firstWeight: monthWeights.first?.weightKg, lastWeight: monthWeights.count > 1 ? monthWeights.last?.weightKg : nil,
            waistChange: waists.count > 1 ? waists.last! - waists.first! : nil,
            adherence: pastMeals.isEmpty ? nil : Double(eaten) / Double(pastMeals.count),
            mealsEaten: eaten, mealsPlanned: pastMeals.count, weighIns: monthWeights.count,
            curve: CurvePoint.normalized(monthWeights, from: start, days: 29)
        )
    }
}

/// Jour d'un planning vu par le bilan (statuts de ses repas). Un même jour peut figurer dans plusieurs plannings :
/// jour commencé gardé dans l'historique puis recopié dans le nouveau planning (spec 021).
public struct PlannedDayMeals: Sendable {
    public var day: LocalDay
    public var statuses: [MealStatus]
    public var isCurrent: Bool
    public var createdAt: Date

    public init(day: LocalDay, statuses: [MealStatus], isCurrent: Bool, createdAt: Date) {
        self.day = day
        self.statuses = statuses
        self.isCurrent = isCurrent
        self.createdAt = createdAt
    }
}

extension MonthlyReport {
    /// Repas suivis jusqu'à `today` sur tous les plannings (historique compris), un seul exemplaire par jour : celui du
    /// planning actif, sinon du plus récent. Partagé avec Android (`MonthlyReport.trackedMeals`).
    public static func trackedMeals(_ days: [PlannedDayMeals], through today: LocalDay) -> [(day: LocalDay, status: MealStatus)] {
        var kept: [Int: PlannedDayMeals] = [:]
        for day in days where day.day <= today {
            guard let other = kept[day.day.key] else {
                kept[day.day.key] = day
                continue
            }
            if (day.isCurrent ? 1 : 0, day.createdAt) > (other.isCurrent ? 1 : 0, other.createdAt) { kept[day.day.key] = day }
        }
        return kept.values.sorted { $0.day < $1.day }.flatMap { day in day.statuses.map { (day: day.day, status: $0) } }
    }

    /// Même chose depuis les plannings enregistrés.
    public static func trackedMeals(plans: [WeeklyPlan], through today: LocalDay) -> [(day: LocalDay, status: MealStatus)] {
        trackedMeals(plans.flatMap { plan in
            plan.days.map {
                PlannedDayMeals(day: $0.day, statuses: $0.sortedMeals.map(\.status), isCurrent: plan.isCurrent, createdAt: plan.createdAt)
            }
        }, through: today)
    }
}

/// Point d'une courbe normalisée : `x` jour dans la période, `y` valeur, tous deux dans [0, 1].
public struct CurvePoint: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    /// Pesées placées par jour ; écart vertical d'au moins 1 kg pour qu'une variation de 200 g ne paraisse pas
    /// spectaculaire.
    static func normalized(_ points: [WeightPoint], from start: LocalDay, days: Int) -> [CurvePoint] {
        guard points.count >= 2, days > 0 else { return [] }
        let values = points.map(\.weightKg)
        let low = values.min() ?? 0
        let high = values.max() ?? 0
        let span = max(high - low, 1)
        let middle = (high + low) / 2
        return points.map { point in
            CurvePoint(
                x: min(max(Double(point.day.days(since: start)) / Double(days), 0), 1),
                y: min(max((point.weightKg - middle) / span + 0.5, 0), 1)
            )
        }
    }
}
