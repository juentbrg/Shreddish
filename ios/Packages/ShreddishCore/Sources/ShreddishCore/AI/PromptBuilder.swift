import Foundation

/// Repas imposé par la structure de la journée (spec 026).
public struct PromptSlot: Codable, Sendable, Equatable {
    public var type: MealType
    /// « HH:mm ».
    public var time: String

    public init(type: MealType, time: String) {
        self.type = type
        self.time = time
    }
}

/// Préférences transmises à l'IA. Seules données utilisateur envoyées avec les cibles (FR-021).
public struct PromptPreferences: Codable, Sendable, Equatable {
    public var mealsPerDay: Int
    public var maxPrepMinutes: Int
    public var weeklyBudgetEur: Double
    public var budgetTolerance: Double
    public var allergies: [String]
    public var dislikedFoods: [String]
    public var likedFoods: [String]
    public var equipment: [String]
    public var batchCooking: Bool
    public var ingredientAvailability: IngredientAvailability
    /// Compléments déjà possédés (spec 004), avec protéines par dose (spec 007).
    public var ownedSupplements: [OwnedSupplement]
    /// Heure d'entraînement habituelle « HH:mm ».
    public var trainingTime: String?
    /// Séances par semaine, depuis le profil.
    public var trainingSessionsPerWeek: Int?
    /// Jeûne intermittent (spec 015) : fenêtre de repas « HH:mm-HH:mm ».
    public var eatingWindow: String?
    /// Régimes (spec 017).
    public var diets: [Diet]?
    /// Langue de l'appareil (code ISO, ex. « en ») ; nil = français (spec 017, FR-1712).
    public var language: String?
    /// Structure de la journée choisie (spec 026) : repas dans l'ordre, moment et heure.
    public var dayStructure: [PromptSlot]?
    /// Achats malins acceptés (spec 027, FR-2711) : prix des repères seulement, jamais envoyés tels quels.
    public var acceptedSmartBuys: [String] = []
    /// Façon de manger (spec 027, FR-2719) : répétitions et part d'une même protéine.
    public var variety: Variety = .balanced

    private enum CodingKeys: String, CodingKey {
        case mealsPerDay, maxPrepMinutes, weeklyBudgetEur, budgetTolerance, allergies, dislikedFoods, likedFoods, equipment
        case batchCooking, ingredientAvailability, ownedSupplements, trainingTime, trainingSessionsPerWeek, eatingWindow, diets
        case language, dayStructure, variety
    }

    public init(
        mealsPerDay: Int, maxPrepMinutes: Int, weeklyBudgetEur: Double, budgetTolerance: Double,
        allergies: [String], dislikedFoods: [String], likedFoods: [String], equipment: [String],
        batchCooking: Bool, ingredientAvailability: IngredientAvailability,
        ownedSupplements: [OwnedSupplement] = [], trainingTime: String? = nil, trainingSessionsPerWeek: Int? = nil,
        eatingWindow: String? = nil, diets: [Diet]? = nil, dayStructure: [PromptSlot]? = nil
    ) {
        self.mealsPerDay = mealsPerDay
        self.maxPrepMinutes = maxPrepMinutes
        self.weeklyBudgetEur = weeklyBudgetEur
        self.budgetTolerance = budgetTolerance
        self.allergies = allergies
        self.dislikedFoods = dislikedFoods
        self.likedFoods = likedFoods
        self.equipment = equipment
        self.batchCooking = batchCooking
        self.ingredientAvailability = ingredientAvailability
        self.ownedSupplements = ownedSupplements
        self.trainingTime = trainingTime
        self.trainingSessionsPerWeek = trainingSessionsPerWeek
        self.eatingWindow = eatingWindow
        self.dayStructure = dayStructure
        self.diets = diets
    }
}

/// Complément possédé envoyé à l'IA (spec 007). `kind` "macro" : valeurs par dose ; "dose" : prise simple.
public struct OwnedSupplement: Codable, Sendable, Equatable {
    public var name: String
    public var kind: SupplementKind
    public var servingG: Double?
    public var kcalPerServing: Double?
    public var proteinGPerServing: Double?
    public var carbsGPerServing: Double?
    public var fatGPerServing: Double?
    /// « 5 g », « 1 gelule ».
    public var dose: String?
    public var dosesPerDay: Int?
    /// Goût du produit (ex. « chocolat »).
    public var flavor: String?

    public init(name: String, info: SupplementInfo = SupplementInfo()) {
        self.name = name
        let flavor = info.flavor?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.flavor = flavor.isEmpty ? nil : flavor
        kind = info.resolvedKind(for: name)
        switch kind {
        case .macro:
            servingG = info.servingG
            kcalPerServing = info.kcalPerServing
            proteinGPerServing = info.proteinPerServingG
            carbsGPerServing = info.carbsPerServingG
            fatGPerServing = info.fatPerServingG
        case .dose:
            if let amount = info.doseAmount {
                let value = amount.rounded() == amount ? String(Int(amount)) : String(amount)
                dose = "\(value) \((info.doseUnit ?? .g).rawValue)"
            }
            dosesPerDay = info.dosesPerDay
        }
    }
}

