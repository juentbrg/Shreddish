package app.shreddish.core

/**
 * Région de prix (portage de `PriceRegion`, spec 024) : coûts stockés en euros France, convertis à l'affichage dans la
 * devise de l'utilisateur. Budget et montant payé restent dans sa devise.
 */
data class PriceRegion(val code: String, val currency: String, val baseFactor: Double, val isSupported: Boolean) {
    companion object {
        val FRANCE = PriceRegion("FR", "EUR", 1.0, true)
        /** Eurostat `prc_ppp_ind` A0101 2024 rapporté à la France ; franc suisse au taux moyen 2024. */
        private val SUPPORTED = mapOf(
            "FR" to FRANCE, "MC" to PriceRegion("MC", "EUR", 1.0, true), "BE" to PriceRegion("BE", "EUR", 0.96, true),
            "LU" to PriceRegion("LU", "EUR", 1.13, true), "CH" to PriceRegion("CH", "CHF", 1.37, true),
        )

        fun of(regionCode: String?): PriceRegion {
            val code = regionCode?.uppercase() ?: return FRANCE
            return SUPPORTED[code] ?: PriceRegion(code, "EUR", 1.0, false)
        }
    }
}

/** Ticket réel d'un planning : payé (devise locale) face au ticket estimé (euros France). */
data class ReceiptSample(val planId: String, val paid: Double, val estimatedFrance: Double)

/** Facteur appliqué aux prix (portage de `PriceLevel`) : base de la région, recalé sur les tickets de caisse. */
data class PriceLevel(val region: PriceRegion, val factor: Double, val receiptCount: Int) {
    val isCalibrated get() = receiptCount > 0

    /** Coût du catalogue (euros France) dans la devise locale. */
    fun local(franceAmount: Double) = franceAmount * factor

    /** Montant local (budget) en euros France. */
    fun france(localAmount: Double) = if (factor > 0) localAmount / factor else localAmount

    /** Écart avec les prix moyens de la région, en pourcentage entier signé. */
    val adjustmentPercent get() = ((factor / region.baseFactor - 1) * 100).roundedSwift().toInt()

    /** Budget par défaut et bornes du réglage dans la devise locale, arrondis à 5. */
    fun localBudget(franceAmount: Double) = (franceAmount * region.baseFactor / 5).roundedSwift() * 5

    companion object {
        const val MIN_RECEIPTS = 2
        const val MIN_ESTIMATE = 10.0
        val CLAMP = 0.6..1.6
        val FRANCE = PriceLevel(PriceRegion.FRANCE, 1.0, 0)

        /** Médiane des rapports payé ÷ estimé, bornée autour de la base ; au moins `MIN_RECEIPTS` tickets. */
        fun calibrated(region: PriceRegion, receipts: List<ReceiptSample>, excluding: String? = null): PriceLevel {
            val ratios = receipts.filter { it.planId != excluding && it.estimatedFrance >= MIN_ESTIMATE && it.paid > 0 }
                .map { it.paid / it.estimatedFrance }.sorted()
            if (ratios.size < MIN_RECEIPTS) return PriceLevel(region, region.baseFactor, 0)
            val middle = ratios.size / 2
            val median = if (ratios.size % 2 == 0) (ratios[middle - 1] + ratios[middle]) / 2 else ratios[middle]
            val factor = median.coerceIn(region.baseFactor * CLAMP.start, region.baseFactor * CLAMP.endInclusive)
            return PriceLevel(region, factor, ratios.size)
        }
    }
}
