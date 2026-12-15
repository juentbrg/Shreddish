import Foundation

/// Ajuste les portions d'un jour (ou d'un repas) pour atteindre les cibles, avec les macros Ciqual (spec 010).
/// Trois leviers : sources de protéines, féculents, matières grasses, chacun multiplié par un facteur borné.
/// Légumes, pièces, fruits et légumes par moitié (`WholeProduce`) et compléments ne bougent pas. Féculents rigides
/// (`RigidStarch`, spec 033 : riz, pain) posés d'abord à leur quantité pratique, puis fixes : le calcul en tient compte.
public enum PortionAdjuster {
    public static let factorRange = 0.6...1.6
    /// Matières grasses (huile, beurre, oléagineux) : petites quantités, marge plus large.
    public static let fatFactorRange = 0.5...3.0
    /// Sous ces kcal pour 100 g, un aliment est un légume ou un condiment : quantité fixe.
    static let lowEnergyKcal = 60.0

    enum Lever: Int, CaseIterable {
        case protein, carbs, fat
    }

    /// Huile de cuisson ajoutée quand aucun ingrédient ne permet d'atteindre les lipides (Ciqual 17130, colza).
    public static let cookingOil = IngredientDTO(
        name: "Huile de colza", quantity: 0, unit: "ml", aisle: .epicerie, costEur: 0, unitPriceEur: 3.5, foodCode: 17130
    )
    static let maxOilPerMealMl = 20.0
    /// Manque de lipides toléré avant ajout d'huile, en g.
    static let fatGapTolerance = 5.0

    /// Repas ajustés. `targets` : cibles du jour, ou macros restantes pour un repas remplacé. `oil` : huile
    /// ajoutée aux déjeuners et dîners si les lipides restent trop bas ; `nil` si l'huile est exclue.
    public static func adjust(
        _ meals: [MealDTO], to targets: MacroTotals, resolver: NutritionResolver, oil: IngredientDTO? = cookingOil
    ) -> [MealDTO] {
        let meals = meals.map { RigidStarch.snap($0, resolver: resolver) }
        let scaled = scale(meals, to: targets, resolver: resolver)
        guard let oil else { return scaled }
        return topUpFat(scaled, to: targets, oil: oil, resolver: resolver)
    }

    /// Rigides d'abord (FR-3303) : facteur des féculents calculé riz et pain compris, rigides posés à la quantité
    /// pratique la plus proche (riz ≥ 40 g par pas de 10 g, pain en tranches entières), puis fixes ; les élastiques
    /// sont recalculés autour d'eux.
    static func scale(_ meals: [MealDTO], to targets: MacroTotals, resolver: NutritionResolver) -> [MealDTO] {
        var meals = meals
        let first = split(meals, resolver: resolver)
        if first.rigid.kcal > 0 {
            var levers = first.levers
            levers[Lever.carbs.rawValue] += first.rigid
            let factor = solve(fixed: first.fixed, levers: levers, targets: targets)[Lever.carbs.rawValue]
            meals = meals.map { meal in placeRigid(factor, in: meal, resolver: resolver) }
        }
        let second = split(meals, resolver: resolver)
        let factors = solve(fixed: second.fixed + second.rigid, levers: second.levers, targets: targets)
        guard factors.contains(where: { abs($0 - 1) > 0.02 }) else { return meals }
        return meals.map { meal in apply(factors, to: meal, resolver: resolver) }
    }

    /// Macros fixes, par levier, et des féculents rigides.
    struct Split {
        var fixed: MacroTotals
        var levers: [MacroTotals]
        var rigid: MacroTotals
    }

    /// Macros fixes, par levier, et des féculents rigides (repas entièrement rapprochés seulement).
    static func split(_ meals: [MealDTO], resolver: NutritionResolver) -> Split {
        var fixed = MacroTotals.zero
        var rigid = MacroTotals.zero
        var levers = Array(repeating: MacroTotals.zero, count: Lever.allCases.count)
        for meal in meals {
            guard let parts = parts(of: meal, resolver: resolver) else {
                fixed += meal.macros
                continue
            }
            for part in parts {
                if part.rigid {
                    rigid += part.macros
                } else if let lever = part.lever {
                    levers[lever.rawValue] += part.macros
                } else {
                    fixed += part.macros
                }
            }
        }
        return Split(fixed: fixed, levers: levers, rigid: rigid)
    }

