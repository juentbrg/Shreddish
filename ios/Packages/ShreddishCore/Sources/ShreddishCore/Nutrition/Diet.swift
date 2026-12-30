import Foundation

/// Régime alimentaire (spec 017, FR-1703), cumulable. Envoyé à l'IA et vérifié localement.
public enum Diet: String, Codable, Sendable, CaseIterable {
    case vegetarian, vegan, pescatarian, halal, kosher, glutenFree = "gluten_free", lactoseFree = "lactose_free"

    static let meat = [
        "viande", "poulet", "dinde", "boeuf", "steak", "porc", "jambon", "lardon", "bacon", "saucisse",
        "saucisson", "chorizo", "veau", "agneau", "mouton", "canard", "lapin", "merguez", "pancetta", "gelatine",
        "rillette", "pate de campagne", "foie", "volaille", "entrecote", "bavette", "rumsteck", "faux filet", "onglet",
        "tournedos", "macreuse", "paleron", "jarret", "gigot", "escalope", "cotelette", "magret", "pintade", "dindon",
        "dindonneau", "chapon", "gesier", "rognon", "tripe", "boudin", "andouille", "andouillette", "chipolata", "cervelas",
        "coppa", "speck", "prosciutto", "salami", "mortadelle", "bresaola", "guanciale", "pastrami", "corned beef",
        "saindoux", "cordon bleu", "chevreuil", "sanglier", "biche", "faisan",
    ]
    /// Produits de la mer : listes des allergènes (poissons, crustacés, mollusques).
    static let seafood = Allergen.fish.words + Allergen.crustaceans.words + Allergen.molluscs.words
    static let dairy = [
        "lait", "fromage", "yaourt", "yogourt", "skyr", "beurre", "creme", "mozzarella", "emmental", "parmesan",
        "ricotta", "feta", "comte", "cheddar", "mascarpone", "petit suisse", "whey", "caseine", "lactoserum",
        "yoghourt", "faisselle", "cottage", "gruyere", "chevre", "brebis", "roquefort", "camembert", "brie", "raclette",
        "reblochon", "tomme", "burrata", "halloumi", "kefir", "ghee", "babeurre", "quark", "cancoillotte", "beaufort", "gouda",
        "edam", "mimolette", "pecorino", "grana padano", "manchego", "saint nectaire", "cantal", "boursin", "lassi", "paneer",
        "chantilly", "panna cotta", "dulce de leche", "gorgonzola", "munster", "maroilles", "morbier", "coulommiers", "fourme",
        "provolone", "tzatziki", "raita", "labneh", "stracciatella",
    ]
    static let pork = [
        "porc", "jambon", "lardon", "bacon", "chorizo", "saucisson", "pancetta", "gelatine", "rillette", "coppa", "speck",
        "prosciutto", "salami", "mortadelle", "guanciale", "boudin", "andouille", "andouillette", "chipolata", "saindoux",
        "filet mignon", "sanglier",
    ]
    static let alcohol = [
        "vin", "biere", "rhum", "cognac", "alcool", "porto", "madere", "xeres", "whisky", "vodka", "calvados", "armagnac",
        "cidre", "champagne", "pastis", "marsala", "sake", "mirin", "kirsch", "liqueur", "vermouth", "tequila",
    ]
    /// Crustacés, mollusques et poissons sans écailles : interdits en casher.
    static let shellfish = Allergen.crustaceans.words + Allergen.molluscs.words + [
        "anguille", "lotte", "requin", "roussette", "raie", "esturgeon", "caviar", "silure",
    ]

    /// Mots interdits, comparés mot à mot sur les noms normalisés.
    var forbidden: [String] {
        switch self {
        case .vegetarian: Self.meat + Self.seafood
        case .vegan: Self.meat + Self.seafood + Self.dairy
            + ["oeuf", "miel", "omelette", "mayonnaise", "aioli", "meringue", "frittata"]
        case .pescatarian: Self.meat
        case .halal: Self.pork + Self.alcohol
        case .kosher: Self.pork + Self.shellfish + ["lapin"]
        // Même liste que l'allergie : un oubli rend malade une personne cœliaque.
        case .glutenFree: Allergen.gluten.words
        case .lactoseFree: Self.dairy.filter { $0 != "whey" }
        }
    }

