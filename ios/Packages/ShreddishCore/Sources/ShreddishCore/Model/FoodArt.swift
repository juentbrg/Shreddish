import Foundation

/// Dessin d'un aliment (spec 035) : nom d'un fichier de `shared/illustrations/food`, choisi d'après le nom français de
/// l'ingrédient (`words`, mots entiers, comparés au singulier et sans accent), sinon d'après son rayon. Table exportée pour Android :
/// `shared/rules/illustrations.json` (`SharedRulesTests`).
public enum FoodArt {
    /// Dessin et ses mots-clés. Le mot-clé le plus long l'emporte, puis le premier dans le nom (« pâtes au saumon » : pâtes).
    static let words: [(art: String, words: [String])] = [
        ("riz", ["riz", "risotto", "vermicelle de riz", "sushi", "maki", "paella"]),
        ("avoine", ["avoine", "flocon", "porridge", "muesli", "granola", "cereale", "musli"]),
        ("poulet", ["poulet", "volaille", "pilon", "nugget", "canard", "pintade", "caille", "coq"]),
        ("dinde", ["dinde", "escalope", "filet de poulet", "blanc de poulet", "blanc de dinde", "aiguillette", "seitan"]),
        ("brocoli", ["brocoli", "romanesco"]),
        ("oeuf", ["oeuf au plat", "oeuf poche", "omelette", "oeuf brouille", "oeuf a la coque"]),
        ("oeufs", ["oeuf", "blanc d oeuf", "jaune d oeuf"]),
        ("tomate", ["tomate"]),
        ("banane", ["banane", "banane plantain"]),
        ("patate", ["pomme de terre", "patate", "patate douce", "puree", "gnocchi", "pomme noisette", "topinambour", "manioc", "igname"]),
        ("carotte", ["carotte", "panais"]),
        ("blanc", ["fromage blanc", "yaourt", "yogourt", "petit suisse", "faisselle", "creme", "creme fraiche", "kefir", "ricotta", "cottage",
            "fromage frais", "mascarpone", "dessert vegetal", "fromage a tartiner"]),
        ("skyr", ["skyr"]),
        ("amandes", ["amande", "noisette", "pistache"]),
        ("pain", ["pain", "baguette", "tartine", "toast", "brioche", "biscotte", "bagel", "sandwich", "croque monsieur", "chapelure", "pain perdu"]),
        ("huile", ["huile", "huile d olive", "vinaigrette", "mayonnaise"]),
        ("pates", ["pate", "spaghetti", "macaroni", "tagliatelle", "penne", "nouille", "fusilli", "coquillette", "ravioli", "lasagne", "tortellini",
            "ramen", "udon", "soba", "vermicelle", "linguine", "farfalle"]),
        ("saumon", ["saumon", "truite", "saumon fume", "thon frais", "pave de thon"]),
        ("pomme", ["pomme"]),
        ("oignon", ["oignon", "echalote"]),
        ("avocat", ["avocat", "guacamole"]),
        ("epinard", ["epinard", "blette", "oseille"]),
        ("boeuf", ["boeuf", "steak", "veau", "agneau", "viande", "bifteck", "rumsteck", "bavette", "entrecote", "boulette", "boeuf hache",
            "viande hachee", "gigot", "foie", "bolognaise", "cheval", "gibier"]),
        ("lentilles", ["lentille"]),
        ("citron", ["citron", "citron vert", "lime", "jus de citron", "yuzu"]),
        ("courgette", ["courgette"]),
        ("fromage", ["fromage", "emmental", "comte", "parmesan", "gruyere", "cheddar", "gouda", "chevre", "roquefort", "camembert", "brie",
            "reblochon", "raclette", "cantal", "halloumi", "maasdam", "leerdammer", "beaufort", "fondue", "bleu", "pecorino", "manchego"]),
        ("semoule", ["semoule", "boulgour", "quinoa", "couscous", "polenta", "ble", "sarrasin", "millet", "epeautre", "taboule", "orge", "freekeh", "amarante"]),
        ("chocolat", ["chocolat", "chocolat noir", "chocolat au lait", "pepite de chocolat", "pate a tartiner", "nutella", "barre chocolatee"]),
        ("eau", ["eau"]),
        ("porc", ["porc", "cote de porc", "roti de porc", "filet mignon", "lapin", "echine"]),
        ("jambon", ["jambon", "lardon", "bacon", "rosette", "coppa", "salami", "charcuterie", "pate de campagne", "terrine", "rillette",
            "mortadelle", "viande des grisons", "bresaola", "blanc de dinde tranche"]),
        ("poisson", ["poisson", "cabillaud", "colin", "lieu", "merlu", "merlan", "dorade", "daurade", "bar", "sole", "hareng", "lotte", "surimi",
            "eglefin", "hoki", "tilapia", "panga", "raie", "rouget", "fletan", "espadon", "morue"]),
        ("conserve", ["thon", "sardine", "maquereau", "anchoi", "thon au naturel", "thon a l huile"]),
        ("crevette", ["crevette", "gamba", "langoustine", "homard", "crabe", "fruit de mer", "moule", "huitre", "calamar", "encornet", "poulpe",
            "noix de saint jacques", "saint jacques", "coquille saint jacques"]),
        ("lait", ["lait", "boisson soja", "boisson vegetale", "boisson au soja", "boisson d avoine", "boisson a l avoine", "lait d avoine",
            "lait d amande", "boisson d amande", "boisson amande", "lait de coco", "creme de coco", "lait de soja", "lait de riz", "boisson de riz",
            "creme liquide", "lait concentre", "milkshake"]),
        ("beurre", ["beurre", "margarine", "ghee", "saindoux"]),
        ("mozzarella", ["mozzarella", "burrata"]),
        ("tofu", ["tofu", "tempeh", "feta", "soja texture", "proteine de soja", "protein de soja"]),
        ("farine", ["farine", "maizena", "fecule", "levure", "bicarbonate", "farine de pois chiche", "farine d avoine", "farine de riz",
            "farine de ble", "farine de sarrasin", "gluten", "gluten de ble", "agar agar"]),
        ("sucre", ["sucre", "edulcorant", "sirop d agave", "stevia", "cassonade", "sucre glace", "sucre vanille"]),
        ("cacao", ["cacao", "chocolat en poudre", "poudre de cacao"]),
        ("tortilla", ["tortilla", "wrap", "burrito", "fajita", "taco", "galette de ble", "crepe", "galette de sarrasin", "kebab", "pain pita", "pita", "falafel", "naan"]),
        ("galette", ["galette de riz", "riz souffle", "galette de mais", "cracker", "craquotte", "pain azyme", "galette"]),
        ("poischiche", ["pois chiche", "flageolet", "haricot blanc", "lupin", "feve", "haricot coco", "pois casse"]),
        ("haricots", ["haricot rouge", "haricot noir", "chili", "chili con carne", "haricot"]),
        ("haricotvert", ["haricot vert", "haricot plat", "haricot beurre"]),
        ("petitpois", ["petit pois", "edamame", "pois gourmand", "pois mange tout", "pois"]),
        ("choufleur", ["chou fleur"]),
        ("poivron", ["poivron", "piment", "jalapeno"]),
        ("ail", ["ail", "gousse d ail"]),
        ("aubergine", ["aubergine", "moussaka", "ratatouille"]),
        ("champignon", ["champignon", "cepe", "girolle", "shiitake", "pleurote", "morille"]),
        ("salade", ["salade", "laitue", "roquette", "mache", "batavia", "endive", "mesclun", "iceberg", "cresson", "frisee", "jeune pousse"]),
        ("concombre", ["concombre", "cornichon"]),
        ("poireau", ["poireau", "fenouil", "celeri", "celeri branche", "ciboule", "oignon nouveau", "cebette", "oignon vert"]),
        ("chou", ["chou", "chou rouge", "chou blanc", "chou vert", "chou de bruxelles", "chou kale", "kale", "chou chinois", "pak choi", "choucroute", "artichaut"]),
        ("potiron", ["potiron", "courge", "butternut", "potimarron", "citrouille", "patisson"]),
        ("mais", ["mais", "pop corn", "popcorn", "mais doux"]),
        ("asperge", ["asperge"]),
        ("radis", ["radis", "betterave", "navet"]),
        ("poire", ["poire", "figue"]),
        ("orange", ["orange", "clementine", "mandarine", "pamplemousse", "satsuma"]),
        ("kiwi", ["kiwi"]),
        ("fraise", ["fraise", "framboise", "cerise", "fruit rouge", "groseille", "grenade", "litchi"]),
        ("baies", ["myrtille", "mure", "baie", "cassis", "cranberry", "airelle", "prune", "baie de goji"]),
        ("raisin", ["raisin", "raisin sec"]),
        ("mangue", ["mangue", "peche", "abricot", "nectarine", "papaye", "brugnon"]),
        ("ananas", ["ananas"]),
        ("pasteque", ["pasteque", "melon"]),
        ("dattes", ["datte", "pruneau", "abricot sec", "figue seche", "fruit sec"]),
        ("noix", ["noix", "noix de cajou", "cajou", "noix de pecan", "pecan", "cerneaux de noix", "noix du bresil", "macadamia", "melange de noix",
            "oleagineux", "noix de coco", "coco rapee"]),
        ("cacahuete", ["cacahuete", "arachide"]),
        ("graines", ["graine", "chia", "lin", "sesame", "graine de courge", "graine de tournesol", "tournesol", "pavot", "graine de lin", "pignon", "chanvre", "psyllium"]),
        ("beurrecac", ["beurre de cacahuete", "beurre d arachide", "puree d amande", "puree d arachide", "puree de sesame", "tahini", "tahin",
            "beurre d amande", "puree de cacahuete", "puree de noisette", "pate d arachide", "puree de cajou"]),
        ("confiture", ["confiture", "gelee", "marmelade"]),
        ("moutarde", ["moutarde", "curcuma"]),
        ("sauce", ["sauce", "sauce soja", "tamari", "nuoc mam", "sauce poisson", "pate de curry", "sriracha", "worcestershire", "harissa", "olive",
            "capre", "tapenade", "miso", "sauce barbecue", "teriyaki"]),
        ("vinaigre", ["vinaigre", "vinaigre balsamique", "vinaigre de cidre"]),
        ("coulis", ["coulis de tomate", "sauce tomate", "concentre de tomate", "pulpe de tomate", "passata", "ketchup", "tomate concassee",
            "tomate pelee", "puree de tomate", "tomate en conserve", "concentre tomate", "tomate conserve"]),
        ("epices", ["epice", "paprika", "curry", "cumin", "cannelle", "gingembre", "muscade", "poivre", "ras el hanout", "piment en poudre",
            "ail en poudre", "oignon en poudre", "vanille", "cardamome", "garam masala", "safran", "piment d espelette"]),
        ("sel", ["sel", "fleur de sel", "gros sel"]),
        ("bouillon", ["bouillon", "cube de bouillon", "fond de veau", "fumet"]),
        ("whey", ["whey", "proteine", "protein", "poudre proteinee", "caseine", "isolat", "proteine en poudre", "gainer", "shaker"]),
        ("cafe", ["cafe", "the", "cappuccino", "latte", "infusion", "tisane", "chocolat chaud", "matcha", "expresso", "espresso", "chicoree"]),
        ("herbes", ["herbe", "basilic", "persil", "coriandre", "thym", "menthe", "ciboulette", "aneth", "origan", "romarin", "laurier", "estragon",
            "herbe de provence", "pesto", "citronnelle"]),
        ("houmous", ["houmous", "hummus", "hoummous", "tzatziki", "caviar d aubergine", "tarama"]),
        ("compote", ["compote", "puree de fruit", "compote de pomme", "compote pomme", "gourde"]),
        ("soupe", ["soupe", "veloute", "potage", "gaspacho", "soupe miso", "pho"]),
        ("legumes", ["legume", "macedoine", "julienne", "crudite", "poelee de legume", "melange de legume", "legume surgele", "germe de soja", "algue", "wok de legume"]),
        ("frites", ["frite", "potatoe", "fish and chips"]),
        ("pizza", ["pizza", "quiche", "tarte flambee", "flammekueche", "focaccia", "calzone"]),
        ("burger", ["burger", "hamburger", "cheeseburger", "big mac", "whopper", "fast food"]),
        ("glace", ["glace", "sorbet", "cornet", "creme glacee", "magnum"]),
        ("biscuit", ["biscuit", "cookie", "barre", "barre proteinee", "barre de cereale", "speculoos", "sable", "oreo", "madeleine", "financier", "petit beurre", "gouter"]),
        ("gateau", ["gateau", "tarte", "cake", "patisserie", "muffin", "brownie", "eclair", "buche", "cheesecake", "tiramisu", "fondant",
            "mousse au chocolat", "gaufre", "pancake", "beignet", "donut", "dessert", "galette des rois", "macaron", "flan", "millefeuille"]),
        ("croissant", ["croissant", "viennoiserie", "pain au chocolat", "chocolatine", "chausson aux pommes", "pain aux raisins"]),
        ("bonbon", ["bonbon", "confiserie", "haribo", "guimauve", "chewing gum", "caramel", "nougat", "sucette", "reglisse"]),
        ("chips", ["chips", "aperitif", "tuc", "curly", "bretzel", "biscuit aperitif", "gateau aperitif", "doritos"]),
        ("vin", ["vin", "champagne", "rose", "prosecco", "cocktail", "apero", "whisky", "rhum", "vodka", "gin", "pastis", "spritz", "liqueur",
            "porto", "mojito", "alcool", "digestif", "aperol"]),
        ("biere", ["biere", "cidre", "pinte", "panache"]),
        ("soda", ["soda", "coca", "cola", "limonade", "pepsi", "ice tea", "the glace", "boisson energisante", "red bull", "monster", "fanta", "orangina", "sprite", "schweppes"]),
        ("jus", ["jus", "jus d orange", "jus de pomme", "jus de fruit", "smoothie", "nectar", "sirop", "grenadine", "kombucha"]),
        ("saucisse", ["saucisse", "merguez", "chorizo", "saucisson", "chipolata", "knacki", "hot dog", "boudin", "andouillette", "chair a saucisse"]),
        ("complement", ["creatine", "vitamine", "omega 3", "multivitamine", "magnesium", "collagene", "bcaa", "complement", "gelule", "zinc", "fer",
            "vitamine d", "pre workout", "melatonine", "spiruline", "probiotique", "electrolyte"]),
        ("bocal", ["miel", "sirop d erable", "pickle", "chutney"]),
        ("plat", ["restaurant", "resto", "plat", "repas", "plat cuisine"]),
    ]