    /// Féculents rigides d'un repas rapproché multipliés par `factor`, ramenés à leur quantité pratique ; macros
    /// recalculées.
    static func placeRigid(_ factor: Double, in meal: MealDTO, resolver: NutritionResolver) -> MealDTO {
        guard parts(of: meal, resolver: resolver) != nil, meal.ingredients.contains(where: isPlaced) else { return meal }
        var meal = meal
        var total = MacroTotals.zero
        meal.ingredients = meal.ingredients.map { ingredient in
            var ingredient = ingredient
            if isPlaced(ingredient) {
                var scaled = ingredient
                scaled.quantity *= factor
                ingredient = RigidStarch.practical(scaled)
                AIOutputValidator.applyUnitPrice(&ingredient)
            }
            total += (resolver.macrosPerGram(of: ingredient) ?? .zero) * (ingredient.grams ?? 0)
            return ingredient
        }
        meal.macros = total.rounded
        meal.costEur = BudgetMath.cents(meal.ingredients.reduce(0) { $0 + $1.costEur })
        return meal
    }

    /// Lipides encore trop bas : huile répartie sur les déjeuners et dîners (sinon tous les repas cuisinés).
    static func topUpFat(_ meals: [MealDTO], to targets: MacroTotals, oil: IngredientDTO, resolver: NutritionResolver) -> [MealDTO] {
        let gap = targets.fatG - Totals.planned(meals).fatG
        guard gap > fatGapTolerance, let perMl = resolver.macrosPerGram(of: oil), perMl.fatG > 0 else { return meals }
        var hosts = meals.indices.filter { [.lunch, .dinner].contains(meals[$0].type) }
        if hosts.isEmpty { hosts = meals.indices.filter { meals[$0].type != .snack } }
        guard !hosts.isEmpty else { return meals }
        let share = min(maxOilPerMealMl, gap / perMl.fatG / Double(hosts.count))
        let quantity = max(5, (share / 5).rounded() * 5)
        var result = meals
        for index in hosts {
            var meal = result[index]
            if let existing = meal.ingredients.firstIndex(where: { NutritionResolver.key($0.name).hasPrefix("huile") }) {
                meal.ingredients[existing].quantity += quantity
                AIOutputValidator.applyUnitPrice(&meal.ingredients[existing])
            } else {
                var line = oil
                line.quantity = quantity
                meal.ingredients.append(resolver.priced(line))
            }
            let added = perMl * quantity
            meal.macros = (meal.macros + added).rounded
            meal.costEur = BudgetMath.cents(meal.ingredients.reduce(0) { $0 + $1.costEur })
            result[index] = meal
        }
        return result
    }

    // MARK: Calcul

    struct Part {
        var macros: MacroTotals
        var lever: Lever?
        /// Féculent rigide (spec 033) : posé avant les élastiques.
        var rigid = false
    }

    /// Rigide posé par le solveur : riz et pain en g (pièces déjà ramenées en g par `RigidStarch.snap`).
    static func isPlaced(_ ingredient: IngredientDTO) -> Bool {
        ingredient.measureUnit != .piece && RigidStarch.isRigid(ingredient)
    }

    /// Macros de chaque ingrédient et levier associé ; `nil` si le repas n'est pas entièrement rapproché.
    static func parts(of meal: MealDTO, resolver: NutritionResolver) -> [Part]? {
        var parts: [Part] = []
        for ingredient in meal.ingredients {
            guard let perGram = resolver.macrosPerGram(of: ingredient), let grams = ingredient.grams else { return nil }
            let macros = perGram * grams
            parts.append(Part(
                macros: macros, lever: adjustable(ingredient, resolver: resolver) ? lever(perGram) : nil, rigid: isPlaced(ingredient)
            ))
        }
        return parts
    }

    /// Ingrédient élastique : ni pièce, ni complément, ni fruit ou légume par moitié, ni féculent rigide.
    static func adjustable(_ ingredient: IngredientDTO, resolver: NutritionResolver) -> Bool {
        ingredient.measureUnit != .piece && resolver.supplement(for: ingredient.name) == nil
            && !WholeProduce.isWhole(ingredient) && !RigidStarch.isRigid(ingredient)
    }

