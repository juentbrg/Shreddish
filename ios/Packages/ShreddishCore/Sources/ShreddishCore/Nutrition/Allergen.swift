import Foundation

/// Les 14 allergènes à déclaration obligatoire dans l'UE (règlement INCO 1169/2011), vérifiés localement sur tout
/// plat avant qu'il entre dans un planning. Principe : en cas de doute, refuser (un faux positif coûte un nouvel
/// essai, un oubli peut coûter une réaction). Noms d'ingrédients en français (Ciqual), saisies de l'utilisateur
/// dans les 5 langues de l'app.
public enum Allergen: String, Codable, Sendable, CaseIterable {
    case gluten, crustaceans, eggs, fish, peanuts, soy, milk, treeNuts = "tree_nuts", celery, mustard, sesame
    case sulphites, lupin, molluscs

    /// Familles visées par une allergie saisie (« Fruits à coque », « amande », « peanut », « Milch ») ; vide
    /// pour un aliment hors des 14 (kiwi, fraise) : comparé alors mot à mot.
    public static func families(for allergy: String) -> Set<Allergen> {
        let allergy = withoutExamples(allergy)
        let text = key(allergy)
        guard !text.isEmpty else { return [] }
        var found = Set<Allergen>()
        for family in allCases {
            // « noix de coco », « lait d'amande » : mentions sans la famille retirées d'abord.
            var rest = " " + text + " "
            for mention in family.allowedMentions { rest = rest.replacingOccurrences(of: " " + key(mention) + " ", with: " ") }
            let named = family.synonyms.contains { rest.contains(" " + key($0) + " ") }
            if named || family.match(in: allergy) != nil { found.insert(family) }
        }
        if seafoodTerms.contains(where: { (" " + text + " ").contains(" " + key($0) + " ") }) {
            found.formUnion([.crustaceans, .molluscs])
        }
        return found
    }

    /// « Œufs (oeuf, quiche, brioche, etc.) » envoyé à l'IA → « Œufs » : les exemples ne sont pas d'autres allergies.
    static func withoutExamples(_ allergy: String) -> String {
        guard allergy.hasSuffix(", etc.)"), let open = allergy.range(of: " (") else { return allergy }
        return String(allergy[..<open.lowerBound])
    }

    /// Étiquettes Open Food Facts (`allergens_tags`, `traces_tags`) sans préfixe de langue.
    static let openFoodFactsTags: [String: Allergen] = [
        "gluten": .gluten, "crustaceans": .crustaceans, "eggs": .eggs, "fish": .fish, "peanuts": .peanuts,
        "soybeans": .soy, "milk": .milk, "nuts": .treeNuts, "celery": .celery, "mustard": .mustard,
        "sesame-seeds": .sesame, "sulphur-dioxide-and-sulphites": .sulphites, "lupin": .lupin, "molluscs": .molluscs,
    ]

    /// Étiquette Open Food Facts (ex. « en:milk »).
    public static func openFoodFacts(tag: String) -> Allergen? {
        openFoodFactsTags[tag.split(separator: ":").last.map(String.init) ?? tag]
    }

    /// « Fruits de mer » saisi : crustacés et mollusques.
    static let seafoodTerms = [
        "fruit de mer", "seafood", "shellfish", "meeresfrucht", "meeresfruchte", "marisco", "frutti di mare", "frutto di mare",
    ]

    /// Aliment Ciqual du groupe laitier dont le nom contient l'un de ces mots : spécialité végétale, non laitière.
    static let plantMarkers = ["vegetal", "vegetale", "soja"]

