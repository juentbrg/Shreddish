import Foundation
import SwiftData

/// Personne du foyer en plus de l'utilisateur (spec 017, FR-1704) : mêmes plats, sa propre portion.
/// Prêt pour CloudKit : valeurs par défaut partout, aucun attribut unique.
@Model
public final class HouseholdMember {
    public static let portionRange = 0.25...2.5

    public var id = UUID()
    public var name = ""
    public var createdAt = Date()
    /// Portion par rapport à celle de l'utilisateur (1 = même assiette). Recalculée depuis le profil si présent.
    public var portion = 1.0
    // Profil facultatif : portion déduite de ses propres besoins.
    public var sexRaw: String?
    public var birthDate: Date?
    public var heightCm: Double?
    public var weightKg: Double?
    public var activityRaw: String?
    public var goalRaw: String?
    /// Allergies du membre (SchemaV15) : mêmes plats pour tout le foyer, donc vérifiées sur chaque repas.
    public var allergies: [String]?

    public init(name: String, portion: Double = 1, createdAt: Date = .now) {
        self.name = name
        self.portion = Self.clamp(portion)
        self.createdAt = createdAt
    }

    public var allergyList: [String] {
        get { allergies ?? [] }
        set { allergies = newValue.isEmpty ? nil : newValue }
    }

    public var hasProfile: Bool { profileInput(on: .now, calendar: .current) != nil }

    /// Entrée du calcul des besoins, nil sans profil complet.
    public func profileInput(on date: Date, calendar: Calendar) -> ProfileInput? {
        guard let sex = sexRaw.flatMap(Sex.init(rawValue:)), let birthDate, let heightCm, let weightKg,
              let raw = activityRaw, let goal = goalRaw.flatMap(Goal.init(rawValue:)) else { return nil }
        let age = calendar.dateComponents([.year], from: birthDate, to: date).year ?? 0
        if let detailed = MemberActivity(raw: raw) {
            return ProfileInput(
                sex: sex, age: age, heightCm: heightCm, weightKg: weightKg, activity: .moderate, goal: goal,
                dailyActivity: detailed.daily, training: detailed.training
            )
        }
        guard let activity = ActivityLevel(rawValue: raw) else { return nil }
        return ProfileInput(sex: sex, age: age, heightCm: heightCm, weightKg: weightKg, activity: activity, goal: goal)
    }

    /// Activité du membre sur l'échelle de l'onboarding ; ancien niveau unique converti au plus proche pour
    /// l'affichage. Écrire la même activité que celle affichée garde la valeur enregistrée (un ancien niveau reste
    /// tel quel, donc ses kcal et sa portion ne changent pas tant que l'activité n'est pas modifiée).
    public var activity: MemberActivity? {
        get { MemberActivity.decode(activityRaw) }
        set { activityRaw = newValue.map { MemberActivity.encode($0, keeping: activityRaw) } }
    }

    public func targets(clock: any AppClock) -> NutritionTargets? {
        profileInput(on: clock.now, calendar: clock.calendar).flatMap { try? NutritionCalculator.targets(for: $0) }
    }

    /// Portion recalculée depuis le profil : ses kcal ÷ celles de l'utilisateur.
    public func refreshPortion(mainKcal: Int, clock: any AppClock) {
        guard mainKcal > 0, let targets = targets(clock: clock) else { return }
        portion = Self.clamp(Double(targets.targetKcal) / Double(mainKcal))
    }

    static func clamp(_ value: Double) -> Double {
        min(max(value, portionRange.lowerBound), portionRange.upperBound)
    }
}

/// Activité d'un membre du foyer, sur l'échelle de l'onboarding (QA 2026-12-14) : activité hors sport et
/// entraînement. Codée dans `activityRaw` (« daily=light;sessions=3;minutes=60;intensity=moderate ») : aucun champ
/// ajouté au schéma ; une ancienne valeur (niveau unique `ActivityLevel`) reste lue telle quelle.
public struct MemberActivity: Sendable, Equatable {
    public var daily: DailyActivity
    public var training: TrainingLoad

    public static let standard = MemberActivity(daily: .light, training: .defaultLoad)

    public init(daily: DailyActivity, training: TrainingLoad) {
        self.daily = daily
        self.training = training
    }

    public init?(raw: String) {
        let fields = Dictionary(
            raw.split(separator: ";").compactMap { part -> (String, String)? in
                let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
                return pair.count == 2 ? (pair[0], pair[1]) : nil
            },
            uniquingKeysWith: { first, _ in first }
        )
        guard let daily = fields["daily"].flatMap(DailyActivity.init(rawValue:)),
              let sessions = fields["sessions"].flatMap(Int.init), let minutes = fields["minutes"].flatMap(Int.init),
              let intensity = fields["intensity"].flatMap(TrainingIntensity.init(rawValue:)) else { return nil }
        self.init(daily: daily, training: TrainingLoad(sessionsPerWeek: sessions, minutesPerSession: minutes, intensity: intensity))
    }