    /// Au moins un féculent élastique dans ces repas (FR-3304) : sinon les glucides ne s'ajustent pas.
    public static func hasElasticStarch(_ meals: [MealDTO], resolver: NutritionResolver) -> Bool {
        meals.contains { meal in
            meal.ingredients.contains { ingredient in
                guard adjustable(ingredient, resolver: resolver), let perGram = resolver.macrosPerGram(of: ingredient) else {
                    return false
                }
                return lever(perGram) == .carbs
            }
        }
    }

    /// Levier dominant d'après la part d'énergie ; `nil` pour un aliment peu énergétique.
    static func lever(_ perGram: MacroTotals) -> Lever? {
        let kcal = perGram.kcal * 100
        guard kcal >= lowEnergyKcal else { return nil }
        let protein = 4 * perGram.proteinG * 100 / kcal
        let carbs = 4 * perGram.carbsG * 100 / kcal
        let fat = 9 * perGram.fatG * 100 / kcal
        if protein >= 0.4 { return .protein }
        return carbs >= fat ? .carbs : .fat
    }

    /// Facteurs bornés minimisant l'écart relatif sur protéines (prioritaires), kcal, glucides et lipides.
    static func solve(fixed: MacroTotals, levers: [MacroTotals], targets: MacroTotals) -> [Double] {
        let goals = [targets.proteinG, targets.carbsG, targets.fatG, targets.kcal]
        // Protéines puis kcal avant glucides et lipides : les kcal Ciqual comptent aussi les fibres (≈ 2 kcal/g),
        // absentes des macros ; avec [3, 1, 1, 2], la journée dépassait la cible de 50 à 100 kcal.
        let weights = [6.0, 1.0, 1.0, 10.0]
        func vector(_ macros: MacroTotals) -> [Double] { [macros.proteinG, macros.carbsG, macros.fatG, macros.kcal] }
        let base = vector(fixed)
        let columns = levers.map(vector)
        var factors = Array(repeating: 1.0, count: levers.count)
        for _ in 0..<60 {
            for lever in factors.indices {
                var numerator = 0.0
                var denominator = 0.0
                for index in goals.indices where goals[index] > 0 {
                    let others = base[index] + factors.indices.filter { $0 != lever }
                        .reduce(0) { $0 + factors[$1] * columns[$1][index] }
                    let scale = weights[index] / (goals[index] * goals[index])
                    numerator += scale * (goals[index] - others) * columns[lever][index]
                    denominator += scale * columns[lever][index] * columns[lever][index]
                }
                guard denominator > 0 else { continue }
                let range = lever == Lever.fat.rawValue ? fatFactorRange : factorRange
                factors[lever] = min(max(numerator / denominator, range.lowerBound), range.upperBound)
            }
        }
        return factors
    }

    static func apply(_ factors: [Double], to meal: MealDTO, resolver: NutritionResolver) -> MealDTO {
        guard parts(of: meal, resolver: resolver) != nil else { return meal }
        var meal = meal
        var total = MacroTotals.zero
        meal.ingredients = meal.ingredients.map { ingredient in
            var ingredient = ingredient
            guard let perGram = resolver.macrosPerGram(of: ingredient) else { return ingredient }
            if adjustable(ingredient, resolver: resolver), let lever = lever(perGram) {
                ingredient.quantity = roundedQuantity(ingredient.quantity * factors[lever.rawValue])
                AIOutputValidator.applyUnitPrice(&ingredient)
            }
            total += perGram * (ingredient.grams ?? 0)
            return ingredient
        }
        meal.macros = total.rounded
        meal.costEur = BudgetMath.cents(meal.ingredients.reduce(0) { $0 + $1.costEur })
        return meal
    }

    /// Au gramme sous 20 g, aux 5 g au-delà.
    static func roundedQuantity(_ quantity: Double) -> Double {
        quantity < 20 ? max(1, quantity.rounded()) : (quantity / 5).rounded() * 5
    }
}

extension MacroTotals {
    static func * (lhs: MacroTotals, rhs: Double) -> MacroTotals {
        MacroTotals(kcal: lhs.kcal * rhs, proteinG: lhs.proteinG * rhs, carbsG: lhs.carbsG * rhs, fatG: lhs.fatG * rhs)
    }
}
