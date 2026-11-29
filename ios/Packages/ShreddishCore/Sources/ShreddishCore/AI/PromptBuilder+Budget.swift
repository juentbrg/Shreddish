import Foundation

extension PromptBuilder {
    /// Repas renvoyé à l'IA quand les courses de la semaine dépassent le plafond (spec 027) : total des courses,
    /// coût du repas et de ses ingrédients chers, plafond du remplaçant, ingrédients déjà achetés pour la semaine.
    public static func weekOverBudgetFeedback(
        weekCostEur: Double, budgetEur: Double, mealCostEur: Double, limitEur: Double, expensive: [IngredientDTO],
        weekIngredients: [String]
    ) -> String {
        let items = expensive.map { "\($0.name) \(String(format: "%.2f", $0.costEur)) €" }.joined(separator: ", ")
        let bought = weekIngredients.prefix(12).joined(separator: ", ")
        return "Courses de la semaine : \(BudgetMath.cents(weekCostEur)) € au prix moyen en supermarché, au-dessus du "
            + "budget de \(BudgetMath.cents(budgetEur)) €. Ce repas coûte \(BudgetMath.cents(mealCostEur)) €"
            + (items.isEmpty ? "" : " (les plus chers : \(items))")
            + ". Propose un repas moins cher, au plus \(BudgetMath.cents(limitEur)) €, même moment, macros proches."
            + (bought.isEmpty ? "" : " Réutilise de préférence ces ingrédients déjà achetés pour la semaine : \(bought).")
            + " Produits bon marché : œufs, yaourt nature ou fromage blanc, légumineuses, poulet entier ou cuisses, porc, "
            + "légumes surgelés, riz, pâtes."
    }
}