    /// Termes qui désignent la famille dans une saisie (fr, en, es, de, it), en forme normalisée.
    var synonyms: [String] {
        switch self {
        case .gluten: [
            "gluten", "ble", "froment", "coeliaque", "celiaque", "wheat", "celiac", "coeliac", "weizen", "trigo",
            "grano", "frumento", "glutine", "zoliakie", "celiachia", "celiaquia",
        ]
        case .crustaceans: [
            "crustace", "crustacean", "krebstier", "krustentier", "crustaceo", "crostaceo", "crostacei", "krebstiere",
            "krustentiere", "shrimp", "prawn", "crab", "lobster", "garnele", "garnelen", "krabbe", "krabben", "hummer",
            "camaron", "camarones", "langosta", "cangrejo", "gambero", "gamberi", "gamberetti", "granchio", "aragosta",
        ]
        case .eggs: ["oeuf", "egg", "eier", "huevo", "uovo", "uova", "ei", "huhnerei", "huhnereier"]
        case .fish: [
            "poisson", "fish", "fisch", "pescado", "pesce", "fische", "pescados", "pesci", "salmon", "tuna", "cod", "trout",
            "lachs", "thunfisch", "kabeljau", "forelle", "atun", "bacalao", "tonno", "salmone", "merluzzo",
        ]
        case .peanuts: [
            "arachide", "cacahuete", "cacahouete", "peanut", "groundnut", "erdnuss", "mani", "arachidi",
            "nocciolina", "noccioline", "erdnusse", "cacahuate",
        ]
        case .soy: ["soja", "soy", "soya", "soia", "sojabohne", "sojabohnen", "soybean"]
        case .milk: [
            "lait", "lactose", "laitier", "milk", "dairy", "milch", "laktose", "milcheiweiss", "leche",
            "lacteo", "lactosa", "latte", "latticini", "lattosio", "plv", "aplv", "cheese", "butter", "yogurt", "yoghurt",
            "cream", "kase", "joghurt", "sahne", "milchprodukt", "milchprodukte", "queso", "mantequilla", "nata", "yogur",
            "formaggio", "formaggi", "burro", "panna",
        ]
        case .treeNuts: [
            "fruit a coque", "noix", "nut", "tree nut", "nuss", "schalenfrucht", "fruto de cascara", "fruto seco",
            "frutos seco", "frutta a guscio", "frutta secca", "oleagineux", "nusse", "schalenfruchte", "almond", "hazelnut",
            "walnut", "cashew", "pistachio", "mandel", "mandeln", "haselnuss", "haselnusse", "walnuss", "walnusse", "pistazie",
            "pistazien", "nuez", "nueces", "almendra", "avellana", "anacardo", "pistacho", "mandorla", "mandorle", "nocciola",
            "nocciole", "noce", "noci", "pistacchio", "pistacchi",
        ]
        case .celery: ["celeri", "celery", "celeriac", "sellerie", "apio", "sedano"]
        case .mustard: ["moutarde", "mustard", "senf", "mostaza", "senape"]
        case .sesame: ["sesame", "sesam", "sesamo"]
        case .sulphites: [
            "sulfite", "sulphite", "anhydride sulfureux", "sulfur dioxide", "sulfit", "schwefeldioxid", "sulfito",
            "solfito", "solfiti",
        ]
        case .lupin: ["lupin", "lupine", "lupinen", "altramuz", "altramuces", "lupino", "lupini"]
        case .molluscs: [
            "mollusque", "mollusc", "mollusk", "weichtier", "molusco", "mollusco", "molluschi", "weichtiere", "mussel", "oyster",
            "squid", "octopus", "scallop", "muschel", "muscheln", "auster", "austern", "tintenfisch", "mejillon", "mejillones",
            "almeja", "ostra", "pulpo", "cozza", "cozze", "vongola", "ostrica", "ostriche", "polpo", "seppia",
        ]
        }
    }