    /// Dessins d'accompagnement : jamais en vedette dans l'assiette tant qu'un autre ingrédient existe.
    static let condiments: Set<String> = [
        "huile", "epices", "sel", "sauce", "vinaigre", "moutarde", "bouillon", "herbes", "ail", "sucre", "farine", "eau",
        "beurre", "citron", "cafe", "complement",
    ]

    static func fallback(_ aisle: Aisle?) -> String {
        switch aisle {
        case .fruitsLegumes: "legumes"
        case .viandePoisson: "poulet"
        case .cremerie: "blanc"
        case .surgeles: "congelo"
        case .boulangerie: "pain"
        case .epicerie: "bocal"
        case .autre, nil: "plat"
        }
    }

    /// Mots au singulier, sans accent, apostrophe ni trait d'union.
    static func normalized(_ text: String) -> String {
        let words = TextNormalizer.basic(text).map { $0.isLetter || $0.isNumber ? $0 : " " }
        return TextNormalizer.singular(String(words)).split(separator: " ").joined(separator: " ")
    }

    private static let table: [(key: String, art: String)] = words.flatMap { entry in
        entry.words.map { (key: " \(normalized($0)) ", art: entry.art) }
    }
    private static let memo = StringMemo<String?>()

    /// Dessin d'après le nom seul ; `nil` si aucun mot-clé ne correspond.
    public static func match(_ name: String) -> String? {
        memo.value(for: name) { name in
            let text = " " + normalized(name) + " "
            var best: (length: Int, position: Int, art: String)?
            for entry in table {
                guard let range = text.range(of: entry.key) else { continue }
                let position = text.distance(from: text.startIndex, to: range.lowerBound)
                let length = entry.key.count
                if let current = best, (current.length, -current.position) >= (length, -position) { continue }
                best = (length, position, entry.art)
            }
            return best?.art
        }
    }

