import ShreddishCore
import SwiftUI

/// Suggestions d'autocomplétion des listes de préférences.
enum Suggestions {
    static let equipment = [
        "Micro-ondes", "Four", "Plaques de cuisson", "Airfryer", "Robot cuiseur", "Mixeur plongeant", "Blender",
        "Autocuiseur", "Cuiseur à riz", "Cuiseur vapeur", "Poêle", "Wok", "Casserole", "Plancha", "Grill",
        "Grille-pain", "Gaufrier", "Croque-monsieur", "Mijoteuse", "Robot pâtissier", "Balance de cuisine",
        "Mandoline", "Hachoir", "Boîtes de conservation",
    ]

    static let supplements = [
        "Whey", "Isolat de whey", "Caséine", "Protéine végétale", "Créatine", "Gainer", "Barres protéinées",
        "Oméga-3", "Vitamine D", "Multivitamines", "Magnésium", "Zinc", "BCAA", "Électrolytes", "Caféine",
    ]

    /// Les 14 allergènes à déclaration obligatoire dans l'UE.
    static let allergens = [
        "Gluten", "Crustacés", "Œufs", "Poisson", "Arachide", "Soja", "Lait", "Fruits à coque", "Céleri",
        "Moutarde", "Sésame", "Sulfites", "Lupin", "Mollusques",
    ]

    /// Libellé affiché d'une valeur enregistrée (en français) : traduit si c'est un nom connu (`FoodNames`).
    static func label(_ value: String) -> String { FoodNames.label(value) }

    static let foods = [
        "Poulet", "Dinde", "Bœuf", "Steak haché", "Porc", "Jambon", "Saumon", "Thon", "Cabillaud", "Crevettes",
        "Œufs", "Tofu", "Lentilles", "Pois chiches", "Haricots rouges", "Riz", "Pâtes", "Pommes de terre",
        "Patate douce", "Quinoa", "Semoule", "Flocons d'avoine", "Pain complet", "Brocoli", "Courgette",
        "Épinards", "Haricots verts", "Carottes", "Poivron", "Champignons", "Tomate", "Avocat", "Banane",
        "Pomme", "Fruits rouges", "Skyr", "Fromage blanc", "Yaourt grec", "Fromage", "Lait", "Beurre de cacahuète",
        "Amandes", "Chocolat noir", "Coriandre", "Oignon", "Ail", "Champignons de Paris", "Aubergine", "Chou-fleur",
    ]
}

/// Noms d'aliments, de compléments et d'équipements traduits à l'affichage (QA 2026-12-14) : suggestions des
/// préférences et produits du catalogue de prix. La valeur enregistrée reste en français, comme l'attendent la
/// vérification des allergènes, la génération et les courses ; un nom libre (saisi ou venu de l'IA, table Ciqual)
/// s'affiche tel quel. Traductions dans le catalogue de textes, clé = nom français (commentaire « Nom d'aliment »).
enum FoodNames {
    static let vocabulary: Set<String> = Set(
        Suggestions.foods + Suggestions.supplements + Suggestions.allergens + Suggestions.equipment
    ).union(PriceCatalog.shared.products.map(\.label))

    /// Suffixes des lignes surgelées ou congelées à la maison (`ManualStock.frozenName`, `homeFrozenName`), libellés
    /// des choix du stock (« Surgelé », « Congelé ») en minuscules.
    private static let suffixes = [
        (" · surgelé", String(localized: "Surgelé")), (" · congelé", String(localized: "Congelé")),
    ]

    static func label(_ name: String) -> String {
        for (suffix, word) in suffixes where name.hasSuffix(suffix) {
            let base = String(name.dropLast(suffix.count))
            guard vocabulary.contains(base) else { return name }
            return translated(base) + " · " + word.lowercased(with: Format.locale)
        }
        return vocabulary.contains(name) ? translated(name) : name
    }

    private static func translated(_ key: String) -> String {
        Bundle.main.localizedString(forKey: key, value: key, table: nil)
    }
}
