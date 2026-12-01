import Foundation

extension PromptBuilder {
    /// Repas renvoyé à l'IA quand les courses de la semaine dépassent le plafond (spec 027, FR-2703) : total des
    /// courses, produits à retirer (lignes les plus chères du ticket), ingrédients déjà achetés pour la semaine.
    public static func weekOverBudgetFeedback(
        weekCostEur: Double, budgetEur: Double, mealCostEur: Double, drop: [String], weekIngredients: [String]
    ) -> String {
        let bought = weekIngredients.prefix(12).joined(separator: ", ")
        return "Courses de la semaine : \(BudgetMath.cents(weekCostEur)) € au prix moyen en supermarché (paquets entiers), "
            + "au-dessus du budget de \(BudgetMath.cents(budgetEur)) €. Ce repas coûte \(BudgetMath.cents(mealCostEur)) €."
            + (drop.isEmpty ? "" : " Sans : \(drop.joined(separator: ", ")) (lignes les plus chères des courses).")
            + " Propose un repas moins cher, même moment, macros proches, protéine principale parmi les moins chères "
            + "de budget_guide."
            + (bought.isEmpty ? "" : " Réutilise de préférence ces ingrédients déjà achetés pour la semaine : \(bought).")
    }

    /// Repères de budget envoyés à l'IA : coût minimum de la tâche, prix plafond des protéines, sources chiffrées.
    struct GuidePayload: Encodable {
        var minimumCostEur: Double?
        var budgetLevel: BudgetGuide.Level?
        var proteinCeilingEurPer100gProtein: Double
        var proteins: [GuideProtein]
        var cheap: [String]
        var pricey: [String]

        enum CodingKeys: String, CodingKey {
            case minimumCostEur = "minimum_eur"
            case budgetLevel = "budget_level"
            case proteinCeilingEurPer100gProtein = "protein_ceiling_eur_per_100g_protein"
            case proteins, cheap, pricey
        }
    }

    struct GuideProtein: Encodable {
        var name: String
        var eurPer100gProtein: Double
        var proteinG: Int
        var lean: Bool

        enum CodingKeys: String, CodingKey {
            case name
            case eurPer100gProtein = "eur_per_100g_protein"
            case proteinG = "protein_g"
            case lean
        }
    }

    /// Repères pour une portion : `days` jours au minimum (nil : pas de minimum), budget d'un jour pour le plafond.
    static func guidePayload(targets: MacroTotals, preferences: PromptPreferences, days: Int?, dailyBudgetEur: Double) -> GuidePayload? {
        let guide = BudgetGuide.make(
            targets: targets, excluded: preferences.dislikedFoods, allergies: preferences.allergies, diets: preferences.diets ?? [],
            accepted: Set(preferences.acceptedSmartBuys)
        )
        guard !guide.proteins.isEmpty else { return nil }
        return GuidePayload(
            minimumCostEur: days.map { guide.minimumEur(days: $0) }, budgetLevel: guide.level(dailyBudgetEur: dailyBudgetEur),
            proteinCeilingEurPer100gProtein: guide.proteinCeiling(dailyBudgetEur: dailyBudgetEur),
            proteins: guide.proteins.map {
                GuideProtein(
                    name: $0.name, eurPer100gProtein: $0.eurPer100gProtein, proteinG: Int($0.proteinG.rounded()), lean: $0.lean
                )
            },
            cheap: guide.cheap, pricey: guide.pricey
        )
    }
}
