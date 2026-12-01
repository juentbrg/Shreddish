package app.shreddish.core

/**
 * Protéines adaptées au budget (portage de `BudgetProtein.swift`, spec 027, FR-2717) : sans réglage manuel, le g/kg
 * de l'objectif descend par paliers de 0,1 jusqu'à ce que le minimum estimé d'une semaine tienne sous le plafond,
 * jamais sous 1,6 g/kg. Réglage manuel : jamais ajusté, seulement signalé.
 */
object BudgetProtein {
    const val FLOOR_PER_KG = 1.6

    /** Réglage manuel sous 1,6 g/kg en sèche : risque de perte musculaire en déficit, à signaler. */
    fun risksMuscleLoss(goal: Goal, manualPerKg: Double?): Boolean =
        goal == Goal.CUT && manualPerKg != null && manualPerKg < FLOOR_PER_KG - 1e-9

    /** Plafond d'une semaine en euros France pour une portion, base, filtres et astuces. */
    data class Budget(
        val weeklyCeilingEur: Double, val basis: BudgetBasis = BudgetBasis.CHECKOUT, val excluded: List<String> = emptyList(),
        val allergies: List<String> = emptyList(), val diets: List<Diet> = emptyList(), val accepted: Set<String> = emptySet(),
        val variety: Variety = Variety.BALANCED,
        /** Variété automatique (FR-2720) : `variety` ignorée, adaptée au budget. */
        val autoVariety: Boolean = false,
    )

    /** Budget de l'appareil, tenu à jour par l'application (préférences, foyer, niveau de prix, astuces). */
    @Volatile var device: Budget? = null

    private val cache = java.util.concurrent.ConcurrentHashMap<String, Any>()
    private object None

    /** Variété adaptée au budget (FR-2720) : marge du plafond sur le minimum d'une semaine en équilibré. */
    fun adaptedVariety(input: ProfileInput, budget: Budget): Variety {
        val key = "variety|$input|$budget"
        (cache[key] as? Variety)?.let { return it }
        val minimum = minimum(input, input.proteinPerKg ?: input.goal.defaultProteinPerKg, budget.copy(variety = Variety.BALANCED))
        val result = if (minimum != null && minimum > 0) Variety.adapted(budget.weeklyCeilingEur / minimum) else Variety.BALANCED
        cache[key] = result
        return result
    }

    /** Variété retenue : réglage de l'utilisateur, sinon adaptée au budget. */
    fun variety(input: ProfileInput, budget: Budget) = if (budget.autoVariety) adaptedVariety(input, budget) else budget.variety

    private fun resolved(input: ProfileInput, budget: Budget) = budget.copy(variety = variety(input, budget), autoVariety = false)

    /** g/kg adapté au budget ; null : réglage manuel, valeur de l'objectif qui tient déjà, ou minimum inconnu. */
    fun perKg(input: ProfileInput, rawBudget: Budget): Double? {
        if (input.proteinPerKg != null || rawBudget.weeklyCeilingEur <= 0) return null
        val budget = resolved(input, rawBudget)
        val key = "$input|$budget"
        cache[key]?.let { return it as? Double }
        val startTenths = Math.round(input.goal.defaultProteinPerKg * 10).toInt()
        val floorTenths = Math.round(FLOOR_PER_KG * 10).toInt()
        var result: Double? = if (startTenths > floorTenths) FLOOR_PER_KG else null
        for (tenths in startTenths downTo floorTenths) {
            val minimum = minimum(input, tenths / 10.0, budget) ?: return null
            if (minimum <= budget.weeklyCeilingEur) {
                result = if (tenths < startTenths) tenths / 10.0 else null
                break
            }
        }
        if (cache.size > 32) cache.clear()
        cache[key] = result ?: None
        return result
    }

    /** Le minimum estimé d'une semaine avec ce g/kg tient-il sous le plafond ? null si minimum inconnu. */
    fun fits(input: ProfileInput, perKg: Double, budget: Budget): Boolean? = minimum(input, perKg, resolved(input, budget))?.let { it <= budget.weeklyCeilingEur }

    internal fun minimum(input: ProfileInput, perKg: Double, budget: Budget): Double? {
        val targets = runCatching { NutritionCalculator.targets(input.copy(proteinPerKg = perKg)) }.getOrNull() ?: return null
        val guide = BudgetGuide.make(targets.macros, budget.excluded, budget.allergies, budget.diets, budget.accepted, budget.variety)
        return if (guide.floorPerDayEur > 0) guide.minimumEur(7, basis = budget.basis) else null
    }
}