    /// Aliments qui contiennent la famille, ou en contiennent souvent (plats et préparations compris).
    var words: [String] {
        switch self {
        case .gluten: [
            "ble", "froment", "pate", "spaghetti", "penne", "tagliatelle", "fusilli", "macaroni", "lasagne",
            "ravioli", "tortellini", "gnocchi", "nouille", "vermicelle", "pain", "baguette", "brioche", "croissant",
            "biscotte", "cracker", "biscuit", "gateau", "cake", "crepe", "gaufre", "pizza", "quiche", "tarte",
            "feuillete", "semoule", "boulgour", "couscous", "farine", "seigle", "orge", "epeautre", "avoine",
            "kamut", "triticale", "tortilla", "wrap", "chapelure", "pane", "panure", "panko", "seitan",
            "sauce soja", "muesli", "granola", "cereale", "malt", "biere", "naan", "pita", "bagel", "burger",
            "sandwich", "croute", "croquette", "nugget", "beignet", "blini", "madeleine", "financier", "cookie",
            "muffin", "pancake", "porridge", "bechamel", "roux", "fregola", "orzo", "udon", "ramen", "gyoza",
            "coquillette", "farfalle", "linguine", "rigatoni", "cannelloni", "conchiglie", "boulghour", "crouton", "surimi",
            "feuille de brick", "focaccia", "ciabatta", "fougasse", "bretzel", "viennoiserie", "speculoos", "brownie", "samoussa",
            "empanada", "cordon bleu", "spatzle", "teriyaki",
        ]
        case .crustaceans: [
            "crevette", "gamba", "gambas", "langoustine", "homard", "langouste", "crabe", "ecrevisse", "tourteau",
            "araignee de mer", "surimi", "bisque", "scampi", "krill", "fruit de mer", "cigale de mer", "bouillabaisse",
        ]
        case .eggs: [
            "oeuf", "omelette", "mayonnaise", "aioli", "meringue", "quiche", "flan", "brioche", "crepe", "gaufre",
            "clafoutis", "frittata", "bearnaise", "hollandaise", "carbonara", "tiramisu", "madeleine", "genoise",
            "cake", "gateau", "biscuit", "pain perdu", "albumine", "lysozyme", "financier", "muffin", "pancake",
            "creme brulee", "creme anglaise", "mousse au chocolat", "pate fraiche", "nouille aux oeufs",
            "blanc d'oeuf", "jaune d'oeuf", "surimi", "macaron", "ile flottante", "cannele", "far breton", "viennoiserie",
        ]
        case .fish: [
            "poisson", "thon", "saumon", "cabillaud", "colin", "lieu", "merlu", "sardine", "maquereau", "truite",
            "anchois", "hareng", "dorade", "daurade", "bar", "sole", "limande", "fletan", "eglefin", "haddock",
            "morue", "raie", "rouget", "loup", "julienne", "tilapia", "pangasius", "espadon", "perche", "brochet",
            "carpe", "surimi", "nuoc mam", "sauce poisson", "sauce de poisson", "worcestershire", "tarama",
            "caviar", "oeufs de lump", "fumet", "bonite", "sprat", "eperlan", "mulet", "saint pierre", "turbot",
            "lotte", "sandre", "omble", "merlan", "anguille", "breme", "capelan", "carangue", "carrelet", "chinchard", "congre",
            "empereur", "esturgeon", "grenadier", "grondin", "hoki", "lingue", "mahi mahi", "merou", "pilchard", "rascasse",
            "requin", "roussette", "sabre", "tacaud", "vivaneau", "aiglefin", "alose", "barracuda", "flet", "plie", "pagre",
            "pageot", "sebaste", "silure", "tanche", "thazard", "panga", "lompe", "poutargue", "brandade", "bouillabaisse",
            "anchoiade", "tapenade", "dashi",
        ]
        case .peanuts: [
            "arachide", "cacahuete", "cacahouete", "satay", "mafe", "peanut",
        ]
        case .soy: [
            "soja", "tofu", "tempeh", "edamame", "miso", "tamari", "natto", "yuba", "proteine vegetale texturee",
            "pvt", "lecithine", "teriyaki", "hoisin", "shoyu", "ponzu",
        ]
        case .milk: [
            "lait", "fromage", "yaourt", "yogourt", "yoghourt", "skyr", "beurre", "creme", "mozzarella", "emmental",
            "parmesan", "ricotta", "feta", "comte", "cheddar", "mascarpone", "petit suisse", "faisselle", "cottage",
            "gruyere", "chevre", "brebis", "roquefort", "camembert", "brie", "raclette", "reblochon", "tomme",
            "burrata", "halloumi", "kefir", "lactoserum", "whey", "caseine", "lactose", "ghee", "babeurre",
            "quark", "cancoillotte", "beaufort", "gouda", "edam", "mimolette", "bechamel", "gratin", "chantilly",
            "panna cotta", "glace", "flan", "ganache", "fondue", "pecorino", "grana padano", "manchego",
            "saint nectaire", "cantal", "boursin", "fromage blanc", "lassi", "paneer", "dulce de leche",
            "creme dessert", "tiramisu", "proteine de lait", "brioche", "croissant", "crepe", "pancake", "gaufre", "quiche",
            "madeleine", "viennoiserie", "cheesecake", "pesto", "carbonara", "gorgonzola", "munster", "maroilles", "morbier",
            "coulommiers", "bleu d'auvergne", "fourme", "provolone", "tzatziki", "raita", "labneh", "stracciatella",
        ]
        case .treeNuts: [
            "amande", "noisette", "noix", "cajou", "anacarde", "pistache", "pecan", "macadamia", "noix du bresil",
            "praline", "nougat", "frangipane", "massepain", "pate d'amande", "pesto", "gianduja", "pate a tartiner",
            "financier", "calisson", "orgeat", "pignon", "nutella", "dukkah", "fruit sec", "oleagineux", "muesli", "granola",
            "macaron", "baklava", "touron", "mendiant",
        ]
        case .celery: ["celeri", "celeri rave", "celeri branche", "bouillon", "court bouillon", "mirepoix"]
        case .mustard: [
            "moutarde", "vinaigrette", "mayonnaise", "dijonnaise", "remoulade", "sauce gribiche",
        ]
        case .sesame: [
            "sesame", "tahini", "tahin", "tahine", "houmous", "hummus", "gomasio", "halva", "zaatar", "baba ganoush",
        ]
        case .sulphites: [
            "vin", "vinaigre", "abricot sec", "raisin sec", "pruneau", "figue seche", "datte", "cornichon", "biere",
            "cidre", "sulfite", "fruit sec", "porto", "madere", "xeres",
        ]
        case .lupin: ["lupin"]
        case .molluscs: [
            "moule", "huitre", "saint jacques", "noix de saint jacques", "calamar", "calmar", "encornet", "seiche",
            "poulpe", "pieuvre", "palourde", "coque", "bulot", "bigorneau", "escargot", "praire", "couteau",
            "ormeau", "clam", "vongole", "sauce d'huitre", "fruit de mer", "coquillage", "petoncle", "chipiron", "supion",
            "amande de mer", "bouillabaisse",
        ]
        }
    }

