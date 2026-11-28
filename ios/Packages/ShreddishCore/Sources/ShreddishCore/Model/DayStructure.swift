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

    public static func store(_ slots: [DaySlot]?, in defaults: UserDefaults = .standard) {
        guard let slots, !slots.isEmpty else {
            defaults.removeObject(forKey: storageKey)
            return
        }
        defaults.set(try? JSONEncoder().encode(sorted(slots)), forKey: storageKey)
    }

    /// Petit-déjeuner, déjeuner, collation, dîner.
    public static let classic = [
        DaySlot(type: .breakfast, minutes: 8 * 60), DaySlot(type: .lunch, minutes: 12 * 60 + 30),
        DaySlot(type: .snack, minutes: 16 * 60 + 30), DaySlot(type: .dinner, minutes: 19 * 60 + 30),
    ]
    /// Jeûne intermittent, un repas une collation : déjeuner, collation, dîner, collation.
    public static let mealSnack = [
        DaySlot(type: .lunch, minutes: 12 * 60 + 30), DaySlot(type: .snack, minutes: 16 * 60),
        DaySlot(type: .dinner, minutes: 19 * 60 + 30), DaySlot(type: .snack, minutes: 21 * 60 + 30),
    ]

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
