import Foundation

/// Choix des repas à remplacer quand les courses dépassent le plafond (spec 027, FR-2703) : on part des lignes de
/// courses les plus chères et on remplace les repas qui les utilisent, pour que des paquets entiers disparaissent du
/// ticket. Même logique sur Android (vecteurs partagés).
public enum BudgetReduction {
    /// Tours au plus (chaque tour repart des courses mises à jour).
    public static let maxRounds = 3
    /// Repas remplacés au plus par tour.
    public static let maxMealsPerRound = 6
    /// Gain minimal d'un tour pour en lancer un autre (€).
    public static let minRoundGainEur = 1.0
    /// Protéines perdues au plus sur un jour changé (g), sous la cible ou sous l'ancien jour.
    public static let proteinSlackG = 5.0

    /// Repas que « Réduire le coût » peut remplacer : encore prévu, aujourd'hui ou après. Jours passés figés (journal),
    /// statut relu juste avant chaque remplacement (coché pendant l'appel : gardé).
    public static func isReplaceable(status: MealStatus, day: LocalDay, today: LocalDay) -> Bool {
        status == .planned && day >= today
    }

    /// Repas à remplacer et lignes de courses à ne plus utiliser.
    public struct Target: Sendable, Equatable, Hashable, Codable {
        public var offset: Int
        public var index: Int
        public var cost: Double
        /// Ligne qui a fait choisir le repas (groupe de remplacement).
        public var line: String
        /// Produits à retirer du repas (noms des lignes de courses), le plus cher d'abord.
        public var drop: [String]
    }

    /// Repas à remplacer : lignes de courses par coût par repas qui l'utilise, du plus haut au plus bas (une ligne
    /// chère utilisée par peu de repas disparaît du ticket en peu d'appels) ; pour chacune, ses repas du plus cher au
    /// moins cher, jusqu'à `maxMeals` repas ou jusqu'à couvrir `excess` (part de chaque ligne au prorata des repas
    /// pris). Recettes sauvegardées, repas de session et repas verrouillés exclus.
    public static func targets(
        _ days: [DayPlanDTO], excess: Double, locked: Set<String> = [], recipeNames: Set<String> = [], owned: [String] = [],
        pantry: [IngredientDTO] = [], maxMeals: Int = maxMealsPerRound, prices: PriceCatalog = .shared
    ) -> [Target] {
        guard excess > 0 else { return [] }
        struct Slot {
            let offset: Int
            let index: Int
            let cost: Double
            let keys: Set<String>

            /// Plus cher d'abord, puis jour et rang.
            func before(_ other: Slot) -> Bool {
                if cost != other.cost { return cost > other.cost }
                return (offset, index) < (other.offset, other.index)
            }
        }
        let slots = days.flatMap { day in
            day.meals.indices.compactMap { index -> Slot? in
                let meal = day.meals[index]
                guard !locked.contains("\(day.dayOffset)-\(index)"), !recipeNames.contains(meal.name),
                      meal.prepSessionRef == nil else { return nil }
                let keys = Set(meal.ingredients.compactMap { ShoppingListBuilder.purchase(of: $0, prices: prices)?.key })
                return Slot(offset: day.dayOffset, index: index, cost: meal.costEur, keys: keys)
            }
        }
        let all = ShoppingListBuilder.build(
            from: days.flatMap { $0.meals.flatMap(\.ingredients) }, owned: owned, pantry: pantry, prices: prices, accepted: []
        )
        let lines = all.compactMap { line -> (line: ShoppingLine, perMeal: Double)? in
            let users = slots.filter { $0.keys.contains(line.key) }.count
            return line.costEur > 0 && users > 0 ? (line, line.costEur / Double(users)) : nil
        }
        .sorted { ($0.perMeal, $1.line.key) > ($1.perMeal, $0.line.key) }
        .map(\.line)
        var picked: [Target] = []
        var covered = 0.0
        for line in lines where picked.count < maxMeals && covered < excess {
            let users = slots.filter { $0.keys.contains(line.key) }
            // Repas déjà choisis : la ligne s'ajoute à ce qu'ils doivent retirer.
            for i in picked.indices where users.contains(where: { $0.offset == picked[i].offset && $0.index == picked[i].index }) {
                picked[i].drop.append(line.name)
            }
            let fresh = users.filter { slot in !picked.contains { $0.offset == slot.offset && $0.index == slot.index } }
                .sorted { $0.before($1) }
            let taken = fresh.prefix(maxMeals - picked.count)
            let already = users.count - fresh.count
            covered += line.costEur * Double(taken.count + already) / Double(users.count)
            picked += taken.map { Target(offset: $0.offset, index: $0.index, cost: $0.cost, line: line.name, drop: [line.name]) }
        }
        return picked
    }
}
