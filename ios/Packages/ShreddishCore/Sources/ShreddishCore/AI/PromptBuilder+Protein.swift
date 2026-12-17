import Foundation

/// Retours d'un jour régénéré (spec 033, notes du 2026-12-16) : protéines en trop, variété des autres jours.
extension PromptBuilder {
    /// Jour aux protéines en trop (plus de 10 % au-dessus de la cible) : d'où elles viennent et quoi changer, chiffré
    /// (spec 033, notes du 2026-12-16). `nil` sans excès.
    public static func proteinExcessFeedback(_ load: ProteinLoad, totals: MacroTotals, targets: MacroTotals) -> String? {
        guard targets.proteinG > 0, totals.proteinG > 1.1 * targets.proteinG else { return nil }
        func grams(_ value: Double) -> Int { Int(value.rounded()) }
        var text = "Protéines en trop : \(grams(totals.proteinG)) g pour \(grams(targets.proteinG)) g, dont "
            + "\(grams(load.starchProteinG)) g déjà apportés par les féculents."
        let sources = load.dense.prefix(4).map { "\($0.name.lowercased()) (\($0.meals) repas, \(grams($0.proteinG)) g)" }
        if !sources.isEmpty { text += " Sources denses : \(sources.joined(separator: ", "))." }
        text += " Garde une seule source dense par déjeuner et dîner"
        if load.dense.contains(where: \.outsideMains) {
            text += " ; retire d'abord celles du petit-déjeuner et des collations (fruit, pain, compote, céréales à la place)"
        }
        text += "."
        if !load.proteinRichStarches.isEmpty {
            let names = load.proteinRichStarches.map { $0.lowercased() }.joined(separator: ", ")
            text += " Remplace \(names) par riz, pâtes, semoule ou pommes de terre."
        }
        if totals.carbsG < 0.9 * targets.carbsG {
            text += " Ajoute \(grams(targets.carbsG - totals.carbsG)) g de glucides par des féculents pauvres en protéines "
                + "(riz, pâtes, semoule, pommes de terre) et des fruits."
        }
        return text
    }

    /// Jour régénéré : compositions et protéines principales déjà au maximum sur les autres jours de la période, pour
    /// que le nouveau jour ne crée pas de répétition (sinon il est écarté, FR-2720). `nil` si rien n'est au maximum.
    public static func dayVarietyFeedback(
        _ days: [DayPlanDTO], dayOffset: Int, variety: Variety, catalog: FoodCatalog = .shared
    ) -> String? {
        let cap = variety.proteinCap(mainMeals: VarietyCheck.mainMeals(days))
        var combos: [[String]: Int] = [:]
        var proteins: [String: Int] = [:]
        for meal in days.filter({ $0.dayOffset != dayOffset }).flatMap(\.meals)
        where [.lunch, .dinner].contains(meal.type) && meal.prepSessionRef == nil {
            let signature = VarietyCheck.signature(meal, catalog: catalog)
            if !signature.isEmpty { combos[signature, default: 0] += 1 }
            if let protein = VarietyCheck.mainProtein(meal, catalog: catalog) { proteins[protein, default: 0] += 1 }
        }
        let fullCombos = combos.filter { $0.value >= variety.maxRepeats }.keys.map { $0.joined(separator: " + ") }.sorted()
        let fullProteins = proteins.filter { $0.value >= VarietyCheck.cap(for: $0.key, cap: cap) }.keys.sorted()
        let lastProteins = proteins.filter { $0.value == VarietyCheck.cap(for: $0.key, cap: cap) - 1 }.keys.sorted()
        var parts: [String] = []
        if !fullCombos.isEmpty {
            parts.append("compositions déjà \(variety.maxRepeats) fois, à éviter : \(fullCombos.joined(separator: ", "))")
        }
        if !fullProteins.isEmpty { parts.append("protéines principales au maximum, à éviter : \(fullProteins.joined(separator: ", "))") }
        if !lastProteins.isEmpty { parts.append("dans un seul déjeuner ou dîner au plus : \(lastProteins.joined(separator: ", "))") }
        guard !parts.isEmpty else { return nil }
        return "Variété (autres jours de la période) : " + parts.joined(separator: " ; ") + "."
    }
}