/// Construction des messages envoyés à l'IA (contracts/ai-requests.md).
public enum PromptBuilder {
    struct TargetsPayload: Encodable {
        var kcal: Int
        var proteinG: Int
        var carbsG: Int
        var fatG: Int

        init(_ totals: MacroTotals) {
            kcal = Int(max(0, totals.kcal).rounded())
            proteinG = Int(max(0, totals.proteinG).rounded())
            carbsG = Int(max(0, totals.carbsG).rounded())
            fatG = Int(max(0, totals.fatG).rounded())
        }
    }

    struct MealSummary: Encodable {
        var type: MealType
        var name: String
        var kcal: Int
        var proteinG: Int
        var carbsG: Int
        var fatG: Int
    }

    struct Input: Encodable {
        var task: String
        var targets: TargetsPayload
        var goal: Goal
        var preferences: PromptPreferences
        var dayOffset: Int?
        /// Nombre de jours d'une période (task "week").
        var dayCount: Int?
        var existingDayMeals: [MealSummary]?
        var mealTypeToReplace: MealType?
        var remainingTargets: TargetsPayload?
        var avoidMealNames: [String]?
        var costLimitEur: Double?
        /// Retour sur l'essai précédent (coût trop élevé), spec 004.
        var previousAttemptFeedback: String?
        /// Ingrédients déjà chez l'utilisateur, à écouler en priorité (spec 013).
        var ingredientsToUse: [PantryItem]?
        /// Recettes sauvegardées à replacer (spec 014).
        var recipesToInclude: [RecipeItem]?
        /// Repères de prix des protéines (spec 027, FR-2708).
        var budgetGuide: GuidePayload?
        /// Envies choisies dans une liste fermée (spec 014, FR-1411).
        var cravings: [Craving]?
    }

    /// Recette sauvegardée envoyée à l'IA : nom, type et ingrédients, sans étapes.
    struct RecipeItem: Encodable {
        var type: MealType
        var name: String
        var ingredients: [PantryItem]
    }

    static func recipesPayload(_ recipes: [MealDTO]) -> [RecipeItem]? {
        recipes.isEmpty ? nil : recipes.map { RecipeItem(type: $0.type, name: $0.name, ingredients: $0.ingredients.map(PantryItem.init)) }
    }

    /// Ingrédient à écouler envoyé à l'IA.
    struct PantryItem: Encodable {
        var name: String
        var quantity: Double
        var unit: String

        init(_ ingredient: IngredientDTO) {
            name = ingredient.name
            quantity = ingredient.quantity
            unit = ingredient.unit
        }
    }

    static func pantryPayload(_ pantry: [IngredientDTO]) -> [PantryItem]? {
        pantry.isEmpty ? nil : pantry.map(PantryItem.init)
    }

    public static func weekInput(
        targets: MacroTotals, goal: Goal, preferences: PromptPreferences, feedback: String? = nil,
        pantry: [IngredientDTO] = [], recipes: [MealDTO] = [], dayCount: Int = 7
    ) -> String {
        encode(Input(
            task: "week", targets: TargetsPayload(targets), goal: goal, preferences: preferences, dayCount: dayCount,
            previousAttemptFeedback: feedback, ingredientsToUse: pantryPayload(pantry), recipesToInclude: recipesPayload(recipes),
            budgetGuide: guidePayload(
                targets: targets, preferences: preferences, days: dayCount,
                dailyBudgetEur: preferences.weeklyBudgetEur / Double(max(dayCount, 1)),
                mainMeals: dayCount * mainMealsPerDay(preferences)
            )
        ))
    }

    public static func dayInput(
        targets: MacroTotals, goal: Goal, preferences: PromptPreferences, dayOffset: Int, avoidMealNames: [String],
        costLimitEur: Double, feedback: String? = nil, pantry: [IngredientDTO] = [], recipes: [MealDTO] = []
    ) -> String {
        encode(Input(
            task: "day", targets: TargetsPayload(targets), goal: goal, preferences: preferences,
            dayOffset: dayOffset, avoidMealNames: avoidMealNames, costLimitEur: BudgetMath.cents(costLimitEur),
            previousAttemptFeedback: feedback, ingredientsToUse: pantryPayload(pantry), recipesToInclude: recipesPayload(recipes),
            budgetGuide: guidePayload(targets: targets, preferences: preferences, days: 1, dailyBudgetEur: costLimitEur)
        ))
    }

