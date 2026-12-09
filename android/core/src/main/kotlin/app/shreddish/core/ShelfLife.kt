package app.shreddish.core

/**
 * Conservation des paquets entamés (spec 027, FR-2723, portage de `ShelfLife.swift`) : jours où un paquet entamé reste
 * bon, par produit (catalogue, jour d'ouverture = 0 ; portions scellées comme pots et œufs : vie scellée). Repères des
 * tableaux de conservation (USDA, services universitaires) et mentions des emballages, le plus court retenu.
 */
object ShelfLife {
    /** Produit inconnu du catalogue : supposé se garder au-delà des plannings suivis (le report remonte 4 plannings). */
    const val PANTRY_DAYS = 90
    /** Surgelé (version surgelée d'un produit frais, achat malin congelé) : 8 mois au congélateur. */
    const val FROZEN_DAYS = 240
    /** Reste « pour la suite » s'il tient jusqu'au bout d'un planning de 7 jours suivi d'un autre : 13 jours après l'achat. */
    const val CARRY_DAYS = 13

    /**
     * Stock acheté le jour `bought` (numéro de jour) encore bon jusqu'au jour `last` inclus. Achat compté au premier jour
     * du planning : l'ouverture vient après, la règle reste prudente.
     */
    fun usable(keepsDays: Int, bought: Int, last: Int) = last - bought <= keepsDays
}

/** Stock reporté d'un planning au suivant (FR-2722) : ingrédient (quantité mangeable) et jour d'achat, jamais enregistré. */
data class StockItem(
    val ingredient: IngredientDTO, val boughtDay: Int, val manualId: String? = null,
    /** Viande à la coupe congelée à la maison (FR-2726) : même ligne de courses que le frais, 8 mois de conservation. */
    val frozen: Boolean = false,
)

/**
 * Article du stock montré dans les courses : ce qui reste et le dernier jour où il est bon (FR-2723), numéro de jour.
 * `manualId` : article ajouté à la main (FR-2725).
 */
data class StockEntry(
    val ingredient: IngredientDTO, val lastDay: Int, val manualId: String? = null,
    /** Quantité (mangeable) déjà prise par les repas mangés du planning montré (FR-2728), retirée de `ingredient`. */
    val eaten: Double = 0.0,
)