    /// Ancien niveau unique : activité hors sport et séances qui en donnent à peu près le facteur.
    public init(legacy: ActivityLevel) {
        switch legacy {
        case .sedentary: self.init(daily: .sedentary, training: TrainingLoad(sessionsPerWeek: 0, minutesPerSession: 60, intensity: .moderate))
        case .light: self.init(daily: .sedentary, training: TrainingLoad(sessionsPerWeek: 2, minutesPerSession: 60, intensity: .moderate))
        case .moderate: self.init(daily: .light, training: TrainingLoad(sessionsPerWeek: 4, minutesPerSession: 60, intensity: .moderate))
        case .active: self.init(daily: .light, training: TrainingLoad(sessionsPerWeek: 6, minutesPerSession: 60, intensity: .moderate))
        case .veryActive: self.init(daily: .active, training: TrainingLoad(sessionsPerWeek: 6, minutesPerSession: 60, intensity: .intense))
        }
    }

    /// Activité affichée : codée, sinon ancien niveau converti.
    public static func decode(_ raw: String?) -> MemberActivity? {
        guard let raw else { return nil }
        return MemberActivity(raw: raw) ?? ActivityLevel(rawValue: raw).map(MemberActivity.init(legacy:))
    }

    /// Valeur à enregistrer : l'ancienne si elle s'affiche déjà ainsi (activité non modifiée), sinon le codage.
    public static func encode(_ value: MemberActivity, keeping previousRaw: String?) -> String {
        if let previousRaw, decode(previousRaw) == value { return previousRaw }
        return value.raw
    }

    public var raw: String {
        "daily=\(daily.rawValue);sessions=\(training.sessionsPerWeek);minutes=\(training.minutesPerSession);"
            + "intensity=\(training.intensity.rawValue)"
    }
}

/// Foyer : utilisateur + membres.
public enum Household {
    /// Allergies de l'utilisateur et de tous les membres, sans doublon (forme de la première saisie).
    public static func allergies(user: [String], members: [HouseholdMember]) -> [String] {
        var seen = Set<String>()
        return (user + members.flatMap(\.allergyList)).filter { seen.insert(TextNormalizer.basic($0)).inserted }
    }

    /// Portions totales du foyer (1 = utilisateur seul).
    public static func portions(_ members: [HouseholdMember]) -> Double {
        1 + members.reduce(0) { $0 + $1.portion }
    }

    @MainActor
    public static func portions(in context: ModelContext) -> Double {
        portions((try? context.fetch(FetchDescriptor<HouseholdMember>())) ?? [])
    }

    /// Portions des membres avec profil recalculées (profil de l'utilisateur ou âge changés).
    @MainActor
    public static func refreshPortions(in context: ModelContext, mainKcal: Int, clock: any AppClock) {
        for member in (try? context.fetch(FetchDescriptor<HouseholdMember>())) ?? [] {
            member.refreshPortion(mainKcal: mainKcal, clock: clock)
        }
    }

    /// Ingrédients d'une portion multipliés pour tout le foyer (quantités et coûts).
    public static func scaled(_ ingredients: [IngredientDTO], portions: Double) -> [IngredientDTO] {
        guard portions != 1 else { return ingredients }
        return ingredients.map { ingredient in
            var scaled = ingredient
            scaled.quantity = ingredient.quantity * portions
            scaled.costEur = ingredient.costEur * portions
            return scaled
        }
    }
}

/// Pesée d'un membre du foyer (spec 017, FR-1704), une par jour et par personne. Met à jour son poids
/// de profil, donc sa portion. Prêt pour CloudKit.
@Model
public final class MemberWeight {
    public var id = UUID()
    /// `HouseholdMember.id`.
    public var memberID = UUID()
    public var dayKey = 0
    public var weightKg = 0.0
    public var recordedAt = Date()

    public init(memberID: UUID, day: LocalDay, weightKg: Double, recordedAt: Date) {
        self.memberID = memberID
        dayKey = day.key
        self.weightKg = weightKg
        self.recordedAt = recordedAt
    }

    public var day: LocalDay { LocalDay(key: dayKey) }
    public var point: WeightPoint { WeightPoint(day: day, weightKg: weightKg) }

    /// Pesées d'un membre, de la plus ancienne à la plus récente.
    public static func history(of memberID: UUID, in context: ModelContext) -> [MemberWeight] {
        let descriptor = FetchDescriptor<MemberWeight>(
            predicate: #Predicate { $0.memberID == memberID }, sortBy: [SortDescriptor(\.dayKey)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    /// Pesée du jour (remplace celle du même jour), poids de profil et portion mis à jour.
    @discardableResult
    public static func record(
        _ kg: Double, for member: HouseholdMember, mainKcal: Int, clock: any AppClock, in context: ModelContext
    ) -> MemberWeight? {
        guard NutritionCalculator.weightRange.contains(kg) else { return nil }
        let today = clock.today
        let entry: MemberWeight
        if let existing = history(of: member.id, in: context).first(where: { $0.dayKey == today.key }) {
            existing.weightKg = kg
            existing.recordedAt = clock.now
            entry = existing
        } else {
            entry = MemberWeight(memberID: member.id, day: today, weightKg: kg, recordedAt: clock.now)
            context.insert(entry)
        }
        member.weightKg = kg
        member.refreshPortion(mainKcal: mainKcal, clock: clock)
        return entry
    }

    /// Supprime les pesées d'un membre retiré du foyer.
    public static func deleteAll(of memberID: UUID, in context: ModelContext) {
        history(of: memberID, in: context).forEach(context.delete)
    }
}
