import Foundation

/// D'où viennent les protéines d'un jour (spec 033, notes du 2026-12-16) : féculents (élastiques et rigides), sources
/// denses (levier protéines du solveur, compléments à macros, œufs entiers). Sert au retour chiffré d'un jour aux protéines en trop :
/// quand les féculents en portent déjà beaucoup (prise de masse), le solveur ne peut pas retirer l'excès sans couper les
/// glucides ; seule une autre composition le corrige.
public struct ProteinLoad: Sendable, Equatable {
    /// Source dense : nom de l'ingrédient, repas qui la contiennent, protéines du jour.
    public struct Source: Sendable, Equatable {
        public var name: String
        public var meals: Int
        public var proteinG: Double
        /// Présente au petit-déjeuner ou dans une collation.
        public var outsideMains: Bool
    }

    /// Protéines portées par les féculents (élastiques et rigides).
    public var starchProteinG: Double
    /// Sources denses, les plus chargées d'abord.
    public var dense: [Source]
    /// Féculents riches en protéines (légumineuses : au moins 0,35 g de protéines par g de glucides).
    public var proteinRichStarches: [String]

    /// Féculent riche en protéines : légumineuses (lentilles 0,5, pois chiches 0,4), pas les pâtes complètes (0,2).
    static let richStarchRatio = 0.35

    /// Jours entièrement rapprochés seulement ; repas incomplets ignorés.
    public static func of(_ meals: [MealDTO], resolver: NutritionResolver) -> ProteinLoad {
        var starch = 0.0
        var dense: [String: Source] = [:]
        var order: [String] = []
        var rich: [String] = []
        for meal in meals {
            var seen: Set<String> = []
            for ingredient in meal.ingredients {
                guard let perGram = resolver.macrosPerGram(of: ingredient), let grams = ingredient.grams else { continue }
                let protein = perGram.proteinG * grams
                let supplement = PortionAdjuster.servingG(of: ingredient, resolver: resolver) != nil
                let lever = PortionAdjuster.adjustable(ingredient, resolver: resolver)
                    ? PortionAdjuster.lever(of: ingredient, perGram: perGram, resolver: resolver) : nil
                // Œufs entiers (FR-3311) : source dense, posée à l'œuf près par le solveur.
                if supplement || lever == .protein || WholeEgg.isWholeEgg(ingredient) {
                    let key = NutritionResolver.key(ingredient.name)
                    if dense[key] == nil {
                        order.append(key)
                        dense[key] = Source(name: ingredient.name, meals: 0, proteinG: 0, outsideMains: false)
                    }
                    dense[key]?.proteinG += protein
                    if seen.insert(key).inserted { dense[key]?.meals += 1 }
                    if ![.lunch, .dinner].contains(meal.type) { dense[key]?.outsideMains = true }
                } else if lever == .carbs || PortionAdjuster.isPlaced(ingredient) {
                    starch += protein
                    if perGram.carbsG > 0, perGram.proteinG / perGram.carbsG >= richStarchRatio,
                       !rich.contains(ingredient.name) {
                        rich.append(ingredient.name)
                    }
                }
            }
        }
        let sources = order.compactMap { dense[$0] }.enumerated()
            .sorted { ($0.element.proteinG, -$0.offset) > ($1.element.proteinG, -$1.offset) }.map(\.element)
        return ProteinLoad(starchProteinG: starch, dense: sources, proteinRichStarches: rich)
    }
}
