import Foundation

/// Journée d'un coup d'œil (spec 036) : ce que montrent widgets et complications. Mêmes règles que l'assiette de l'app.
struct DayGlance: Equatable, Sendable {
    enum Balance: Equatable, Sendable {
        /// Aucune cible connue.
        case unknown
        case left(Int)
        /// À `toleranceKcal` près.
        case onTarget
        case over(Int)
    }

    /// `Totals.dayToleranceKcal`, absent de la montre (égalité vérifiée par les tests).
    static let toleranceKcal = 50

    var dayKey: Int
    var meals: [WatchDay.Meal]
    var targetKcal: Int
    var eatenKcal: Int
    var targetProteinG: Int
    var eatenProteinG: Int

    init(_ day: WatchDay) {
        dayKey = day.dayKey
        meals = day.meals
        targetKcal = day.targetKcal
        eatenKcal = day.eatenKcal
        targetProteinG = day.targetProteinG
        eatenProteinG = day.eatenProteinG
    }

    /// Prochain repas : premier pas encore coché, même en retard sur l'heure.
    var next: WatchDay.Meal? { meals.first { $0.status == "planned" } }

    var balance: Balance {
        guard targetKcal > 0 else { return .unknown }
        let left = targetKcal - eatenKcal
        if abs(left) <= Self.toleranceKcal { return .onTarget }
        return left > 0 ? .left(left) : .over(-left)
    }

    var proteinLeftG: Int { max(0, targetProteinG - eatenProteinG) }

    /// Part de la cible déjà mangée, 0 à 1.
    var progress: Double {
        targetKcal > 0 ? min(1, max(0, Double(eatenKcal) / Double(targetKcal))) : 0
    }

    /// Toucher : fiche du prochain repas, sinon le jour (FR-3608).
    var link: URL? { GlanceLink.url(meal: next) }
}

/// Une étape de l'affichage : la journée à partir de `date` ; `nil` : données trop anciennes.
struct GlanceStep: Equatable, Sendable {
    let date: Date
    let glance: DayGlance?

    /// Maintenant, puis chaque minuit des jours connus, et le lendemain du dernier (FR-3606).
    static func steps(from day: WatchDay?, now: Date, calendar: Calendar) -> [GlanceStep] {
        func glance(_ date: Date) -> DayGlance? {
            day?.rolled(to: WatchDay.key(of: date, calendar: calendar)).map(DayGlance.init)
        }
        var steps = [GlanceStep(date: now, glance: glance(now))]
        let start = calendar.startOfDay(for: now)
        while steps.last?.glance != nil, let midnight = calendar.date(byAdding: .day, value: steps.count, to: start) {
            steps.append(GlanceStep(date: midnight, glance: glance(midnight)))
        }
        return steps
    }
}

/// Lien d'un widget vers l'app : `shreddish://meal/20261230/1`, `shreddish://today`.
enum GlanceLink: Equatable {
    case today
    case meal(dayKey: Int, order: Int)

    static func url(meal: WatchDay.Meal?) -> URL? {
        URL(string: meal.map { "shreddish://meal/\($0.dayKey)/\($0.order)" } ?? "shreddish://today")
    }

    init?(_ url: URL) {
        guard url.scheme == "shreddish" else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }.compactMap(Int.init)
        switch url.host() {
        case "today": self = .today
        case "meal" where parts.count == 2: self = .meal(dayKey: parts[0], order: parts[1])
        default: return nil
        }
    }
}
