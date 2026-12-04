import Foundation
import SwiftData

/// Profil unique de l'utilisateur (data-model.md). Enums stockés en raw values.
@Model
public final class Profile {
    public var sexRaw: String
    /// Âge dérivé de la date de naissance : jamais périmé.
    public var birthDate: Date
    public var heightCm: Double
    /// Poids courant ; mis à jour par la dernière pesée acceptée (FR-017).
    public var weightKg: Double
    public var activityRaw: String
    public var goalRaw: String
    public var proteinPerKg: Double?
    public var fatPerKg: Double?
    public var calorieAdjustment: Double?
    public var disclaimerAcceptedAt: Date?
    // Spec 002 (SchemaV2), optionnels pour la migration légère depuis V1.
    /// `DailyActivity` ; `nil` : ancien `activity` utilisé (FR-104).
    public var dailyActivityRaw: String?
    public var trainingSessionsPerWeek: Int?
    public var trainingMinutes: Int?
    public var trainingIntensityRaw: String?
    /// Ajustement de calibration par les pesées, en kcal.
    public var tdeeAdjustmentKcal: Double?
    public var lastCalibrationAt: Date?
    /// `nil` = actif (FR-109).
    public var autoCalibrate: Bool?

    public init(
        sex: Sex, birthDate: Date, heightCm: Double, weightKg: Double, activity: ActivityLevel, goal: Goal
    ) {
        sexRaw = sex.rawValue
        self.birthDate = birthDate
        self.heightCm = heightCm
        self.weightKg = weightKg
        activityRaw = activity.rawValue
        goalRaw = goal.rawValue
    }

    public var sex: Sex {
        get { Sex(rawValue: sexRaw) ?? .male }
        set { sexRaw = newValue.rawValue }
    }

    public var activity: ActivityLevel {
        get { ActivityLevel(rawValue: activityRaw) ?? .moderate }
        set { activityRaw = newValue.rawValue }
    }

    public var goal: Goal {
        get { Goal(rawValue: goalRaw) ?? .cut }
        set { goalRaw = newValue.rawValue }
    }

    public var dailyActivity: DailyActivity? {
        get { dailyActivityRaw.flatMap(DailyActivity.init(rawValue:)) }
        set { dailyActivityRaw = newValue?.rawValue }
    }

    public var training: TrainingLoad? {
        get {
            guard let sessions = trainingSessionsPerWeek, let minutes = trainingMinutes,
                  let intensity = trainingIntensityRaw.flatMap(TrainingIntensity.init(rawValue:)) else { return nil }
            return TrainingLoad(sessionsPerWeek: sessions, minutesPerSession: minutes, intensity: intensity)
        }
        set {
            trainingSessionsPerWeek = newValue?.sessionsPerWeek
            trainingMinutes = newValue?.minutesPerSession
            trainingIntensityRaw = newValue?.intensity.rawValue
        }
    }

    public var isAutoCalibrationOn: Bool {
        get { autoCalibrate ?? true }
        set { autoCalibrate = newValue }
    }

    public func age(on date: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.year], from: birthDate, to: date).year ?? 0
    }

    public func input(clock: any AppClock) -> ProfileInput {
        ProfileInput(
            sex: sex, age: age(on: clock.now, calendar: clock.calendar), heightCm: heightCm, weightKg: weightKg,
            activity: activity, goal: goal, proteinPerKg: proteinPerKg, fatPerKg: fatPerKg,
            calorieAdjustment: calorieAdjustment, dailyActivity: dailyActivity, training: training,
            tdeeAdjustmentKcal: tdeeAdjustmentKcal ?? 0
        )
    }

    /// Cibles du jour ; protéines adaptées au budget sans réglage manuel (spec 027, FR-2717).
    public func targets(clock: any AppClock) -> NutritionTargets? {
        var input = input(clock: clock)
        if let perKg = budgetProteinPerKg(input) { input.proteinPerKg = perKg }
        return try? NutritionCalculator.targets(for: input)
    }

    /// Protéines réduites par le budget (g/kg) ; `nil` : réglage manuel, ou valeur de l'objectif qui tient.
    public func budgetProteinPerKg(clock: any AppClock) -> Double? {
        budgetProteinPerKg(input(clock: clock))
    }

    /// Réglage manuel des protéines au-dessus de ce que permet le budget (FR-2717) : à signaler.
    public func manualProteinExceedsBudget(clock: any AppClock) -> Bool {
        guard let perKg = proteinPerKg, let budget = deviceBudget() else { return false }
        var input = input(clock: clock)
        input.proteinPerKg = nil
        return BudgetProtein.fits(input, perKg: perKg, budget: budget) == false
    }

    private func budgetProteinPerKg(_ input: ProfileInput) -> Double? {
        guard proteinPerKg == nil, let budget = deviceBudget() else { return nil }
        return BudgetProtein.perKg(for: input, budget: budget)
    }

    /// Variété retenue (FR-2720) : réglage de l'utilisateur, sinon adaptée au budget ; équilibré sans préférences.
    public func variety(clock: any AppClock) -> Variety {
        guard let budget = deviceBudget() else { return Variety.choice() ?? .balanced }
        return BudgetProtein.variety(for: input(clock: clock), budget: budget)
    }

    /// Variété que choisirait le réglage automatique, même avec un choix manuel (avertissement au-dessus).
    public func adaptedVariety(clock: any AppClock) -> Variety? {
        deviceBudget().map { BudgetProtein.adaptedVariety(for: input(clock: clock), budget: $0) }
    }

    /// Budget de l'appareil pour une portion, en euros France (préférences, foyer, niveau de prix, astuces, variété).
    private func deviceBudget() -> BudgetProtein.Budget? {
        guard let context = modelContext,
              let preferences = (try? context.fetch(FetchDescriptor<Preferences>()))?.first else { return nil }
        let factor = UserDefaults.standard.object(forKey: PriceLevel.factorKey) as? Double ?? 1
        let members = (try? context.fetch(FetchDescriptor<HouseholdMember>())) ?? []
        let share = (1 + members.reduce(0) { $0 + $1.portion }) * (factor > 0 ? factor : 1)
        let prompt = preferences.promptPreferences
        return BudgetProtein.Budget(
            weeklyCeilingEur: preferences.budgetCeiling / share, basis: .checkout, excluded: prompt.dislikedFoods,
            allergies: prompt.allergies, diets: prompt.diets ?? [], accepted: Set(prompt.acceptedSmartBuys),
            variety: preferences.varietyChoice ?? .balanced, autoVariety: preferences.varietyChoice == nil
        )
    }
}