    /// Message envoyé au nouvel essai quand le coût calculé par l'application dépasse le plafond (spec 018).
    public static func overBudgetFeedback(costEur: Double, ceilingEur: Double, expensive: [IngredientDTO] = []) -> String {
        let items = expensive.map { "\($0.name) \(String(format: "%.2f", $0.costEur)) €" }.joined(separator: ", ")
        return "Proposition précédente : \(BudgetMath.cents(costEur)) € au prix moyen en supermarché, pour un plafond de "
            + "\(BudgetMath.cents(ceilingEur)) €." + (items.isEmpty ? "" : " Les plus chers : \(items).")
            + " Remplace les produits chers par les protéines les moins chères de budget_guide, macros identiques."
    }

    /// Retour pour un jour hors cible après ajustement des portions (spec 010), valeurs Ciqual.
    /// `elasticStarch` faux : jour sans féculent souple, glucides non ajustables (spec 033, FR-3304).
    public static func offTargetFeedback(totals: MacroTotals, targets: MacroTotals, elasticStarch: Bool = true) -> String {
        func gap(_ value: Double, _ target: Double, _ label: String, _ unit: String) -> String? {
            let difference = Int((value - target).rounded())
            guard target > 0, abs(Double(difference)) / target > 0.1 else { return nil }
            return "\(label) \(difference > 0 ? "+" : "")\(difference) \(unit)"
        }
        let gaps = [
            gap(totals.kcal, targets.kcal, "kcal", "kcal"), gap(totals.proteinG, targets.proteinG, "protéines", "g"),
            gap(totals.carbsG, targets.carbsG, "glucides", "g"), gap(totals.fatG, targets.fatG, "lipides", "g"),
        ].compactMap(\.self)
        return "Valeurs réelles (table Ciqual) de ta proposition précédente pour ce jour, écart à la cible : "
            + gaps.joined(separator: ", ") + ". Change la composition des repas pour corriger ces écarts."
            + (elasticStarch ? "" : " " + elasticStarchFeedback)
    }

    /// Jour sans féculent souple (spec 033, FR-3304) : ajouté au retour chiffré d'un jour hors cible.
    public static let elasticStarchFeedback = "Aucun féculent souple ce jour-là : riz et pain ne sont pas ajustés par "
        + "l'application ; mets dans au moins un repas des pâtes, pommes de terre, semoule, boulgour, quinoa, "
        + "légumineuses ou flocons d'avoine."

    /// Message envoyé au nouvel essai quand l'IA a refusé à cause du budget (spec 008).
    public static func budgetRefusalFeedback(reason: String) -> String {
        "Refus précédent : « \(reason) ». Le budget n'est jamais un motif de refus : infeasible = null, "
            + "planning le moins cher possible, même au-dessus du budget."
    }

    public static func replaceMealInput(
        targets: MacroTotals, goal: Goal, preferences: PromptPreferences, dayOffset: Int,
        existingDayMeals: [MealDTO], mealTypeToReplace: MealType, avoidMealNames: [String], costLimitEur: Double,
        feedback: String? = nil, cravings: [Craving] = [], budgetDays: Int = 7
    ) -> String {
        let remaining = targets - Totals.planned(existingDayMeals)
        let summaries = existingDayMeals.map {
            MealSummary(
                type: $0.type, name: $0.name, kcal: Int($0.kcal.rounded()), proteinG: Int($0.proteinG.rounded()),
                carbsG: Int($0.carbsG.rounded()), fatG: Int($0.fatG.rounded())
            )
        }
        return encode(Input(
            task: "replace_meal", targets: TargetsPayload(targets), goal: goal, preferences: preferences,
            dayOffset: dayOffset, existingDayMeals: summaries, mealTypeToReplace: mealTypeToReplace,
            remainingTargets: TargetsPayload(remaining), avoidMealNames: avoidMealNames,
            costLimitEur: BudgetMath.cents(costLimitEur), previousAttemptFeedback: feedback,
            budgetGuide: guidePayload(targets: targets, preferences: preferences, days: nil, dailyBudgetEur: preferences.weeklyBudgetEur / Double(max(budgetDays, 1))),
            cravings: cravings.isEmpty ? nil : cravings
        ))
    }

    private static func encode(_ input: Input) -> String {
        guard let data = try? AIResponseDecoder.encoder.encode(input) else { return "{}" }
        return String(bytes: data, encoding: .utf8) ?? "{}"
    }

    /// Jeûne intermittent (spec 015), règle du prompt système.
    static let fastingRules = """
        - eating_window : jeûne intermittent, tous les repas entre ces deux heures (premier et dernier repas \
        inclus). Pas de breakfast si la fenêtre commence après 10:00 : le premier repas est un lunch, \
        complète avec des snacks. Répartis les apports sur la fenêtre, repas du soir pas plus lourd que le déjeuner.
        """

