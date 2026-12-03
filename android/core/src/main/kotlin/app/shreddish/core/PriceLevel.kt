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

/** Habitudes d'achat (portage de `ShoppingHabits`, spec 024 FR-2407) : type de magasin et gamme. */
data class ShoppingHabits(val store: Store = Store.SUPERMARKET, val range: Range = Range.MIXED) {
    enum class Store(val raw: String) { SUPERMARKET("supermarket"), CONVENIENCE("convenience") }
    enum class Range(val raw: String) { BUDGET("budget"), MIXED("mixed"), BRANDS("brands") }

    /** Mesuré sur Open Prices (2026-11-30) : proximité +8 % ; 1er quartile −9 %, médiane +28 % du catalogue. */
    val factor: Double get() {
        val store = if (store == Store.CONVENIENCE) 1.08 else 1.0
        val range = when (range) { Range.BUDGET -> 0.91; Range.MIXED -> 1.0; Range.BRANDS -> 1.28 }
        return store * range
    }

    companion object {
        val STANDARD = ShoppingHabits()
        fun of(store: String?, range: String?) = ShoppingHabits(
            Store.entries.firstOrNull { it.raw == store } ?: Store.SUPERMARKET, Range.entries.firstOrNull { it.raw == range } ?: Range.MIXED,
        )
    }
}

/** Facteur appliqué aux prix (portage de `PriceLevel`) : base de la région et des habitudes, recalé sur les tickets. */
data class PriceLevel(val region: PriceRegion, val factor: Double, val receiptCount: Int, val habitsFactor: Double = 1.0) {
    val isCalibrated get() = receiptCount > 0

    /** Base sans tickets : région × habitudes d'achat. */
    val base get() = region.baseFactor * habitsFactor

    /** Coût du catalogue (euros France) dans la devise locale. */
    fun local(franceAmount: Double) = franceAmount * factor

    /** Montant local (budget) en euros France. */
    fun france(localAmount: Double) = if (factor > 0) localAmount / factor else localAmount

    /** Écart avec les prix moyens de la région, en pourcentage entier signé. */
    val adjustmentPercent get() = ((factor / base - 1) * 100).roundedSwift().toInt()

    /** Budget par défaut et bornes du réglage dans la devise locale, arrondis à 5. */
    fun localBudget(franceAmount: Double) = (franceAmount * region.baseFactor / 5).roundedSwift() * 5

    /** Bornes du budget hebdo du foyer dans la devise locale : 50 à 300 € par portion en France (spec 024, FR-2409). */
    fun budgetRange(portions: Double = 1.0): ClosedFloatingPointRange<Double> {
        val share = maxOf(portions, 1.0)
        return localBudget(MIN_WEEKLY_BUDGET_FRANCE * share)..localBudget(MAX_WEEKLY_BUDGET_FRANCE * share)
    }

    /** Raccourcis de budget du foyer dans la devise locale, tous au-dessus du minimum. */
    fun budgetPresets(portions: Double = 1.0): List<Double> {
        val share = maxOf(portions, 1.0)
        return listOf(50.0, 60.0, 70.0, 80.0, 100.0).map { localBudget(it * share) }.distinct().sorted()
    }

    companion object {
        const val MIN_RECEIPTS = 2
        /**
         * Budget hebdo le plus bas réellement tenable pour un sportif, par portion, en euros France (FR-2409) : en dessous,
         * les cibles de protéines ne tiennent plus avec les prix relevés. Converti par pays avec son niveau de prix.
         */
        const val MIN_WEEKLY_BUDGET_FRANCE = 50.0
        const val MAX_WEEKLY_BUDGET_FRANCE = 300.0
        const val MIN_ESTIMATE = 10.0
        val CLAMP = 0.6..1.6
        val FRANCE = PriceLevel(PriceRegion.FRANCE, 1.0, 0)

        /** Médiane des rapports payé ÷ estimé, bornée autour de la base ; au moins `MIN_RECEIPTS` tickets. */
        fun calibrated(
            region: PriceRegion, receipts: List<ReceiptSample>, excluding: String? = null, habits: ShoppingHabits = ShoppingHabits.STANDARD,
        ): PriceLevel {
            val base = region.baseFactor * habits.factor
            val ratios = receipts.filter { it.planId != excluding && it.estimatedFrance >= MIN_ESTIMATE && it.paid > 0 }
                .map { it.paid / it.estimatedFrance }.sorted()
            if (ratios.size < MIN_RECEIPTS) return PriceLevel(region, base, 0, habits.factor)
            val middle = ratios.size / 2
            val median = if (ratios.size % 2 == 0) (ratios[middle - 1] + ratios[middle]) / 2 else ratios[middle]
            val factor = median.coerceIn(base * CLAMP.start, base * CLAMP.endInclusive)
            return PriceLevel(region, factor, ratios.size, habits.factor)
        }
    }
}