    /// Mentions sans la famille, retirées avant la recherche (« lait de coco », « noix de muscade »).
    var allowedMentions: [String] {
        switch self {
        case .gluten: [
            "pate d'arachide", "pate de curry", "pate de sesame", "pate de tamarin", "pate d'amande",
            "pate de fruit", "pate a tartiner", "farine de riz", "farine de mais", "farine de sarrasin",
            "farine de pois chiche", "farine de coco", "farine d'amande", "farine de chataigne", "nouille de riz",
            "vermicelle de riz", "tortilla de mais", "pain de mie sans gluten", "galette de riz", "galette de sarrasin",
            "flocon de quinoa", "semoule de mais", "biscuit sans gluten", "moule a cake", "moule a tarte",
            "moule a gateau", "moule a muffin", "moule a pizza", "sucre roux", "riz roux",
        ]
        case .milk: [
            "lait de coco", "lait d'amande", "lait de soja", "lait d'avoine", "lait de riz", "lait vegetal",
            "lait de noisette", "lait de cajou", "creme de coco", "creme de soja", "creme d'avoine", "creme de riz",
            "creme de marron", "creme de cajou", "beurre de cacahuete", "beurre d'amande", "beurre de cacao",
            "beurre de cajou", "beurre de noisette", "yaourt au soja", "yaourt de soja", "yaourt au lait de coco",
            "glace a l'eau", "sucre glace", "creme de balsamique", "peanut butter",
        ]
        case .treeNuts: [
            "noix de coco", "noix de muscade", "noix de saint jacques", "noix de veau", "noix de beurre",
            "beurre noisette", "noisette de beurre", "noisette de creme", "lait de coco", "creme de coco",
            "farine de coco", "amande de mer",
        ]
        case .fish: ["au lieu de", "en julienne", "julienne de legume"]
        case .eggs: ["moule a cake", "moule a gateau", "moule a muffin"]
        case .molluscs: ["fruit a coque", "oeuf a la coque", "moule a cake", "moule a tarte", "moule a gateau", "moule a muffin", "moule a manquer", "moule a charlotte"]
        default: []
        }
    }