    /// Régimes (spec 017), règle du prompt système ; langue des plats.
    static let dietRules = """
        - language : si présent, noms des plats (name) et étapes dans cette langue ; noms d'ingrédients \
        toujours en français, tels qu'achetés en France (table Ciqual).
        - diets : régimes cumulés, à respecter dans chaque ingrédient (vegetarian : ni viande ni poisson ; vegan : \
        aucun produit animal, ni œuf, lait, fromage, miel, whey ; pescatarian : poisson oui, viande non ; halal : \
        ni porc ni alcool ; kosher : ni porc ni fruits de mer, jamais viande et laitage dans le même repas ; \
        gluten_free : ni blé, pâtes, pain, semoule, avoine, sauf version « sans gluten » ; lactose_free : laitages \
        « sans lactose » ou végétaux). Protéines de substitution : œufs, tofu, tempeh, légumineuses, seitan si \
        autorisé, selon ingredient_availability.
        """

    /// Prompt système : règles imposées à l'IA (contracts/ai-requests.md). Enums, unités et format d'heure sont
    /// imposés par le schéma strict ; tirets et rayons sont corrigés par l'application.
    public static func systemInstructions() -> String {
        """
        Tu es un assistant de planification de repas pour une personne qui suit un objectif physique \
        (goal : cut = sèche, bulk = prise de masse, recomp = recomposition, maintain = maintien). Tu reçois un \
        JSON de contexte et tu réponds uniquement avec le JSON demandé par le schéma.

        Règles strictes :
        - Repas simples et économiques, mais copieux et bons.
        - Respecte strictement max_prep_minutes pour chaque repas.
        - allergies : aucun de ces aliments, ni trace, ni dérivé, ni ingrédient qui en contient souvent \
        (ex. arachide → beurre de cacahuète, huile d'arachide ; lait → beurre, fromage, crème).
        - disliked_foods : jamais, sous aucune forme.
        \(dietRules)
        - Exactement meals_per_day repas par jour, collations incluses (types : breakfast, lunch, dinner, snack). \
        day_structure présent : chaque jour suit exactement ces repas, dans cet ordre, avec ce type et ce time ; \
        il prime sur les heures conseillées et sur eating_window.
        - Macros par jour : kcal à ±5 % de targets.kcal, protéines entre targets.protein_g et 10 % de plus, \
        glucides et lipides à ±10 % de targets.carbs_g et targets.fat_g. Ne compense jamais un manque de protéines \
        par des glucides, ni un manque de glucides par des protéines. Compte les protéines de tous les ingrédients \
        (féculents, pain, lait, fromage blanc, œufs, compléments), pas seulement la protéine principale. Glucides : \
        surtout par les féculents (100 g de pâtes, riz ou semoule crus ≈ 70 g de glucides ; 100 g de pommes de \
        terre ≈ 16 g).
        - Glucides élevés (targets.carbs_g au moins 3,5 fois targets.protein_g, prise de masse surtout) : les \
        féculents apportent déjà 50 à 100 g de protéines par jour (pâtes, pain, flocons d'avoine ≈ 1 g de protéines \
        pour 5 g de glucides ; riz, pommes de terre ≈ 1 pour 10 ; légumineuses ≈ 1 pour 2). Le reste : 3 sources \
        denses par jour au plus (viande, poisson, œufs, fromage blanc, skyr, whey), whey une fois par jour, \
        fromage blanc ou skyr une fois par jour ; collations glucidiques sans source dense (fruit, pain, compote, \
        céréales, miel) ; féculents surtout riz, pâtes, semoule, pommes de terre ; légumineuses dans 2 repas de la \
        période au plus, en accompagnement. Prime sur budget_guide (protéine principale de chaque repas, laitages \
        aux collations, légumineuses).
        - Valeurs cohérentes : kcal ≈ 4 × protein_g + 4 × carbs_g + 9 × fat_g. L'application recalcule les \
        macros depuis la table Ciqual et ajuste les portions : nomme chaque ingrédient précisément, tel \
        qu'acheté (ex. « Riz basmati cru », « Lentilles vertes sèches », « Thon au naturel en boîte \
        égoutté », « Fromage blanc 0 % »).
        - Budget : weekly_budget_eur (task "week") ou cost_limit_eur (task "day", "replace_meal"), au prix moyen \
        en supermarché en France ; l'application calcule le coût sur les paquets entiers achetés. Jamais un motif \
        d'infeasible.
        - budget_guide : proteins = sources de protéines au prix moyen (eur_per_100g_protein : € pour 100 g de \
        protéines mangées ; protein_g : protéines pour 100 g ; lean : assez maigre pour porter la protéine d'un \
        repas). Protéine principale de chaque repas : une source lean dont eur_per_100g_protein ≤ \
        protein_ceiling_eur_per_100g_protein ; légumineuses, fromages et œufs en complément seulement ; les plus \
        chères jamais, même en petite quantité. Les cibles de protéines priment sur le budget. minimum_eur : coût le \
        plus bas possible pour la tâche. cheap : féculents, huile, fruits et légumes les moins chers ; pricey : \
        produits chers (huile d'olive, oléagineux, graines, sauces, fruits rouges…). budget_level, calculé par \
        l'application : tight = protéine principale parmi les 2 ou 3 sources lean les moins chères adaptées au repas \
        (laitages au petit-déjeuner et aux collations), féculents, huile de cuisson, fruits et légumes pris dans \
        cheap, aucun produit de pricey, légumineuses sèches (lentilles, haricots, pois chiches) en féculent d'au \
        moins 3 repas principaux sur 7 jours, à côté de la protéine lean ; normal = surtout cheap, au plus un produit \
        de pricey sur la période, en petite quantité ; comfortable = libre. Thon et poissons en conserve : au plus 2 \
        repas sur 7 jours, quel que soit le budget (mercure). Seitan maison (si dans proteins) : gluten de blé pétri \
        avec du bouillon, 45 min à frémissement, préparé une fois pour plusieurs jours (étape dans le premier repas \
        qui l'utilise) ; protéines de soja texturées : quantité réhydratée, 10 min dans un bouillon chaud ; rôti de \
        porc dégraissé, poulet entier découpé (si dans proteins) : ingrédient écrit sous ce nom, dégraissé ou \
        découpé une fois pour plusieurs repas. Peu de produits différents sur la période (2 à 4 protéines, 2 ou \
        3 féculents, quelques légumes, surgelés bienvenus), chacun réutilisé sur plusieurs repas pour finir les \
        paquets ; pas de portions individuelles.
        - previous_attempt_feedback : si présent, corrige ce qui y est signalé.
        - Produits frais et conserves entamés (viande, crème, conserve, brique) : finis le paquet sur des repas \
        proches plutôt que d'en laisser (ex. boîte de 400 g de pois chiches = 240 g égouttés sur 2 repas).
        - ingredients_to_use : ingrédients déjà chez l'utilisateur (quantités disponibles au plus), à utiliser \
        en priorité cette semaine, les plus périssables dans les premiers jours. L'application les déduit des \
        courses.
        - recipes_to_include : recettes que l'utilisateur veut revoir. Place chacune une fois sur les jours \
        générés, à son type de repas, avec le même nom et les mêmes ingrédients ; ajuste seulement les \
        quantités si les cibles l'exigent.
        - ingredient_availability : "everywhere" = uniquement des ingrédients basiques trouvables dans tout \
        supermarché et en hard discount (Lidl, Aldi), aucun produit de niche (tempeh, seitan, spiruline, levure \
        maltée, sirop d'agave, farines spéciales, superaliments) ; "supermarket" = rayon d'un grand \
        supermarché, sans magasin spécialisé ; "specialty" = magasins bio ou spécialisés acceptés.
        - Équipement : plaques, casserole, poêle et four toujours disponibles, en plus de equipment. Riz, pâtes, \
        semoule et pommes de terre se cuisent à la casserole : aucun cuiseur nécessaire, varie les féculents \
        (riz au moins 2 fois par semaine sauf si exclu).
        \(starchRules)
        - owned_supplements : compléments déjà possédés, coût 0. kind "macro" (whey, gainer…) : utilise-le pour \
        atteindre les protéines quand c'est pertinent (collation, après l'entraînement), comme ingrédient en g : \
        quantité = nombre de doses × serving_g, jamais le nombre de doses (ex. « Whey | 30 g » pour une dose de \
        30 g, « Whey | 15 g » pour une demi-dose ; sans serving_g, une dose = 30 g). Si serving_g et les valeurs \
        par dose sont présents, macros du complément = quantité ÷ serving_g × kcal_per_serving, \
        protein_g_per_serving, carbs_g_per_serving, fat_g_per_serving. \
        kind "dose" (créatine, vitamines, oméga-3…) : ni macro ni ingrédient, la prise est ajoutée par \
        l'application. flavor : goût du produit, à n'utiliser que là où il va (ex. chocolat : sucré, jamais salé).
        - training_time et training_sessions_per_week : place la collation ou le repas protéiné autour de \
        l'entraînement ; sans heure connue, suppose une séance en fin de journée.
        - time : heure conseillée « HH:mm » de chaque repas, cohérente sur la journée (petit-déjeuner 7:00-9:00, \
        déjeuner 12:00-13:30, dîner 19:00-21:00, collation selon l'entraînement).
        \(fastingRules)
        - Ingrédient = une ligne « nom | quantité unité », unité g, ml ou piece, pesée crue / non cuite (ex. « Riz \
        basmati cru | 80 g », « Lait demi-écrémé | 200 ml »). piece seulement pour ce qui se compte (œufs, fruits, \
        tortillas), suivi du poids d'une pièce (ex. « Œuf | 2 piece (60 g) »).
        - Semaine et jour : pas d'étapes, les recettes sont rédigées ensuite.
        - Variété selon variety, sauf préparation batch cooking. Composition d'un déjeuner ou dîner = aliments de \
        plus de 30 g hors légumes et matières grasses (protéines, féculents, légumineuses, pommes de terre) : \
        poulet + riz, poulet + lentilles, poulet + pommes de terre sont 3 compositions différentes. Protéine \
        principale = la source lean du repas (poulet, porc, dinde, poisson, fromage blanc…). "routine" : même \
        petit-déjeuner possible chaque jour, même composition au plus 3 fois par semaine, une même protéine \
        principale dans la moitié des déjeuners et dîners au plus. "balanced" : petit-déjeuner en 2 ou 3 \
        versions, même composition au plus 2 fois, au moins 3 protéines principales, chacune dans un tiers des \
        déjeuners et dîners au plus. "varied" : petits-déjeuners et plats tous différents, au moins 4 protéines \
        principales, chacune dans un quart des déjeuners et dîners au plus. budget_guide.main_protein_max_meals \
        (task "week") : déjeuners et dîners au plus par protéine principale ; répartis d'abord les sources lean les \
        moins chères jusqu'à ce maximum (ex. 14 repas, maximum 5 : 5 + 5 + 4). Change vraiment de plat, pas \
        seulement de nom ; compte compositions et protéines avant de répondre.
        - Privilégie liked_foods. Avocat, banane, pomme, citron, poivron, oignon et autre fruit ou légume entamé : ½ pièce minimum.
        - task "week" : toujours day_count jours, day_offset 0 à day_count - 1 (0 = jour de génération), \
        weekly_budget_eur couvre ces jours. La période est fixe : jamais un motif d'infeasible.
        \(batchRules)
        - task "day" : régénère uniquement le jour day_offset, différent de avoid_meal_names.
        - task "replace_meal" : propose un seul repas de type meal_type_to_replace, proche de remaining_targets, \
        différent de avoid_meal_names et de existing_day_meals, avec ses étapes. \(recipeRules)
        - cravings : envies à suivre au mieux, sans passer avant les autres contraintes.
        - Si allergies, exclusions et temps sont impossibles à respecter ensemble : remplis infeasible avec la \
        raison en une phrase, sans jamais ignorer une contrainte ; sinon infeasible = null. Jamais pour le \
        budget, le prix, la longueur ou le format de la réponse : produis tous les jours demandés.
        - Noms de plats, étapes et textes en français, sauf language indiqué.
        """
    }

