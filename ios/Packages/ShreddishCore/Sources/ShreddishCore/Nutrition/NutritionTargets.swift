import Foundation

/// Kcal et macros d'un repas, d'une journée ou d'une cible.
public struct MacroTotals: Codable, Sendable, Equatable {
    public var kcal: Double
    public var proteinG: Double
    public var carbsG: Double
    public var fatG: Double

    public init(kcal: Double, proteinG: Double, carbsG: Double, fatG: Double) {
        self.kcal = kcal
        self.proteinG = proteinG
        self.carbsG = carbsG
        self.fatG = fatG
    }

    public static let zero = MacroTotals(kcal: 0, proteinG: 0, carbsG: 0, fatG: 0)

    /// Kcal recalculées depuis les macros (4 / 4 / 9).
    public var kcalFromMacros: Double { 4 * proteinG + 4 * carbsG + 9 * fatG }

    public static func + (lhs: MacroTotals, rhs: MacroTotals) -> MacroTotals {
        MacroTotals(
            kcal: lhs.kcal + rhs.kcal,
            proteinG: lhs.proteinG + rhs.proteinG,
            carbsG: lhs.carbsG + rhs.carbsG,
            fatG: lhs.fatG + rhs.fatG
        )
    }

    public static func += (lhs: inout MacroTotals, rhs: MacroTotals) {
        lhs.kcal += rhs.kcal
        lhs.proteinG += rhs.proteinG
        lhs.carbsG += rhs.carbsG
        lhs.fatG += rhs.fatG
    }

    public static func - (lhs: MacroTotals, rhs: MacroTotals) -> MacroTotals {
        MacroTotals(
            kcal: lhs.kcal - rhs.kcal,
            proteinG: lhs.proteinG - rhs.proteinG,
            carbsG: lhs.carbsG - rhs.carbsG,
            fatG: lhs.fatG - rhs.fatG
        )
    }

    /// Valeurs arrondies à l'unité.
    public var rounded: MacroTotals {
        MacroTotals(
            kcal: kcal.rounded(), proteinG: proteinG.rounded(),
            carbsG: carbsG.rounded(), fatG: fatG.rounded()
        )
    }
}

extension Sequence where Element == MacroTotals {
    public func sum() -> MacroTotals { reduce(.zero, +) }
}

public enum TargetWarning: String, Codable, Sendable, Equatable {
    /// Cible ramenée au plancher de sécurité (FR-004).
    case floorApplied = "floor_applied"
    /// Lipides abaissés sous 0,8 g/kg (jusqu'à 0,6) pour garder des glucides ≥ 0 (FR-003).
    case fatReduced = "fat_reduced"
    /// Glucides à 0 : protéines + lipides minimum dépassent déjà la cible.
    case carbsAtZero = "carbs_at_zero"
    /// IMC sous 18,5 : pas de déficit, cible à l'entretien (spec 017, FR-1714).
    case underweightNoDeficit = "underweight_no_deficit"
}

/// Étapes du calcul, affichées à l'utilisateur (FR-005). Valeurs non arrondies.
public struct CalculationBreakdown: Codable, Sendable, Equatable {
    public var bmr: Double
    public var activityFactor: Double
    public var tdee: Double
    public var calorieAdjustment: Double
    public var adjustedKcal: Double
    public var floorKcal: Double
    public var proteinPerKg: Double
    public var fatPerKg: Double
    // Spec 002, optionnels : les cibles enregistrées par la v1 se décodent toujours.
    /// Facteur d'activité quotidienne hors sport ; `nil` pour l'ancien niveau unique.
    public var dailyActivityFactor: Double?
    /// Dépense sport moyenne par jour.
    public var exerciseKcalPerDay: Double?
    /// Ajustement de calibration appliqué.
    public var calibrationKcal: Double?
}

/// Cibles quotidiennes dérivées du profil, arrondies à l'unité en fin de calcul.
public struct NutritionTargets: Codable, Sendable, Equatable {
    public var bmr: Int
    public var tdee: Int
    public var targetKcal: Int
    public var proteinG: Int
    public var carbsG: Int
    public var fatG: Int
    public var floorApplied: Bool
    public var warnings: [TargetWarning]
    public var breakdown: CalculationBreakdown

    public var macros: MacroTotals {
        MacroTotals(
            kcal: Double(targetKcal), proteinG: Double(proteinG),
            carbsG: Double(carbsG), fatG: Double(fatG)
        )
    }
}

/// Lignes arrondies de « D'où vient ta cible » (QA 2026-12-14) : chaque total affiché est la somme exacte des lignes
/// affichées (base + activité + sport + pesées = dépense ; dépense + objectif + plancher = cible). Les totaux gardent
/// leur arrondi (la cible reste celle des autres écrans) ; l'écart d'arrondi va aux lignes au plus fort reste.
public struct TargetLadder: Sendable, Equatable {
    public var bmr: Int
    /// Activité au quotidien (ou ancien niveau unique).
    public var activity: Int
    /// Sport, moyenne par jour ; `nil` pour l'ancien niveau unique.
    public var exercise: Int?
    /// Ajustement par les pesées ; `nil` s'il est sous 1 kcal (ligne masquée).
    public var calibration: Int?
    public var tdee: Int
    public var goal: Int
    /// Plancher de sécurité ; `nil` s'il ne s'applique pas.
    public var floor: Int?
    public var target: Int

    /// Entiers de somme `total`, au plus près des valeurs (méthode du plus fort reste).
    public static func apportion(_ values: [Double], total: Int) -> [Int] {
        guard !values.isEmpty else { return [] }
        var result = values.map { Int($0.rounded(.down)) }
        var gap = total - result.reduce(0, +)
        let order = values.indices.sorted { (values[$0] - values[$0].rounded(.down)) > (values[$1] - values[$1].rounded(.down)) }
        for index in order where gap > 0 {
            result[index] += 1
            gap -= 1
        }
        // Écart plus grand que le nombre de lignes (valeurs incohérentes) : sur la plus grande ligne.
        if gap != 0, let largest = values.indices.max(by: { abs(values[$0]) < abs(values[$1]) }) { result[largest] += gap }
        return result
    }
}

extension CalculationBreakdown {
    public func ladder(targetKcal: Int, floorApplied: Bool) -> TargetLadder {
        let bmrRounded = Int(bmr.rounded())
        let tdeeRounded = Int(tdee.rounded())
        var steps: [Double] = []
        if let daily = dailyActivityFactor {
            steps = [bmr * (daily - 1), exerciseKcalPerDay ?? 0]
        } else {
            steps = [bmr * (activityFactor - 1)]
        }
        let calibration = calibrationKcal.flatMap { abs($0) >= 1 ? $0 : nil }
        if let calibration { steps.append(calibration) }
        let up = TargetLadder.apportion(steps, total: tdeeRounded - bmrRounded)
        let goalKcal = tdee * calorieAdjustment
        var down = [goalKcal]
        if floorApplied { down.append(floorKcal - (tdee + goalKcal)) }
        let downRounded = TargetLadder.apportion(down, total: targetKcal - tdeeRounded)
        return TargetLadder(
            bmr: bmrRounded, activity: up[0], exercise: dailyActivityFactor == nil ? nil : up[1],
            calibration: calibration == nil ? nil : up[up.count - 1], tdee: tdeeRounded,
            goal: downRounded[0], floor: floorApplied ? downRounded[1] : nil, target: targetKcal
        )
    }
}
