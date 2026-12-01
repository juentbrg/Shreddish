import Foundation

/// Protéines adaptées au budget (spec 027, FR-2717) : sans réglage manuel, le g/kg de l'objectif (2,0 en sèche)
/// descend par paliers de 0,1 jusqu'à ce que le minimum estimé d'une semaine tienne sous le plafond, jamais sous
/// 1,6 g/kg (bénéfice des protéines plafonnant vers 1,6 g/kg, méta-analyse Morton 2018). Réglage manuel : jamais
/// ajusté, seulement signalé quand le budget ne suffit pas.
public enum BudgetProtein {
    public static let floorPerKg = 1.6
    static let step = 0.1

    /// Réglage manuel sous 1,6 g/kg en sèche : risque de perte musculaire en déficit, à signaler.
    public static func risksMuscleLoss(goal: Goal, manualPerKg: Double?) -> Bool {
        guard goal == .cut, let perKg = manualPerKg else { return false }
        return perKg < floorPerKg - 1e-9
    }

    /// Conditions du budget : plafond d'une semaine en euros France pour une portion, base, filtres, astuces, variété.
    public struct Budget: Sendable, Hashable {
        public var weeklyCeilingEur: Double
        public var basis: BudgetBasis
        public var excluded: [String]
        public var allergies: [String]
        public var diets: [Diet]
        public var accepted: Set<String>
        public var variety: Variety
        /// Variété automatique (FR-2720) : `variety` ignorée, adaptée au budget.
        public var autoVariety: Bool

        public init(
            weeklyCeilingEur: Double, basis: BudgetBasis = .checkout, excluded: [String] = [], allergies: [String] = [],
            diets: [Diet] = [], accepted: Set<String> = [], variety: Variety = .balanced, autoVariety: Bool = false
        ) {
            self.weeklyCeilingEur = weeklyCeilingEur
            self.basis = basis
            self.excluded = excluded
            self.allergies = allergies
            self.diets = diets
            self.accepted = accepted
            self.variety = variety
            self.autoVariety = autoVariety
        }
    }

    /// Variété adaptée au budget (FR-2720) : marge du plafond sur le minimum d'une semaine en équilibré, protéines de
    /// l'objectif (ou du réglage manuel).
    public static func adaptedVariety(for input: ProfileInput, budget: Budget) -> Variety {
        let key = "variety|\(input)|\(budget)"
        if let cached = cache.value(for: key), let rank = cached { return Variety.allCases[Int(rank)] }
        var balanced = budget
        balanced.variety = .balanced
        var result = Variety.balanced
        if let minimum = minimum(input, perKg: input.proteinPerKg ?? input.goal.defaultProteinPerKg, budget: balanced), minimum > 0 {
            result = Variety.adapted(budgetToMinimum: budget.weeklyCeilingEur / minimum)
        }
        cache.store(Double(result.rank), for: key)
        return result
    }

    /// Variété retenue : réglage de l'utilisateur, sinon adaptée au budget.
    public static func variety(for input: ProfileInput, budget: Budget) -> Variety {
        budget.autoVariety ? adaptedVariety(for: input, budget: budget) : budget.variety
    }

    /// Budget à la variété retenue.
    static func resolved(_ input: ProfileInput, _ budget: Budget) -> Budget {
        var budget = budget
        budget.variety = variety(for: input, budget: budget)
        budget.autoVariety = false
        return budget
    }

    /// g/kg adapté au budget ; `nil` : réglage manuel, valeur de l'objectif qui tient déjà, ou minimum inconnu.
    public static func perKg(for input: ProfileInput, budget: Budget) -> Double? {
        guard input.proteinPerKg == nil, budget.weeklyCeilingEur > 0 else { return nil }
        let budget = resolved(input, budget)
        let key = "\(input)|\(budget)"
        if let cached = cache.value(for: key) { return cached }
        let startTenths = Int((input.goal.defaultProteinPerKg * 10).rounded())
        let floorTenths = Int((floorPerKg * 10).rounded())
        // Sous le plancher même à 1,6 g/kg : 1,6 quand même (la note du minimum prévient du dépassement).
        var result: Double? = startTenths > floorTenths ? floorPerKg : nil
        for tenths in stride(from: startTenths, through: floorTenths, by: -1) {
            guard let minimum = minimum(input, perKg: Double(tenths) / 10, budget: budget) else { return nil }
            if minimum <= budget.weeklyCeilingEur {
                result = tenths < startTenths ? Double(tenths) / 10 : nil
                break
            }
        }
        cache.store(result, for: key)
        return result
    }

    /// Le minimum estimé d'une semaine avec ce g/kg tient-il sous le plafond ? `nil` si minimum inconnu.
    public static func fits(_ input: ProfileInput, perKg: Double, budget: Budget) -> Bool? {
        minimum(input, perKg: perKg, budget: resolved(input, budget)).map { $0 <= budget.weeklyCeilingEur }
    }

    static func minimum(_ input: ProfileInput, perKg: Double, budget: Budget) -> Double? {
        var trial = input
        trial.proteinPerKg = perKg
        guard let targets = try? NutritionCalculator.targets(for: trial) else { return nil }
        let guide = BudgetGuide.make(
            targets: targets.macros, excluded: budget.excluded, allergies: budget.allergies, diets: budget.diets,
            accepted: budget.accepted, variety: budget.variety
        )
        return guide.floorPerDayEur > 0 ? guide.minimumEur(days: 7, basis: budget.basis) : nil
    }

    /// Dernier calcul : les vues relisent les cibles à chaque affichage.
    private static let cache = Cache()

    private final class Cache: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [String: Double?] = [:]

        func value(for key: String) -> Double?? {
            lock.lock()
            defer { lock.unlock() }
            return entries[key]
        }

        func store(_ value: Double?, for key: String) {
            lock.lock()
            defer { lock.unlock() }
            if entries.count > 32 { entries.removeAll() }
            entries[key] = value
        }
    }
}
