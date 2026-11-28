import Foundation
import SwiftData

/// Demande de note App Store après un moment positif : plusieurs jours de repas suivis, au plus une fois
/// tous les quatre mois (Apple plafonne en plus à trois affichages par an).
public enum ReviewPrompt {
    public static let minTrackedDays = 5
    public static let cooldownDays = 120
    public static let lastAskedKey = "reviewRequestedAt"

    public static func shouldAsk(trackedDays: Int, lastAskedAt: Date?, now: Date) -> Bool {
        guard trackedDays >= minTrackedDays else { return false }
        guard let lastAskedAt else { return true }
        return now.timeIntervalSince(lastAskedAt) >= Double(cooldownDays) * 86_400
    }

    /// Jours distincts avec au moins un repas du plan mangé.
    @MainActor
    public static func trackedDays(in context: ModelContext) -> Int {
        let eaten = MealStatus.eaten.rawValue
        let meals = (try? context.fetch(FetchDescriptor<Meal>(predicate: #Predicate { $0.statusRaw == eaten }))) ?? []
        return Set(meals.compactMap { $0.day?.dayKey }).count
    }
}
