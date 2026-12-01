import Foundation

extension PromptBuilder {
    /// Retour pour un jour aux déjeuners ou dîners trop répétés (spec 010) ; `times` : répétitions tolérées.
    public static func varietyFeedback(_ signatures: [[String]], times: Int = 2) -> String {
        let combos = signatures.map { $0.joined(separator: " + ") }.joined(separator: ", ")
        return "Déjeuner ou dîner trop proche des autres jours (\(combos) déjà \(times) fois cette semaine) : "
            + "change la protéine principale ou le féculent."
    }

    /// Retour pour un déjeuner ou dîner dont la protéine principale revient trop (FR-2719).
    public static func proteinFeedback(_ protein: String, times: Int) -> String {
        "Protéine principale « \(protein) » déjà dans \(times) déjeuners et dîners cette semaine : prends une autre "
            + "source de protéines"
    }

    /// Retour d'un repas à remplacer pour la variété (FR-2719) : protéine trop présente ou composition répétée,
    /// protéines déjà au maximum à éviter, sources maigres du guide encore possibles (les moins chères, repas restants).
    public static func varietyFeedback(
        _ repeated: VarietyCheck.Repeat, days: [DayPlanDTO], variety: Variety, guide: BudgetGuide
    ) -> String {
        let counts = VarietyCheck.proteinCounts(days)
        let cap = variety.proteinCap(mainMeals: VarietyCheck.mainMeals(days))
        var text = repeated.protein.map { "\(proteinFeedback($0, times: counts[$0] ?? cap)) (maximum \(cap))." }
            ?? varietyFeedback([repeated.signature], times: variety.maxRepeats)
        let full = counts.filter { $0.value >= VarietyCheck.cap(for: $0.key, cap: cap) }.keys.sorted()
        if !full.isEmpty { text += " Déjà au maximum, à éviter : \(full.joined(separator: ", "))." }
        var seen: Set<String> = []
        let options = guide.proteins.filter { protein in
            protein.lean && protein.proteinG >= VarietyCheck.minProteinG && !protein.word.isEmpty
                && (counts[protein.word] ?? 0) < VarietyCheck.cap(for: protein.word, cap: cap) && seen.insert(protein.word).inserted
        }.prefix(3).map { "\($0.name) (encore \(VarietyCheck.cap(for: $0.word, cap: cap) - (counts[$0.word] ?? 0)))" }
        text += options.isEmpty
            ? " Complète avec œufs, laitages ou légumineuses en gardant les protéines de la cible."
            : " Prends plutôt : \(options.joined(separator: ", ")) ; garde les protéines de la cible."
        return text
    }

    /// Déjeuners et dîners par jour : ceux de la structure choisie, sinon 2.
    static func mainMealsPerDay(_ preferences: PromptPreferences) -> Int {
        guard let slots = preferences.dayStructure else { return 2 }
        return max(1, slots.filter { [.lunch, .dinner].contains($0.type) }.count)
    }

    /// Repères du budget pour la variété : sources de protéines chiffrées (mêmes que le guide envoyé).
    public static func guide(targets: MacroTotals, preferences: PromptPreferences) -> BudgetGuide {
        BudgetGuide.make(
            targets: targets, excluded: preferences.dislikedFoods, allergies: preferences.allergies, diets: preferences.diets ?? [],
            accepted: Set(preferences.acceptedSmartBuys), variety: preferences.variety
        )
    }

    /// Repas renvoyé à l'IA quand les courses de la semaine dépassent le plafond (spec 027, FR-2703) : total des
    /// courses, produits à retirer (lignes les plus chères du ticket), ingrédients déjà achetés pour la semaine.
    public static func weekOverBudgetFeedback(
        weekCostEur: Double, budgetEur: Double, mealCostEur: Double, drop: [String], weekIngredients: [String]
    ) -> String {
        let bought = weekIngredients.prefix(12).joined(separator: ", ")
        return "Courses de la semaine : \(BudgetMath.cents(weekCostEur)) € au prix moyen en supermarché (paquets entiers), "
            + "au-dessus du budget de \(BudgetMath.cents(budgetEur)) €. Ce repas coûte \(BudgetMath.cents(mealCostEur)) €."
            + (drop.isEmpty ? "" : " Sans : \(drop.joined(separator: ", ")) (lignes les plus chères des courses).")
            + " Propose un repas moins cher, même moment, macros proches, protéine principale parmi les moins chères "
            + "de budget_guide."
            + (bought.isEmpty ? "" : " Réutilise de préférence ces ingrédients déjà achetés pour la semaine : \(bought).")
    }

    /// Repères de budget envoyés à l'IA : coût minimum de la tâche, prix plafond des protéines, sources chiffrées.
    struct GuidePayload: Encodable {
        var minimumCostEur: Double?
        var budgetLevel: BudgetGuide.Level?
        var proteinCeilingEurPer100gProtein: Double
        var proteins: [GuideProtein]
        var cheap: [String]
        var pricey: [String]
        /// Semaine : déjeuners et dîners au plus par protéine principale (FR-2719).
        var mainProteinMaxMeals: Int?

        enum CodingKeys: String, CodingKey {
            case minimumCostEur = "minimum_eur"
            case budgetLevel = "budget_level"
            case proteinCeilingEurPer100gProtein = "protein_ceiling_eur_per_100g_protein"
            case proteins, cheap, pricey
            case mainProteinMaxMeals = "main_protein_max_meals"
        }
    }

    struct GuideProtein: Encodable {
        var name: String
        var eurPer100gProtein: Double
        var proteinG: Int
        var lean: Bool

        enum CodingKeys: String, CodingKey {
            case name
            case eurPer100gProtein = "eur_per_100g_protein"
            case proteinG = "protein_g"
            case lean
        }
    }

    /// Repères pour une portion : `days` jours au minimum (nil : pas de minimum), budget d'un jour pour le plafond ;
    /// `mainMeals` : déjeuners et dîners de la semaine, pour le maximum par protéine principale.
    static func guidePayload(
        targets: MacroTotals, preferences: PromptPreferences, days: Int?, dailyBudgetEur: Double, mainMeals: Int? = nil
    ) -> GuidePayload? {
        let guide = guide(targets: targets, preferences: preferences)
        guard !guide.proteins.isEmpty else { return nil }
        return GuidePayload(
            minimumCostEur: days.map { guide.minimumEur(days: $0) }, budgetLevel: guide.level(dailyBudgetEur: dailyBudgetEur),
            proteinCeilingEurPer100gProtein: guide.proteinCeiling(dailyBudgetEur: dailyBudgetEur),
            proteins: guide.proteins.map {
                GuideProtein(
                    name: $0.name, eurPer100gProtein: $0.eurPer100gProtein, proteinG: Int($0.proteinG.rounded()), lean: $0.lean
                )
            },
            cheap: guide.cheap, pricey: guide.pricey,
            mainProteinMaxMeals: mainMeals.map { preferences.variety.proteinCap(mainMeals: $0) }
        )
    }
}
