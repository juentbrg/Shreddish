import Foundation

/// Données de la journée envoyées par l'iPhone à l'Apple Watch (spec 017, FR-1711), via WatchConnectivity.
struct WatchDay: Codable, Equatable, Sendable {
    struct Meal: Codable, Equatable, Sendable, Identifiable {
        var dayKey: Int
        var order: Int
        var time: String?
        var typeLabel: String
        var name: String
        var kcal: Int
        var proteinG: Int
        /// planned, eaten, skipped.
        var status: String
        /// Moment du repas (`MealType`) et dessins de ses aliments (spec 035) ; absents d'une journée envoyée avant.
        var type: String?
        var arts: [String]?
        var id: String { "\(dayKey)-\(order)" }
    }

    var dayKey: Int
    var meals: [Meal]
    var targetKcal: Int
    var targetProteinG: Int
    var eatenKcal: Int
    var eatenProteinG: Int
    var lastWeightKg: Double?
    var weighedToday: Bool
    var updatedAt: Date
    /// Jours suivants (spec 036) : montre et widgets passent minuit sans l'iPhone ni l'app ; absents d'un envoi d'avant.
    var upcoming: [WatchDay]?

    static let contextKey = "watchDay"

    /// La journée `key`, tirée de cet envoi : lui-même, ou un des jours suivants ; `nil` au-delà.
    func rolled(to key: Int) -> WatchDay? {
        if dayKey == key { return self }
        guard var day = upcoming?.first(where: { $0.dayKey == key }) else { return nil }
        day.upcoming = upcoming?.filter { $0.dayKey > key }
        day.lastWeightKg = lastWeightKg
        return day
    }

    /// Copie des widgets de l'iPhone, sans le poids (FR-3610).
    var withoutBody: WatchDay {
        var day = self
        day.lastWeightKg = nil
        day.weighedToday = false
        return day
    }

    /// Même contenu, heure d'envoi à part : rien à rafraîchir.
    func hasSameContent(as other: WatchDay?) -> Bool {
        guard var other else { return false }
        other.updatedAt = updatedAt
        return other == self
    }

    /// Clé `yyyymmdd` d'un jour local, comme `LocalDay.key` (absent de la montre).
    static func key(of date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return (parts.year ?? 0) * 10_000 + (parts.month ?? 0) * 100 + (parts.day ?? 0)
    }

    func encoded() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.contextKey: data]
    }

    static func decode(_ context: [String: Any]) -> WatchDay? {
        guard let data = context[contextKey] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchDay.self, from: data)
    }
}

/// Action faite sur la montre, appliquée par l'iPhone.
enum WatchAction: Codable, Equatable, Sendable {
    case mealStatus(dayKey: Int, order: Int, status: String)
    /// `dayKey` : jour de la pesée sur la montre, livrée parfois le lendemain ; absent d'une ancienne version.
    case weight(kg: Double, dayKey: Int? = nil)

    static let key = "watchAction"

    func encoded() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self) else { return [:] }
        return [Self.key: data]
    }

    static func decode(_ message: [String: Any]) -> WatchAction? {
        guard let data = message[key] as? Data else { return nil }
        return try? JSONDecoder().decode(WatchAction.self, from: data)
    }
}
