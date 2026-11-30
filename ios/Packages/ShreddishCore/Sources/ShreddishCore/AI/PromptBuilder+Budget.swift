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
}