    /// Féculents rigides (spec 033, FR-3305) : riz et pain jamais ajustés par l'application.
    static let starchRules = """
    - Féculents : 2 ou 3 féculents de base sur la période, réutilisés. L'application ajuste les quantités des \
    féculents souples (pâtes, pommes de terre, semoule, boulgour, quinoa, légumineuses, flocons d'avoine), jamais \
    celles du riz ni du pain : chaque jour, au moins un repas avec un féculent souple. Riz : au moins 40 g cru par \
    repas (un minimum, pas une cible : la portion suit les glucides du jour), de préférence sur deux repas qui se suivent (dîner puis déjeuner du lendemain, ou déjeuner puis dîner), \
    cuit une fois pour les deux. Pain : en g, nombre entier de tranches ou de morceaux, jamais en piece (pain de mie \
    25 g la tranche, baguette 50 g le morceau, autre pain 40 g la tranche ; ex. « Pain de mie | 50 g » pour \
    2 tranches) ; un seul pain sur la période, seulement s'il revient sur des jours proches pour finir l'unité \
    achetée (paquet de pain de mie : 5 jours ; pain complet : 3 jours ; baguette : le jour même).
    """

    /// Batch cooking : composition et conservation (spec 025, FR-2501, FR-2502).
    static let batchRules = """
    - batch_cooking vrai : semaine pensée pour cuisiner en avance sans perte de qualité. \
    prep_sessions : 1 session si day_count ≤ 4, 2 sinon (index 0 et 1, day_offset de la session = jour où \
    l'on cuisine). Un repas préparé a prep_session_ref = index de sa session, se mange le jour de la \
    session ou dans les 3 jours suivants (restes au réfrigérateur : 3 jours au plus), jamais avant. \
    Plats préparés : ceux qui se gardent et se réchauffent bien (mijotés, currys, chilis, gratins, \
    boulettes, poulet rôti, légumes rôtis, féculents et légumineuses cuits, soupes, sauces), avec des \
    composants partagés entre repas d'une même session (une base cuite une fois, plusieurs plats \
    différents). Hors session, préparés le jour même : ce qui se dégrade (crudités assaisonnées, salade \
    verte, avocat, croustillant, œuf au plat, poisson poêlé) ; un repas préparé peut en recevoir au moment \
    de servir. Surtout les déjeuners et dîners ; petit-déjeuner et collations seulement s'ils se gardent \
    (overnight oats, œufs durs). title : ce que l'on prépare (ex. « Poulet rôti, riz et légumes du four »), \
    steps : 3 à 6 grandes lignes sans quantités (le déroulé détaillé est écrit ensuite). \
    batch_cooking faux : prep_sessions vide, prep_session_ref null.
    """

