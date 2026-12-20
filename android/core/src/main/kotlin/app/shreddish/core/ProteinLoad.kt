package app.shreddish.core

/**
 * D'où viennent les protéines d'un jour (portage de `ProteinLoad.swift`, spec 033, notes du 2026-12-16) : féculents
 * (élastiques et rigides), sources denses (levier protéines du solveur, compléments à macros, œufs entiers). Sert au retour chiffré
 * d'un jour aux protéines en trop.
 */
data class ProteinLoad(
    /** Protéines portées par les féculents (élastiques et rigides). */
    val starchProteinG: Double,
    /** Sources denses, les plus chargées d'abord. */
    val dense: List<Source>,
    /** Féculents riches en protéines (légumineuses : au moins 0,35 g de protéines par g de glucides). */
    val proteinRichStarches: List<String>,
) {
    /** Source dense : nom, repas qui la contiennent, protéines du jour ; `outsideMains` : petit-déjeuner ou collation. */
    data class Source(val name: String, val meals: Int, val proteinG: Double, val outsideMains: Boolean)

    companion object {
        /** Féculent riche en protéines : légumineuses (lentilles 0,5, pois chiches 0,4), pas les pâtes complètes (0,2). */
        const val RICH_STARCH_RATIO = 0.35

        /** Ingrédients non rapprochés ignorés. */
        fun of(meals: List<MealDTO>, resolver: NutritionResolver): ProteinLoad {
            var starch = 0.0
            val dense = LinkedHashMap<String, Source>()
            val rich = mutableListOf<String>()
            for (meal in meals) {
                val seen = mutableSetOf<String>()
                for (ingredient in meal.ingredients) {
                    val perGram = resolver.macrosPerGram(ingredient) ?: continue
                    val grams = ingredient.grams ?: continue
                    val protein = perGram.proteinG * grams
                    val supplement = PortionAdjuster.servingG(ingredient, resolver) != null
                    val lever = if (PortionAdjuster.adjustable(ingredient, resolver)) PortionAdjuster.lever(ingredient, perGram, resolver) else null
                    // Œufs entiers (FR-3311) : source dense, posée à l'œuf près par le solveur.
                    if (supplement || lever == PortionAdjuster.Lever.PROTEIN || WholeEgg.isWholeEgg(ingredient)) {
                        val key = NutritionResolver.key(ingredient.name)
                        val current = dense[key] ?: Source(ingredient.name, 0, 0.0, false)
                        dense[key] = current.copy(
                            meals = current.meals + if (seen.add(key)) 1 else 0,
                            proteinG = current.proteinG + protein,
                            outsideMains = current.outsideMains || (meal.type != MealType.LUNCH && meal.type != MealType.DINNER),
                        )
                    } else if (lever == PortionAdjuster.Lever.CARBS || PortionAdjuster.isPlaced(ingredient)) {
                        starch += protein
                        if (perGram.carbsG > 0 && perGram.proteinG / perGram.carbsG >= RICH_STARCH_RATIO && ingredient.name !in rich) {
                            rich += ingredient.name
                        }
                    }
                }
            }
            return ProteinLoad(starch, dense.values.sortedByDescending { it.proteinG }, rich)
        }
    }
}
