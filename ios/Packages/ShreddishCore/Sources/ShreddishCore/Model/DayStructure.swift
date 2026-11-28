import Foundation

/// Repas de la journée choisi par l'utilisateur (spec 026) : moment et heure.
public struct DaySlot: Codable, Sendable, Equatable, Hashable {
    public var type: MealType
    /// Minutes depuis minuit.
    public var minutes: Int

    public init(type: MealType, minutes: Int) {
        self.type = type
        self.minutes = minutes
    }

    /// « HH:mm ».
    public var time: String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }
}

/// Structure de la journée (spec 026) : repas, dans l'ordre, aux heures choisies. Absente : l'IA décide.
public enum DayStructure {
    public static let maxSlots = 6
    public static let storageKey = "dayStructure"

    /// Structure enregistrée sur l'appareil ; `nil` : automatique.
    public static func stored(in defaults: UserDefaults = .standard) -> [DaySlot]? {
        defaults.data(forKey: storageKey)
            .flatMap { try? JSONDecoder().decode([DaySlot].self, from: $0) }
            .flatMap { $0.isEmpty ? nil : sorted($0) }
    }

    /// Enregistre dans l'ordre donné (édition en cours : lignes qui ne bougent pas) ; lue triée par heure.
    public static func store(_ slots: [DaySlot]?, in defaults: UserDefaults = .standard) {
        guard let slots, !slots.isEmpty else {
            defaults.removeObject(forKey: storageKey)
            return
        }
        defaults.set(try? JSONEncoder().encode(slots), forKey: storageKey)
    }

    /// Structures proposées (libellés dans l'app), de la plus courante à la plus spécifique.
    public enum Preset: String, CaseIterable, Sendable {
        /// Petit-déjeuner, déjeuner, dîner.
        case threeMeals
        /// Petit-déjeuner, déjeuner, collation, dîner.
        case threeMealsSnack
        /// Petit-déjeuner, collation, déjeuner, collation, dîner (prise de masse).
        case fiveMeals
        /// Jeûne intermittent : déjeuner, dîner.
        case fastingTwoMeals
        /// Jeûne intermittent : déjeuner, collation, dîner, collation.
        case fastingMealsSnacks

        public var slots: [DaySlot] {
            func slot(_ type: MealType, _ hour: Int, _ minute: Int = 0) -> DaySlot {
                DaySlot(type: type, minutes: hour * 60 + minute)
            }
            return switch self {
            case .threeMeals: [slot(.breakfast, 8), slot(.lunch, 12, 30), slot(.dinner, 19, 30)]
            case .threeMealsSnack: [slot(.breakfast, 8), slot(.lunch, 12, 30), slot(.snack, 16, 30), slot(.dinner, 19, 30)]
            case .fiveMeals:
                [slot(.breakfast, 7, 30), slot(.snack, 10, 30), slot(.lunch, 12, 30), slot(.snack, 16, 30), slot(.dinner, 19, 30)]
            case .fastingTwoMeals: [slot(.lunch, 12), slot(.dinner, 19, 30)]
            case .fastingMealsSnacks: [slot(.lunch, 12, 30), slot(.snack, 16), slot(.dinner, 19, 30), slot(.snack, 21, 30)]
            }
        }

        /// Structure proposée identique à `slots` (ordre des heures), sinon `nil` : personnalisée.
        public static func matching(_ slots: [DaySlot]) -> Preset? {
            allCases.first { $0.slots == DayStructure.sorted(slots) }
        }
    }

    public static let classic = Preset.threeMealsSnack.slots
    public static let mealSnack = Preset.fastingMealsSnacks.slots

    /// Cases triées par heure.
    public static func sorted(_ slots: [DaySlot]) -> [DaySlot] { slots.sorted { $0.minutes < $1.minutes } }

    /// Plats du jour recalés sur la structure : le n-ième plat d'un moment (par heure annoncée) prend la n-ième
    /// case de ce moment ; plats restants posés sur les cases restantes, dans l'ordre des heures. Moment et
    /// heure repris de la case. Nombre de plats différent du nombre de cases : plats inchangés.
    public static func apply(_ slots: [DaySlot], to meals: [MealDTO]) -> [MealDTO] {
        guard !slots.isEmpty, meals.count == slots.count else { return meals }
        let ordered = meals.enumerated().sorted {
            (SupplementPlacement.minutes($0.element.time) ?? $0.element.type.typicalMinutes, $0.offset)
                < (SupplementPlacement.minutes($1.element.time) ?? $1.element.type.typicalMinutes, $1.offset)
        }
        var freeSlots = sorted(slots)
        var assigned: [Int: DaySlot] = [:]
        for (index, meal) in ordered {
            guard let slot = freeSlots.firstIndex(where: { $0.type == meal.type }) else { continue }
            assigned[index] = freeSlots.remove(at: slot)
        }
        for (index, _) in ordered where assigned[index] == nil {
            assigned[index] = freeSlots.removeFirst()
        }
        return meals.enumerated().map { index, meal in
            var meal = meal
            if let slot = assigned[index] {
                meal.type = slot.type
                meal.time = slot.time
            }
            return meal
        }
    }
}