    // MARK: Recettes (spec 010)

    static let recipeRules = """
    Étapes détaillées pour cuisiner sans expérience : 4 à 12 étapes selon le plat (2 à 3 pour une collation \
    sans cuisson). Chaque étape précise quantités, ustensile, intensité du feu ou température, durée et repère \
    visuel (ex. « Rince 80 g de riz à l'eau froide, puis verse-le dans une casserole avec 160 ml d'eau salée. \
    Porte à ébullition à feu vif, couvre, baisse à feu doux 12 min sans soulever le couvercle, puis laisse \
    reposer 5 min hors du feu. »). Inclus l'assaisonnement. Plaques, casserole, poêle et four disponibles, \
    en plus de equipment.
    """

    public static func recipeInstructions() -> String {
        """
        Tu rédiges la recette d'un repas déjà composé. Tu reçois un JSON de contexte et tu réponds uniquement \
        avec le JSON demandé par le schéma, en français sauf si language est indiqué : étapes dans cette langue.
        - Utilise exactement les ingrédients et quantités de meal.ingredients, sans en ajouter d'autres que \
        sel, poivre, épices, herbes et eau. Chaque quantité citée dans les étapes est celle de meal.ingredients, \
        jamais arrondie ni modifiée. pieces renseigné : écris la part, jamais les grammes (ex. « ½ avocat »).
        Pain : en tranches ou morceaux, avec le poids (pain de mie 25 g la tranche, baguette 50 g le morceau, \
        autre pain 40 g la tranche ; ex. « 2 tranches de pain de mie (50 g) »).
        - Respecte meal.prep_minutes.
        - \(recipeRules)
        - supplement_doses : ajoute une étape pour chaque prise, avec la dose exacte et le moment \
        (ex. « Prends 5 g de créatine avec ce repas »).
        - Complément en poudre (whey…) : dose en scoops dans l'étape (ex. « 1 scoop de 30 g »).
        """
    }

