import Foundation
import SwiftData

/// Journal d'un membre du foyer (spec 017, FR-1704) : repas du planning mangé à sa portion, ou écart libre.
/// Sans relation (prêt pour CloudKit) ; le journal de l'utilisateur reste sur les repas et extras du planning.
@Model
public final class MemberIntake {
    public var id = UUID()
    /// `HouseholdMember.id`.
    public var memberID = UUID()
    public var dayKey = 0
    public var name = ""
    public var kcal = 0.0
    public var proteinG = 0.0
    public var carbsG = 0.0
    public var fatG = 0.0
    public var loggedAt = Date()
    /// Repas du planning (rang dans la journée) ; `nil` pour un écart libre.
    public var mealOrder: Int?

    public init(memberID: UUID, day: LocalDay, name: String, macros: MacroTotals, loggedAt: Date, mealOrder: Int? = nil) {
        self.memberID = memberID
        dayKey = day.key
        self.name = name
        kcal = max(0, macros.kcal)
        proteinG = max(0, macros.proteinG)
        carbsG = max(0, macros.carbsG)
        fatG = max(0, macros.fatG)
        self.loggedAt = loggedAt
        self.mealOrder = mealOrder
    }

    public var day: LocalDay { LocalDay(key: dayKey) }

    public var macros: MacroTotals { MacroTotals(kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG) }

    /// Entrées d'un membre pour un jour, dans l'ordre de saisie.
    public static func entries(of memberID: UUID, on day: LocalDay, in context: ModelContext) -> [MemberIntake] {
        let key = day.key
        let descriptor = FetchDescriptor<MemberIntake>(
            predicate: #Predicate { $0.memberID == memberID && $0.dayKey == key }, sortBy: [SortDescriptor(\.loggedAt)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    /// Total mangé par un membre ce jour-là.
    public static func total(of memberID: UUID, on day: LocalDay, in context: ModelContext) -> MacroTotals {
        entries(of: memberID, on: day, in: context).reduce(.zero) { $0 + $1.macros }
    }

    /// Repas du planning mangé par le membre : macros de l'assiette de l'utilisateur × sa portion × part mangée.
    /// Un même repas n'est compté qu'une fois par jour (nouvelle saisie : remplace).
    @discardableResult
    public static func logMeal(
        _ meal: MealDTO, order: Int, member: HouseholdMember, day: LocalDay, fraction: Double = 1, at date: Date,
        in context: ModelContext
    ) -> MemberIntake {
        let factor = member.portion * min(max(fraction, 0), 1)
        let macros = MacroTotals(
            kcal: meal.kcal * factor, proteinG: meal.proteinG * factor, carbsG: meal.carbsG * factor,
            fatG: meal.fatG * factor
        )
        entries(of: member.id, on: day, in: context).filter { $0.mealOrder == order }.forEach(context.delete)
        let entry = MemberIntake(memberID: member.id, day: day, name: meal.name, macros: macros, loggedAt: date, mealOrder: order)
        context.insert(entry)
        return entry
    }

    /// Supprime le journal d'un membre retiré du foyer.
    public static func deleteAll(of memberID: UUID, in context: ModelContext) {
        let descriptor = FetchDescriptor<MemberIntake>(predicate: #Predicate { $0.memberID == memberID })
        ((try? context.fetch(descriptor)) ?? []).forEach(context.delete)
    }
}