    /// Qualificatifs qui rendent tout le nom acceptable pour la famille (« pain sans gluten »). Jamais « sans
    /// lactose » pour le lait : le lait sans lactose garde ses protéines.
    var exemptingQualifiers: [String] {
        switch self {
        case .gluten: ["sans gluten"]
        case .soy: ["sans soja"]
        case .eggs: ["sans oeuf"]
        case .milk: ["sans lait", "sans produit laitier"]
        default: []
        }
    }

    /// Mots trop courants dans des étapes rédigées pour être lus comme un aliment (« au lieu de », « couteau »).
    static let ambiguousInProse: Set<String> = [
        "lieu", "bar", "julienne", "loup", "couteau", "coque", "perche", "raie", "sole", "colin", "vin", "pane",
        "roux", "glace", "datte", "fumet", "flan", "creme", "gratin", "moule", "pate", "croute", "cake", "tarte",
        "gateau", "biscuit", "noisette", "coque", "pain", "beignet", "croquette", "plie", "sabre", "crepe",
    ]

    /// Groupe Ciqual « lait et produits laitiers » : laitier par défaut, sauf spécialités végétales.
    static let ciqualDairyGroup = 5

    /// Premier mot de la famille trouvé dans `text`, `nil` sinon. `prose` : étapes rédigées, sans les mots
    /// ambigus.
    public func match(in text: String, prose: Bool = false) -> String? {
        var normalized = " " + TextNormalizer.words(text).joined(separator: " ") + " "
        if exemptingQualifiers.contains(where: { normalized.contains(" " + Self.key($0) + " ") }) { return nil }
        for mention in allowedMentions {
            normalized = normalized.replacingOccurrences(of: " " + Self.key(mention) + " ", with: " ")
        }
        return words.first { word in
            if prose, Self.ambiguousInProse.contains(word) { return false }
            return normalized.contains(" " + Self.key(word) + " ")
        }
    }

    /// Le nom contient une mention sans la famille (« noix de coco » pour les fruits à coque).
    func mentionsSafeForm(_ text: String) -> Bool {
        let normalized = " " + Self.key(text) + " "
        return allowedMentions.contains { normalized.contains(" " + Self.key($0) + " ") }
            || exemptingQualifiers.contains { normalized.contains(" " + Self.key($0) + " ") }
    }

    /// Forme comparable : mots normalisés (singulier, sans accents ni ponctuation).
    static func key(_ text: String) -> String {
        TextNormalizer.words(text).joined(separator: " ")
    }
}

/// Conflit trouvé entre un plat et une allergie déclarée.
public struct AllergyConflict: Sendable, Equatable {
    /// Allergie telle que saisie (« Fruits à coque »).
    public var allergy: String
    /// Ingrédient, plat ou étape en cause, forme d'origine.
    public var food: String
    /// Produit emballé qui « peut contenir des traces » de l'allergène.
    public var isTrace = false
}

