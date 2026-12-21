import Foundation
import SwiftData

/// Eau bue saisie dans l'app (spec 034, FR-3403). L'eau lue dans Santé n'est pas copiée ici (comptée à la lecture).
/// Prêt pour CloudKit : valeurs par défaut, aucun attribut unique.
@Model
public final class WaterEntry {
    public var id = UUID()
    /// `LocalDay.key` du jour où l'eau a été bue.
    public var dayKey = 0
    public var drankAt = Date()
    public var ml = 0

    public init(day: LocalDay, ml: Int, at date: Date) {
        dayKey = day.key
        self.ml = ml
        drankAt = date
    }

    public var day: LocalDay { LocalDay(key: dayKey) }

    /// Identifiant de synchro Santé et Health Connect : la saisie n'est jamais écrite deux fois.
    public var syncIdentifier: String { Self.syncPrefix + id.uuidString }
    public static let syncPrefix = "shreddish-water-"

    /// Total bu par jour, saisies de l'app.
    public static func totals(_ entries: [WaterEntry]) -> [LocalDay: Int] {
        entries.reduce(into: [:]) { $0[$1.day, default: 0] += $1.ml }
    }

    /// Saisies des jours `from...to`, les plus récentes d'abord.
    @MainActor
    public static func entries(from: LocalDay, to: LocalDay, in context: ModelContext) -> [WaterEntry] {
        let low = from.key
        let high = to.key
        let descriptor = FetchDescriptor<WaterEntry>(
            predicate: #Predicate { $0.dayKey >= low && $0.dayKey <= high }, sortBy: [SortDescriptor(\.drankAt, order: .reverse)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }
}
