import Foundation
import SwiftData

/// Batch cooking (spec 025) : liens repas ↔ session réparés, contenu de la page calculé depuis le planning.
public enum BatchPlan {
    /// Restes faits maison au réfrigérateur : « dans les 3 jours » (Santé publique France, Manger Bouger, 2022).
    public static let fridgeDays = 3
    /// Session gardée seulement si elle prépare au moins ce nombre de repas.
    public static let minMeals = 2

    // MARK: Réparation (FR-2503)

    /// Liens impossibles retirés (session absente, repas avant la session ou plus de `fridgeDays` jours après),
    /// sessions avec moins de `minMeals` repas retirées. Repas toujours gardés.
    public static func repair(_ week: WeekPlanDTO) -> (week: WeekPlanDTO, corrections: [ValidationIssue]) {
        var days = week.days
        var corrections: [ValidationIssue] = []
        let sessionDays = Dictionary(week.prepSessions.map { ($0.index, $0.dayOffset) }) { first, _ in first }
        func unlink(_ isBroken: (MealDTO, Int) -> Bool) {
            for dayIndex in days.indices {
                for mealIndex in days[dayIndex].meals.indices {
                    let meal = days[dayIndex].meals[mealIndex]
                    guard meal.prepSessionRef != nil, isBroken(meal, days[dayIndex].dayOffset) else { continue }
                    days[dayIndex].meals[mealIndex].prepSessionRef = nil
                    corrections.append(.prepSessionRefCleared(meal: meal.name))
                }
            }
        }
        unlink { meal, offset in
            guard let ref = meal.prepSessionRef, let sessionDay = sessionDays[ref] else { return true }
            return offset < sessionDay || offset - sessionDay > fridgeDays
        }
        let counts = Dictionary(grouping: days.flatMap(\.meals).compactMap(\.prepSessionRef), by: { $0 }).mapValues(\.count)
        let kept = week.prepSessions.filter { counts[$0.index, default: 0] >= minMeals }
        let keptIndexes = Set(kept.map(\.index))
        unlink { meal, _ in !keptIndexes.contains(meal.prepSessionRef ?? -1) }
        return (WeekPlanDTO(prepSessions: kept, days: days), corrections)
    }

    /// Jours contenant un repas préparé en session : jamais régénérés après coup (FR-2504).
    public static func hasBatchMeal(_ day: DayPlanDTO) -> Bool {
        day.meals.contains { $0.prepSessionRef != nil }
    }

    // MARK: Page d'une session (FR-2506)

    /// Contenu d'une session tiré du planning tel qu'il est (repas remplacés ou régénérés compris).
    public struct Content {
        public let session: PrepSessionDTO
        public let day: LocalDay
        /// Repas préparés, par jour puis heure.
        public let meals: [Meal]
        /// Ingrédients des repas préparés additionnés par produit, pour tout le foyer, sans le riz cuit le jour même.
        public let ingredients: [ShoppingLine]
        /// Repas (rangs dans `meals`) mangés plus de 24 h après la session : riz cuit le jour même (FR-3313).
        public let riceSameDay: Set<Int>
        /// Dernier jour où l'on mange un repas de la session.
        public let lastDay: LocalDay?
        /// Empreinte des repas liés et du foyer : déroulé à réécrire si elle change.
        public let signature: Int

        public var mealDays: [LocalDay] {
            var seen: Set<Int> = []
            return meals.compactMap(\.day?.day).filter { seen.insert($0.key).inserted }
        }

        /// Déroulé écrit pour les repas actuels.
        public var isWritten: Bool { session.written?.signature == signature }
    }

    public static func content(of session: PrepSessionDTO, in plan: WeeklyPlan, portions: Double) -> Content {
        let meals = plan.sortedDays.flatMap(\.sortedMeals).filter { $0.prepSessionRef == session.index }
        // Même ordre que `meals` : jour puis rang.
        let prep = RigidStarch.sessionPrep(in: plan.sortedDays.map(\.dto), session: session)
        let riceSameDay = Set(prep.indices.filter { !prep[$0].sameDayRice.isEmpty })
        let ingredients = Household.scaled(prep.flatMap(\.ingredients), portions: portions)
        return Content(
            session: session, day: plan.startDay.adding(days: session.dayOffset), meals: meals,
            ingredients: ShoppingListBuilder.build(from: ingredients, accepted: PlanHacks.accepted(planId: plan.id)),
            riceSameDay: riceSameDay, lastDay: meals.compactMap(\.day?.day).max(),
            signature: signature(of: meals, portions: portions, riceSameDay: riceSameDay)
        )
    }

    /// Empreinte : jour, rang, nom et ingrédients (tous les octets) de chaque repas lié, portions du foyer, repas dont
    /// le riz se cuit le jour même (pris en compte seulement s'il y en a).
    /// Empreinte stable d'un lancement à l'autre (enregistrée avec le déroulé) : FNV-1a 64 bits, jamais `Hasher`,
    /// dont la graine change à chaque lancement (déroulé réécrit et progression perdue à chaque ouverture).
    public static func signature(of meals: [Meal], portions: Double, riceSameDay: Set<Int> = []) -> Int {
        var hash = StableHash()
        hash.add(portions.bitPattern)
        if !riceSameDay.isEmpty { for index in riceSameDay.sorted() { hash.add(UInt64(bitPattern: Int64(index))) } }
        for meal in meals {
            hash.add(UInt64(bitPattern: Int64(meal.day?.dayKey ?? -1)))
            hash.add(UInt64(bitPattern: Int64(meal.order)))
            hash.add(Data(meal.name.utf8))
            hash.add(meal.ingredientsData)
        }
        return Int(bitPattern: UInt(hash.value))
    }

    /// FNV-1a 64 bits, chaque champ préfixé de sa longueur.
    struct StableHash {
        private(set) var value: UInt64 = 0xcbf2_9ce4_8422_2325

        mutating func add(_ number: UInt64) {
            withUnsafeBytes(of: number.littleEndian) { feed($0) }
        }

        mutating func add(_ data: Data) {
            add(UInt64(data.count))
            data.withUnsafeBytes { feed($0) }
        }

        private mutating func feed(_ bytes: UnsafeRawBufferPointer) {
            for byte in bytes {
                value ^= UInt64(byte)
                value &*= 0x0000_0100_0000_01b3
            }
        }
    }

    // MARK: Déroulé écrit (FR-2505)

    /// Sessions des plannings actifs dont le déroulé manque ou ne correspond plus aux repas liés.
    @MainActor
    public static func sessionsToWrite(in context: ModelContext) -> [(plan: WeeklyPlan, content: Content)] {
        let portions = Household.portions(in: context)
        return PlanStore.activePlans(in: context).flatMap { plan in
            plan.prepSessions.map { (plan, content(of: $0, in: plan, portions: portions)) }
                .filter { !$0.1.isWritten && $0.1.meals.count >= minMeals }
        }
    }

    /// Enregistre le déroulé écrit et les étapes du jour J des repas liés (dans l'ordre de `content.meals`).
    public static func store(_ response: PrepSessionResponse, for content: Content, in plan: WeeklyPlan) {
        var sessions = plan.prepSessions
        guard let index = sessions.firstIndex(where: { $0.index == content.session.index }) else { return }
        sessions[index].written = PrepSessionWriting(
            durationMinutes: response.durationMinutes, steps: response.steps, signature: content.signature
        )
        plan.prepSessions = sessions
        for item in response.meals where content.meals.indices.contains(item.index) && !item.steps.isEmpty {
            content.meals[item.index].steps = item.steps
        }
    }
}