/// Vérification des allergies sur un plat : nom, ingrédients, produit acheté, aliment Ciqual (nom et groupe),
/// étapes. Les allergies du foyer entier sont passées ensemble.
public enum AllergyGuard {
    public static func conflict(in meal: MealDTO, allergies: [String]) -> AllergyConflict? {
        let allergies = allergies.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !allergies.isEmpty else { return nil }
        /// `secondary` : produit acheté ou aliment Ciqual relié, ignoré quand le nom de l'ingrédient précise déjà
        /// une mention sans la famille (« noix de coco » relié au produit « Noix »).
        var texts: [(text: String, shown: String, secondary: Bool)] = [(meal.name, meal.name, false)]
        var dairyGroup: String?
        for ingredient in meal.ingredients {
            texts.append((ingredient.name, ingredient.name, false))
            if let label = PriceCatalog.shared.purchase(for: ingredient)?.product.label {
                texts.append((label, ingredient.name, true))
            }
            if let food = ingredient.foodCode.flatMap(FoodCatalog.shared.food(code:)) {
                texts.append((food.name, ingredient.name, true))
                let plant = Allergen.plantMarkers.contains { TextNormalizer.containsWords(food.name, $0) }
                if food.group == Allergen.ciqualDairyGroup, !plant, dairyGroup == nil,
                   !Allergen.milk.mentionsSafeForm(ingredient.name) { dairyGroup = ingredient.name }
            }
        }
        for allergy in allergies {
            let families = Allergen.families(for: allergy)
            if families.isEmpty {
                // Aliment hors des 14 : mot entier, dans les noms et les étapes.
                let hit = texts.first { TextNormalizer.containsWords($0.text, allergy) }?.shown
                    ?? meal.steps.first { TextNormalizer.containsWords($0, allergy) }
                if let hit { return AllergyConflict(allergy: allergy, food: hit) }
                continue
            }
            for family in Allergen.allCases where families.contains(family) {
                let hit = texts.first { entry in
                    if entry.secondary, family.mentionsSafeForm(entry.shown) { return false }
                    return family.match(in: entry.text) != nil
                }
                if let hit {
                    return AllergyConflict(allergy: allergy, food: hit.shown)
                }
                if family == .milk, let dairyGroup { return AllergyConflict(allergy: allergy, food: dairyGroup) }
                if let step = meal.steps.first(where: { family.match(in: $0, prose: true) != nil }) {
                    return AllergyConflict(allergy: allergy, food: step)
                }
            }
        }
        return nil
    }

    /// Produit emballé (Open Food Facts) : allergènes déclarés, puis traces, puis nom du produit.
    public static func conflict(
        product name: String, allergens: Set<Allergen>, traces: Set<Allergen>, allergies: [String]
    ) -> AllergyConflict? {
        for allergy in allergies {
            let families = Allergen.families(for: allergy)
            if !families.isDisjoint(with: allergens) { return AllergyConflict(allergy: allergy, food: name) }
            if !families.isDisjoint(with: traces) { return AllergyConflict(allergy: allergy, food: name, isTrace: true) }
            let named = families.isEmpty
                ? TextNormalizer.containsWords(name, allergy)
                : families.contains { $0.match(in: name) != nil }
            if named { return AllergyConflict(allergy: allergy, food: name) }
        }
        return nil
    }

    /// Allergies envoyées à l'IA, chacune suivie d'exemples d'aliments de ses familles (« Lait (fromage, beurre,
    /// crème…) ») : même clé JSON, consigne plus précise.
    public static func promptAllergies(_ allergies: [String]) -> [String] {
        allergies.map { allergy in
            let examples = Allergen.allCases.filter(Allergen.families(for: allergy).contains)
                .flatMap { $0.words.prefix(10) }
            guard !examples.isEmpty else { return allergy }
            return "\(allergy) (\(examples.joined(separator: ", ")), etc.)"
        }
    }
}
