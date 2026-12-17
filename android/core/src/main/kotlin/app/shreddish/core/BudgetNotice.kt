package app.shreddish.core

/**
 * Position des courses d'un planning face au budget et au plafond du foyer (spec 027 ; 2026-12-15), mêmes cas que la
 * pastille de la carte des courses (`BudgetStanding` iOS). Montants dans la même devise ; `checkout` : ticket,
 * `eaten` : ticket sans le stock gardé pour la suite (FR-2723).
 */
enum class BudgetStanding(val raw: String) {
    IN_BUDGET("inBudget"),
    /** Au-dessus du budget, sous le plafond : information, pas une alerte. */
    OVER_BUDGET("overBudget"),
    /** Ticket au-dessus du plafond seulement à cause du stock gardé pour la suite : information. */
    STOCK_OVER_CEILING("stockOverCeiling"),
    /** Ce qui est mangé dépasse le plafond : alerte, « Réduire le coût » proposé. */
    OVER_CEILING("overCeiling");

    val isAlert get() = this == OVER_CEILING

    companion object {
        const val EPSILON = 0.005

        fun of(checkout: Double, eaten: Double, budget: Double, ceiling: Double): BudgetStanding = when {
            checkout <= budget + EPSILON -> IN_BUDGET
            checkout <= ceiling + EPSILON -> OVER_BUDGET
            eaten <= ceiling + EPSILON -> STOCK_OVER_CEILING
            else -> OVER_CEILING
        }

        fun fromRaw(raw: String?) = entries.firstOrNull { it.raw == raw }
    }
}

/**
 * Bandeau du budget d'un planning, effaçable (2026-12-15, `BudgetNotice` iOS). Effacé pour une position : caché tant
 * que le planning reste dans cette position ; montré de nouveau quand elle change, puis effaçable à nouveau.
 * `load` / `save` : effacements par planning (identifiant → position), réglage de l'appareil qui survit au redémarrage.
 */
class BudgetNotice(private val load: () -> Map<String, String>, private val save: (Map<String, String>) -> Unit) {
    fun dismissed(planId: String): BudgetStanding? = BudgetStanding.fromRaw(load()[planId])

    fun dismiss(standing: BudgetStanding, planId: String) = save(load() + (planId to standing.raw))

    /** Bandeau montré : hors budget et pas effacé pour cette même position. */
    fun isShown(standing: BudgetStanding, planId: String) = standing != BudgetStanding.IN_BUDGET && dismissed(planId) != standing
}
