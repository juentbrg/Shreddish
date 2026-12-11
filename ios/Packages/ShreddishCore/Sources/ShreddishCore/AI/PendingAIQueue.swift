import Foundation

/// Action IA interrompue faute de réseau (spec 017, FR-1702), décrite pour être rejouée même après la fermeture
/// de l'app. Rejouée avec les préférences du moment (allergies changées entre-temps comprises) ; abandonnée si
/// son planning, son jour ou son repas n'existe plus.
public enum PendingAIAction: Codable, Sendable, Equatable {
    case generateWeek(startDayKey: Int, dayCount: Int, pantry: [IngredientDTO], recipeNames: [String])
    case regenerateDay(planID: UUID, dayKey: Int, pantry: [IngredientDTO])
    /// Repas visé par son rang et son nom : remplacé entre-temps, il n'est plus le même.
    case replaceMeal(planID: UUID, dayKey: Int, order: Int, name: String, cravings: [Craving]? = nil)
    case reduceCost(planID: UUID)

    /// Deux demandes sur la même cible : la plus récente remplace l'autre.
    var target: String {
        switch self {
        case let .generateWeek(start, _, _, _): "week-\(start)"
        case let .regenerateDay(plan, day, _): "day-\(plan)-\(day)"
        case let .replaceMeal(plan, day, order, _, _): "meal-\(plan)-\(day)-\(order)"
        case let .reduceCost(plan): "cost-\(plan)"
        }
    }

    /// Planning visé (avertissement et « Réduire le coût » rattachés à lui) ; `nil` pour une semaine pas encore créée.
    public var planID: UUID? {
        switch self {
        case .generateWeek: nil
        case let .regenerateDay(plan, _, _), let .replaceMeal(plan, _, _, _, _), let .reduceCost(plan): plan
        }
    }

    /// Semaine rejouée : d'aujourd'hui (au plus tôt) à la fin demandée à l'origine, jamais au-delà (un jour planifié
    /// après elle serait écrasé) ; `nil` si la période est passée.
    public static func replayPeriod(startDayKey: Int, dayCount: Int, today: LocalDay) -> (start: LocalDay, dayCount: Int)? {
        let start = LocalDay(key: startDayKey)
        let end = start.adding(days: min(max(dayCount, 1), 7) - 1)
        let from = max(start, today)
        guard from <= end else { return nil }
        return (from, end.days(since: from) + 1)
    }
}

/// Demande en attente : action et message affiché pendant son exécution.
public struct PendingAIRequest: Codable, Sendable, Equatable {
    public var action: PendingAIAction
    public var message: String
    public var queuedAt: Date

    public init(action: PendingAIAction, message: String, queuedAt: Date) {
        self.action = action
        self.message = message
        self.queuedAt = queuedAt
    }
}

/// File des actions en attente, gardée dans les réglages de l'appareil, dans l'ordre de demande.
public struct PendingAIQueue: Sendable {
    public static let key = "pendingAIRequests"
    /// Demande trop ancienne : plus pertinente (planning d'une semaine passée), abandonnée.
    public static let maxAge: TimeInterval = 3 * 24 * 3600
    private let suite: String?

    /// `suite` : réglages isolés (tests) ; `nil` : réglages de l'app.
    public init(suite: String? = nil) {
        self.suite = suite
    }

    private var defaults: UserDefaults { suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    public var requests: [PendingAIRequest] {
        guard let data = defaults.data(forKey: Self.key) else { return [] }
        return (try? JSONDecoder().decode([PendingAIRequest].self, from: data)) ?? []
    }

    public var isEmpty: Bool { requests.isEmpty }

    /// Ajoute une demande ; celle qui visait la même cible est retirée.
    public func enqueue(_ request: PendingAIRequest) {
        var list = requests.filter { $0.action.target != request.action.target }
        list.append(request)
        save(list)
    }

    /// Retire et renvoie les demandes encore valables (moins de 3 jours), dans l'ordre.
    public func drain(now: Date) -> [PendingAIRequest] {
        let list = requests.filter { now.timeIntervalSince($0.queuedAt) < Self.maxAge }
        save([])
        return list
    }

    /// Demandes encore valables, dans l'ordre ; les trop anciennes sont retirées.
    public func pruned(now: Date) -> [PendingAIRequest] {
        let list = requests.filter { now.timeIntervalSince($0.queuedAt) < Self.maxAge }
        save(list)
        return list
    }

    /// Retire une demande exécutée (ou abandonnée) : jamais avant, pour survivre à une fermeture en cours de route.
    public func remove(_ request: PendingAIRequest) {
        save(requests.filter { $0 != request })
    }

    public func removeAll() { save([]) }

    private func save(_ list: [PendingAIRequest]) {
        if list.isEmpty {
            defaults.removeObject(forKey: Self.key)
        } else if let data = try? JSONEncoder().encode(list) {
            defaults.set(data, forKey: Self.key)
        }
    }
}
