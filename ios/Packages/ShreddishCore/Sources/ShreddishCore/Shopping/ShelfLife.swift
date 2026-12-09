import Foundation

/// Conservation des paquets entamés (spec 027, FR-2723) : jours où un paquet entamé reste bon, par produit (catalogue,
/// jour d'ouverture = 0 ; portions scellées comme pots et œufs : vie scellée). Repères des tableaux de conservation
/// (USDA, services universitaires) et mentions « à consommer dans les x jours après ouverture », le plus court retenu.
public enum ShelfLife {
    /// Produit inconnu du catalogue : supposé se garder au-delà des plannings suivis (le report remonte 4 plannings).
    public static let pantryDays = 90
    /// Surgelé (version surgelée d'un produit frais, achat malin congelé) : 8 mois au congélateur.
    public static let frozenDays = 240
    /// Reste « pour la suite » s'il tient jusqu'au bout d'un planning de 7 jours suivi d'un autre : 13 jours après l'achat.
    public static let carryDays = 13

    /// Stock acheté le jour `bought` (numéro de jour) encore bon jusqu'au jour `last` inclus. Achat compté au premier
    /// jour du planning : l'ouverture vient après, la règle reste prudente.
    public static func usable(keepsDays: Int, bought: Int, through last: Int) -> Bool {
        last - bought <= keepsDays
    }
}

/// Stock reporté d'un planning au suivant (FR-2722) : ingrédient (quantité mangeable) et jour d'achat. Recalculé à la
/// demande, jamais enregistré.
public struct StockItem: Sendable, Equatable {
    public var ingredient: IngredientDTO
    /// Numéro de jour (`LocalDay.julianDayNumber`) du premier jour du planning qui l'a acheté, ou de l'ajout à la main.
    public var boughtDay: Int
    /// Article ajouté à la main (`ManualStockItem.id`), gardé d'un planning à l'autre (FR-2725) ; `nil` : reste calculé.
    public var manualID: UUID?
    /// Viande à la coupe congelée à la maison (FR-2726) : même ligne de courses que le frais, 8 mois de conservation.
    public var frozen: Bool

    public init(ingredient: IngredientDTO, boughtDay: Int, manualID: UUID? = nil, frozen: Bool = false) {
        self.ingredient = ingredient
        self.boughtDay = boughtDay
        self.manualID = manualID
        self.frozen = frozen
    }
}

/// Article du stock montré dans les courses : ce qui reste et le dernier jour où il est bon (FR-2723).
public struct StockEntry: Sendable, Equatable {
    public var ingredient: IngredientDTO
    public var lastDay: LocalDay
    /// Article ajouté à la main (FR-2725) ; `nil` : reste des courses cochées.
    public var manualID: UUID?
    /// Quantité (mangeable) déjà prise par les repas mangés du planning montré (FR-2728), retirée de `ingredient`.
    public var eaten: Double = 0

    public init(ingredient: IngredientDTO, lastDay: LocalDay, manualID: UUID? = nil) {
        self.ingredient = ingredient
        self.lastDay = lastDay
        self.manualID = manualID
    }
}
