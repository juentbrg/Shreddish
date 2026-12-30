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

    /// Petit-déjeuner, déjeuner, collation, dîner.
    public static let classic = suggested(count: 4, window: nil)
    /// Jeûne intermittent, un repas une collation : déjeuner, collation, dîner, collation.
    public static let mealSnack = [
        DaySlot(type: .lunch, minutes: 12 * 60 + 30), DaySlot(type: .snack, minutes: 16 * 60),
        DaySlot(type: .dinner, minutes: 19 * 60 + 30), DaySlot(type: .snack, minutes: 21 * 60 + 30),
    ]

    /// Structure de départ du mode manuel, calée sur le nombre de repas et la fenêtre de jeûne :
    /// - sans jeûne : heures habituelles (petit-déjeuner 8:00, déjeuner 12:30, collation 16:30, dîner 19:30) ;
    /// - avec jeûne : premier repas = déjeuner, heures réparties du premier au dernier repas de la fenêtre
    ///   (au quart d'heure).
    public static func suggested(count: Int, window: EatingWindow?) -> [DaySlot] {
        let count = min(max(count, 2), maxSlots)
        return window.map { fastingDay(count: count, window: $0) } ?? usualDay(count: count)
    }

    private static func usualDay(count: Int) -> [DaySlot] {
        func slot(_ type: MealType, _ hour: Int, _ minute: Int = 0) -> DaySlot {
            DaySlot(type: type, minutes: hour * 60 + minute)
        }
        let day = [
            slot(.breakfast, 8), slot(.snack, 10, 30), slot(.lunch, 12, 30), slot(.snack, 16, 30), slot(.dinner, 19, 30),
            slot(.snack, 21, 30),
        ]
        return switch count {
        case 2: [day[2], day[4]]
        case 3: [day[0], day[2], day[4]]
        case 4: [day[0], day[2], day[3], day[4]]
        case 5: Array(day.prefix(5))
        default: day
        }
    }

    private static func fastingDay(count: Int, window: EatingWindow) -> [DaySlot] {
        let types: [MealType] = switch count {
        case 2: [.lunch, .dinner]
        case 3: [.lunch, .snack, .dinner]
        case 4: [.lunch, .snack, .dinner, .snack]
        case 5: [.lunch, .snack, .snack, .dinner, .snack]
        default: [.lunch, .snack, .snack, .dinner, .snack, .snack]
        }
        let span = Double(window.endMinutes - window.startMinutes)
        return types.enumerated().map { index, type in
            let raw = Double(window.startMinutes) + span * Double(index) / Double(count - 1)
            // Dernier repas à 23:53 : 23:45, jamais « 24:00 ».
            return DaySlot(type: type, minutes: min(Int((raw / 15).rounded()) * 15, 23 * 60 + 45))
        }
    }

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