    /// Mentions retirées avant la recherche des mots interdits (« lait de coco », « pain sans gluten »).
    var allowedMentions: [String] {
        switch self {
        case .glutenFree: Allergen.gluten.allowedMentions
        case .lactoseFree: Allergen.milk.allowedMentions
        case .vegan: Allergen.milk.allowedMentions + Self.seaMentions + Self.meatFree
        case .vegetarian: Self.seaMentions + Self.meatFree
        case .pescatarian: Self.meatFree
        case .halal: ["vinaigre de cidre"]
        case .kosher: Self.seaMentions
        }
    }

    /// « Carottes en julienne », « œuf à la coque » : ni poisson ni coquillage.
    static let seaMentions = Allergen.fish.allowedMentions + Allergen.molluscs.allowedMentions
    static let meatFree = ["steak de soja", "steak de legume", "saucisse de soja", "saucisse de tofu", "escalope de soja"]

    /// Qualificatifs qui rendent tout le nom acceptable (« pain sans gluten », « steak végétal »).
    var exemptingQualifiers: [String] {
        switch self {
        case .glutenFree: ["sans gluten"]
        case .lactoseFree: ["sans lactose", "vegetal", "vegetale", "vegan", "vegane"]
        case .vegan: ["vegetal", "vegetale", "vegan", "vegane", "vegetalien", "vegetalienne"]
        case .vegetarian, .pescatarian: [
            "vegetal", "vegetale", "vegan", "vegane", "vegetalien", "vegetalienne", "vegetarien", "vegetarienne", "sans viande",
        ]
        case .halal, .kosher: []
        }
    }

    /// Premier ingrédient (ou nom du plat) interdit par l'un des régimes. Casher : viande et laitage jamais
    /// dans le même repas (le poisson reste permis avec le laitage).
    public static func violation(in meal: MealDTO, diets: [Diet]) -> (diet: Diet, food: String)? {
        let names = [meal.name] + meal.ingredients.map(\.name)
        for diet in diets {
            for name in names where diet.forbids(name) { return (diet, name) }
        }
        if diets.contains(.kosher), let meat = names.first(where: Diet.pescatarian.forbids),
           let dairy = names.first(where: containsDairy) {
            return (.kosher, meat == dairy ? meat : "\(meat) + \(dairy)")
        }
        return nil
    }

    /// Qualificatifs qui font d'un nom un produit non laitier (règle casher).
    static let dairyExemptions = ["vegetal", "vegetale", "vegan", "vegane"]

    /// Laitage, laits végétaux exceptés ; « sans lactose » reste du lait.
    static func containsDairy(_ name: String) -> Bool {
        names(name, dairy, without: Diet.lactoseFree.allowedMentions, unless: dairyExemptions)
    }

    /// Un mot de `words` figure dans le nom, mentions autorisées retirées d'abord. Mots entiers, ponctuation et élisions
    /// séparées comme pour les allergènes : « flocons d'avoine » contient « avoine », « crevettes, cuites » « crevette ».
    private static func names(_ name: String, _ words: [String], without mentions: [String], unless qualifiers: [String]) -> Bool {
        var text = " " + Allergen.key(name) + " "
        if qualifiers.contains(where: { text.contains(" " + Allergen.key($0) + " ") }) { return false }
        for mention in mentions { text = text.replacingOccurrences(of: " " + Allergen.key(mention) + " ", with: " ") }
        return words.contains { text.contains(" " + Allergen.key($0) + " ") }
    }

    /// Mentions autorisées retirées d'abord (« poulet au lait de coco » reste interdit en végétarien).
    func forbids(_ name: String) -> Bool {
        Self.names(name, forbidden, without: allowedMentions, unless: exemptingQualifiers)
    }
}