    /// Dessin d'un ingrédient : son nom, sinon son rayon.
    public static func art(for name: String, aisle: Aisle? = nil) -> String {
        match(name) ?? fallback(aisle)
    }

    /// Dessins d'un repas : aliments cités dans son nom, dans l'ordre du nom, puis les autres, le plus lourd d'abord ; sans
    /// doublon ni condiment (sauf s'il n'y a rien d'autre). Sans ingrédient, d'après le nom du plat.
    public static func meal(name: String, ingredients: [IngredientDTO], limit: Int = 3) -> [String] {
        let title = normalized(name).split(separator: " ")
        let ranked = ingredients.enumerated()
            .map { index, item in
                (index: index, cited: position(of: item.name, in: title), art: art(for: item.name, aisle: item.aisle), grams: grams(item))
            }
            .sorted { ($0.cited, -$0.grams, $0.index) < ($1.cited, -$1.grams, $1.index) }
            .map(\.art)
        var result: [String] = []
        for art in ranked.filter({ !condiments.contains($0) }) + ranked where result.count < limit && !result.contains(art) {
            if condiments.contains(art), !result.isEmpty { continue }
            result.append(art)
        }
        return result.isEmpty ? [match(name) ?? "plat"] : result
    }

    /// Dessins des ingrédients cités dans une phrase (étape de recette), dans l'ordre où ils viennent.
    public static func cited(in text: String, ingredients: [IngredientDTO], limit: Int = 2) -> [String] {
        let words = normalized(text).split(separator: " ")
        let found = ingredients
            .map { (rank: position(of: $0.name, in: words), art: art(for: $0.name, aisle: $0.aisle)) }
            .filter { $0.rank < .max }
            .sorted { $0.rank < $1.rank }
        var result: [String] = []
        for (_, art) in found where result.count < limit && !result.contains(art) { result.append(art) }
        return result
    }

    /// Rang du premier mot de l'ingrédient (3 lettres au moins) cité dans le titre ; `Int.max` : pas cité.
    private static func position(of ingredient: String, in title: [Substring]) -> Int {
        let words: [Substring] = normalized(ingredient).split(separator: " ").filter { $0.count >= 3 }
        return title.firstIndex(where: words.contains) ?? .max
    }

    private static func grams(_ ingredient: IngredientDTO) -> Double {
        ingredient.unit == MeasureUnit.piece.rawValue ? ingredient.quantity * (ingredient.pieceG ?? 60) : ingredient.quantity
    }
}