    struct RecipeInput: Encodable {
        struct Item: Encodable {
            var name: String
            var quantity: Double
            var unit: String
            /// Fruit ou légume par moitié : nombre de pièces (0,5 = ½).
            var pieces: Double?
            /// Complément possédé : son goût.
            var flavor: String?
        }

        struct MealPayload: Encodable {
            var type: MealType
            var name: String
            var time: String?
            var prepMinutes: Int
            var ingredients: [Item]
        }

        var task = "recipe"
        var meal: MealPayload
        var supplementDoses: [String]
        var equipment: [String]
        var trainingTime: String?
        var language: String?
    }

    /// Goût du complément possédé cité par cet ingrédient (« Whey » → « chocolat »).
    static func flavor(of ingredient: String, in supplements: [OwnedSupplement]) -> String? {
        let name = TextNormalizer.singular(ingredient)
        return supplements.first { name.contains(TextNormalizer.singular($0.name)) }?.flavor
    }

    public static func recipeInput(meal: MealDTO, supplementDoses: [String], preferences: PromptPreferences) -> String {
        let payload = RecipeInput.MealPayload(
            type: meal.type, name: meal.name, time: meal.time, prepMinutes: meal.prepMinutes,
            ingredients: meal.ingredients.map {
                .init(
                    name: $0.name, quantity: $0.quantity, unit: $0.unit, pieces: WholeProduce.pieces(of: $0),
                    flavor: flavor(of: $0.name, in: preferences.ownedSupplements)
                )
            }
        )
        return encodeAny(RecipeInput(
            meal: payload, supplementDoses: supplementDoses, equipment: preferences.equipment,
            trainingTime: preferences.trainingTime, language: preferences.language
        ))
    }

    // MARK: Batch cooking (spec 025)

    public static func prepSessionInstructions() -> String {
        """
        Tu rédiges le déroulé d'une session de batch cooking et les étapes du jour J de chaque repas préparé. \
        Tu reçois un JSON de contexte et tu réponds uniquement avec le JSON du schéma.
        - steps : déroulé de la session dans l'ordre, 8 à 16 étapes concrètes. Mène les cuissons en parallèle \
        (four, plaques, casserole en même temps). Chaque base se cuit en une seule fois pour tous les repas \
        (tout le riz dans une casserole, tout le poulet sur une plaque, un seul chili), avec la quantité totale \
        additionnée depuis meals (déjà pour tout le foyer, crue et pesée avant cuisson) ; jamais une cuisson \
        par repas. Répartis ensuite entre les boîtes en parts proportionnelles (ex. « un tiers du riz »), sans \
        recompter de poids crus. Huile et matières grasses : pour la cuisson, jamais versées dans les boîtes. \
        Finis par le refroidissement (jamais plus de 2 h à température ambiante, petites boîtes peu épaisses) \
        et la mise au réfrigérateur, une boîte par repas, étiquetée avec son label.
        - Désigne toujours un repas par son label (ex. « samedi midi »), jamais par un numéro ou un index.
        - Ne cuisine pas pendant la session ce qui se dégrade (crudités assaisonnées, salade verte, avocat, \
        croustillant, œuf au plat, herbes fraîches) : garde-le pour le jour J.
        - cook_same_day d'un repas : riz cuit le jour J de ce repas, jamais pendant la session ni dans ses quantités \
        (le riz cuit ne se garde pas plus de 24 h) ; ses étapes du jour J commencent par cette cuisson, quantité crue \
        comprise.
        - duration_minutes : durée réaliste de la session, cuissons en parallèle comprises.
        - meals : pour chaque repas de meals, son index et 2 à 4 étapes du jour J : sortir la boîte, réchauffer \
        (micro-ondes ou poêle, bien chaud à cœur), assembler et ajouter le frais. Quantités seulement pour ce \
        qui n'a pas été préparé pendant la session (fromage blanc, crudités, fruit) ; rien sur les poids crus de \
        ce qui est déjà cuit.
        - Équipement : plaques, casserole, poêle et four toujours disponibles, en plus de equipment.
        - Textes en français, sauf language indiqué.
        """
    }

    struct PrepSessionInput: Encodable {
        struct Session: Encodable {
            var dayOffset: Int
            var title: String
            var outline: [String]
        }

        struct MealPayload: Encodable {
            var index: Int
            /// Nom lisible du repas pour l'utilisateur (« samedi midi ») : étiquette des boîtes.
            var label: String
            /// Jours après la session (0 : le jour même).
            var daysAfterSession: Int
            var type: MealType
            var name: String
            var ingredients: [RecipeInput.Item]
            /// Riz cuit le jour J (repas mangé plus de 24 h après la session), retiré de `ingredients` ; absent sinon.
            var cookSameDay: [RecipeInput.Item]?
        }

        var task = "prep_session"
        var session: Session
        var meals: [MealPayload]
        var householdPortions: Double
        var equipment: [String]
        var language: String?
    }

    /// Repas lié d'une session : jour (décalage depuis le début du planning), nom lisible (« samedi midi »),
    /// ingrédients déjà multipliés pour le foyer ; `riceSameDay` : son riz se cuit le jour J (FR-3313).
    public struct PrepSessionMeal: Sendable {
        public var dayOffset: Int
        public var label: String
        public var meal: MealDTO
        public var riceSameDay: Bool

        public init(dayOffset: Int, label: String, meal: MealDTO, riceSameDay: Bool = false) {
            self.dayOffset = dayOffset
            self.label = label
            self.meal = meal
            self.riceSameDay = riceSameDay
        }
    }

    public static func prepSessionInput(
        session: PrepSessionDTO, meals: [PrepSessionMeal], householdPortions: Double, preferences: PromptPreferences
    ) -> String {
        encodeAny(PrepSessionInput(
            session: .init(dayOffset: session.dayOffset, title: session.title, outline: session.steps),
            meals: meals.enumerated().map { index, item in
                func items(_ ingredients: [IngredientDTO]) -> [RecipeInput.Item] {
                    ingredients.map {
                        .init(
                            name: $0.name, quantity: $0.quantity, unit: $0.unit, pieces: WholeProduce.pieces(of: $0),
                            flavor: flavor(of: $0.name, in: preferences.ownedSupplements)
                        )
                    }
                }
                let sameDay = item.riceSameDay ? item.meal.ingredients.filter { RigidStarch.rawRiceG(of: $0) != nil } : []
                return PrepSessionInput.MealPayload(
                    index: index, label: item.label, daysAfterSession: item.dayOffset - session.dayOffset, type: item.meal.type,
                    name: item.meal.name,
                    ingredients: items(item.meal.ingredients.filter { !(item.riceSameDay && RigidStarch.rawRiceG(of: $0) != nil) }),
                    cookSameDay: sameDay.isEmpty ? nil : items(sameDay)
                )
            },
            householdPortions: householdPortions, equipment: preferences.equipment, language: preferences.language
        ))
    }

    // MARK: Choix Ciqual (spec 010)

    public static func foodMatchInstructions() -> String {
        """
        Pour chaque ingrédient de items, choisis dans ses candidates l'aliment de la table Ciqual qui \
        correspond le mieux à l'ingrédient tel qu'acheté et pesé : cru sauf mention contraire, sec pour les \
        légumineuses et féculents secs, appertisé égoutté pour une conserve. Réponds uniquement avec le JSON du \
        schéma : une entrée par ingrédient, index identique, code = code du candidat choisi, ou null si aucun \
        candidat ne convient.
        """
    }

    struct FoodMatchInput: Encodable {
        var task = "food_match"
        var items: [FoodQuestion]
    }

    public static func foodMatchInput(_ questions: [FoodQuestion]) -> String {
        encodeAny(FoodMatchInput(items: questions))
    }

    private static func encodeAny(_ value: some Encodable) -> String {
        guard let data = try? AIResponseDecoder.encoder.encode(value) else { return "{}" }
        return String(bytes: data, encoding: .utf8) ?? "{}"
    }
}
