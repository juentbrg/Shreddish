import Foundation
import SwiftData

/// Préférences de génération (FR-007, FR-008 ; spec 003), singleton.
@Model
public final class Preferences {
    public static let mealsPerDayRange = 2...5
    public static let maxPrepMinutesRange = 5...90
    public static let toleranceOptions = [0.0, 0.05, 0.10, 0.15, 0.20]
    public static let defaultTolerance = 0.10
    /// Modèle OpenAI par défaut (research R4), modifiable dans Préférences.
    public static let defaultAIModel = "gpt-6-luna"
    /// Anciens défauts remplacés par `defaultAIModel` au lancement (choix explicite conservé sinon).
    public static let legacyDefaultAIModels: Set<String> = ["gpt-5-mini"]

    /// Passe l'ancien modèle par défaut au nouveau. Retourne vrai si modifié.
    @discardableResult
    public func upgradeLegacyDefaultModel() -> Bool {
        guard Self.legacyDefaultAIModels.contains(aiModel) else { return false }
        aiModel = Self.defaultAIModel
        return true
    }

    /// 2-5, collations incluses. Défaut 4 (3 repas + 1 collation).
    public var mealsPerDay: Int
    /// 5-90 min. Défaut 20.
    public var maxPrepMinutes: Int
    /// Budget par jour de la v1 ; sert de défaut au budget hebdo (× 7) pour les préférences migrées.
    public var dailyBudgetEUR: Double
    /// Aliments que l'utilisateur n'aime pas (jamais proposés).
    public var excludedFoods: [String]
    public var likedFoods: [String]
    public var equipment: [String]
    /// FR-014, désactivé par défaut.
    public var batchCooking: Bool
    public var aiModel: String
    // Spec 003 (SchemaV3), optionnels pour la migration légère.
    public var weeklyBudgetEUR: Double?
    public var budgetTolerance: Double?
    public var allergies: [String]?
    public var ingredientAvailabilityRaw: String?
    /// Obsolète (spec 011, prix France sans magasin) : conservé pour la migration.
    public var storeRaw: String?
    /// Obsolète (spec 011).
    public var customStoreName: String?
    // Spec 004 (SchemaV4).
    /// Compléments possédés (whey, créatine…) : intégrés aux repas, coût 0, hors liste de courses.
    public var supplements: [String]?
    /// Heure d'entraînement habituelle, en minutes depuis minuit ; nil = non précisée.
    public var trainingTimeMinutes: Int?
    // Spec 005 (SchemaV5).
    /// Obsolète (spec 011, prix France sans ville) : conservé pour la migration.
    public var city: String?
    // Spec 007 (SchemaV6).
    /// `[clé normalisée: SupplementInfo]` encodé : protéines par dose et taille de dose.
    public var supplementInfoData: Data?
    // Spec 015 (SchemaV9).
    /// Jeûne intermittent : premier et dernier repas, en minutes depuis minuit ; nil = pas de fenêtre.
    public var eatingWindowStartMinutes: Int?
    public var eatingWindowEndMinutes: Int?
    // Spec 017 (SchemaV11).
    /// Régimes `Diet` cumulés ; nil = aucun.
    public var dietsRaw: [String]?

    public init() {
        mealsPerDay = 4
        maxPrepMinutes = 20
        dailyBudgetEUR = 8
        excludedFoods = []
        likedFoods = []
        equipment = []
        batchCooking = false
        aiModel = Self.defaultAIModel
        weeklyBudgetEUR = 60
        budgetTolerance = Self.defaultTolerance
    }

    /// Budget courses de la semaine POUR UNE PORTION (FR-201 ; 2026-12-15), tel que saisi, devise locale. Une portion :
    /// ce que mange une personne adulte du foyer. Le budget du foyer suit le nombre de portions (`budget(days:portions:)`).
    /// Valeur des anciennes versions gardée telle quelle et lue comme par portion (pas de migration).
    public var weeklyBudget: Double {
        get { weeklyBudgetEUR ?? dailyBudgetEUR * 7 }
        set { weeklyBudgetEUR = newValue }
    }

    /// Dépassement toléré, 0 à 0,20 (FR-201).
    public var tolerance: Double {
        get { budgetTolerance ?? Self.defaultTolerance }
        set { budgetTolerance = newValue }
    }

    /// Plafond hebdo d'une portion : budget saisi × (1 + tolérance), montré dans le réglage.
    public var budgetCeilingPerPortion: Double { weeklyBudget * (1 + tolerance) }

    /// Budget du foyer pour une période de 1 à 7 jours : budget saisi × portions du foyer, au prorata des jours
    /// (spec 021, FR-2101). `portions` : `Household.portions` (1 = utilisateur seul).
    public func budget(days: Int, portions: Double) -> Double {
        weeklyBudget * max(portions, 1) * Double(min(max(days, 1), 7)) / 7
    }

    /// Plafond du foyer pour une période : budget de la période × (1 + tolérance).
    public func budgetCeiling(days: Int, portions: Double) -> Double { budget(days: days, portions: portions) * (1 + tolerance) }

    public var allergyList: [String] {
        get { allergies ?? [] }
        set { allergies = newValue }
    }

    public var supplementList: [String] {
        get { supplements ?? [] }
        set { supplements = newValue }
    }

    /// Détail d'un complément (protéines par dose, dose), vide si non précisé.
    public func supplementInfo(for name: String) -> SupplementInfo {
        supplementInfoMap[TextNormalizer.singular(name)] ?? SupplementInfo()
    }

    public func setSupplementInfo(_ info: SupplementInfo, for name: String) {
        var map = supplementInfoMap
        map[TextNormalizer.singular(name)] = info.isEmpty ? nil : info
        supplementInfoData = map.isEmpty ? nil : try? JSONEncoder().encode(map)
    }

    private var supplementInfoMap: [String: SupplementInfo] {
        supplementInfoData.flatMap { try? JSONDecoder().decode([String: SupplementInfo].self, from: $0) } ?? [:]
    }

    /// Compléments possédés avec leur détail, tels qu'envoyés à l'IA.
    public var ownedSupplementDetails: [OwnedSupplement] {
        supplementList.map { name in
            OwnedSupplement(name: name, info: supplementInfo(for: name))
        }
    }

    /// « HH:mm » ou nil.
    public var trainingTimeLabel: String? {
        trainingTimeMinutes.map { String(format: "%02d:%02d", $0 / 60 % 24, $0 % 60) }
    }

    /// Fenêtre de repas, nil sans jeûne intermittent.
    public var eatingWindow: EatingWindow? {
        get {
            guard let start = eatingWindowStartMinutes, let end = eatingWindowEndMinutes else { return nil }
            return EatingWindow(startMinutes: start, endMinutes: end)
        }
        set {
            eatingWindowStartMinutes = newValue?.startMinutes
            eatingWindowEndMinutes = newValue?.endMinutes
        }
    }

    /// Structure de la journée choisie (spec 026) ; `nil` : automatique. Choisie : nombre de repas par jour aligné.
    /// Gardée dans les réglages de l'appareil (UserDefaults) : un champ de plus dans ce modèle demanderait une
    /// version de schéma figée (base de l'iPhone illisible sinon, vérifié sur une copie).
    public var dayStructure: [DaySlot]? {
        get { DayStructure.stored() }
        set {
            DayStructure.store(newValue)
            if let slots = DayStructure.stored() { mealsPerDay = slots.count }
        }
    }

    /// Façon de manger (spec 027, FR-2719), réglage de l'appareil comme la structure de la journée ; `nil` : automatique
    /// (FR-2720), variété retenue par `Profile.variety(clock:)`.
    public var varietyChoice: Variety? {
        get { Variety.choice() }
        set { Variety.store(newValue) }
    }

    public var diets: [Diet] {
        get { (dietsRaw ?? []).compactMap(Diet.init(rawValue:)) }
        set { dietsRaw = newValue.isEmpty ? nil : newValue.map(\.rawValue) }
    }

    public var availability: IngredientAvailability {
        get { ingredientAvailabilityRaw.flatMap(IngredientAvailability.init(rawValue:)) ?? .everywhere }
        set { ingredientAvailabilityRaw = newValue.rawValue }
    }

    /// Allergies du foyer entier (utilisateur et membres) : chaque plat est servi à tous.
    public var householdAllergies: [String] {
        let members = (try? modelContext?.fetch(FetchDescriptor<HouseholdMember>())) ?? []
        return Household.allergies(user: allergyList, members: members)
    }

    /// Réglages pour l'IA, budget d'une portion (devise locale) : l'IA prévoit une portion.
    public var promptPreferences: PromptPreferences {
        var preferences = PromptPreferences(
            mealsPerDay: mealsPerDay, maxPrepMinutes: maxPrepMinutes, weeklyBudgetEur: weeklyBudget,
            budgetTolerance: tolerance, allergies: AllergyGuard.promptAllergies(householdAllergies), dislikedFoods: excludedFoods, likedFoods: likedFoods,
            equipment: equipment, batchCooking: batchCooking, ingredientAvailability: availability,
            ownedSupplements: ownedSupplementDetails, trainingTime: trainingTimeLabel, eatingWindow: eatingWindow?.label,
            diets: diets.isEmpty ? nil : diets,
            dayStructure: dayStructure?.map { PromptSlot(type: $0.type, time: $0.time) }
        )
        preferences.acceptedSmartBuys = SmartBuyChoices.accepted().sorted()
        preferences.variety = varietyChoice ?? .balanced
        return preferences
    }

    /// Contraintes de validation d'une portion : budget saisi (devise locale), ramené en euros France par l'appelant.
    public func constraints(targets: MacroTotals, costLimitEur: Double? = nil) -> GenerationConstraints {
        var constraints = GenerationConstraints(
            targets: targets, mealsPerDay: mealsPerDay, maxPrepMinutes: maxPrepMinutes,
            weeklyBudgetEur: weeklyBudget, budgetTolerance: tolerance, batchCooking: batchCooking,
            allergies: householdAllergies, excludedFoods: excludedFoods, costLimitEur: costLimitEur,
            ownedSupplements: supplementList
        )
        constraints.eatingWindow = eatingWindow
        constraints.diets = diets
        constraints.dayStructure = dayStructure
        return constraints
    }
}

/// Nature d'un complément : il apporte des macros (whey, gainer) ou se prend en dose simple (créatine, vitamines).
public enum SupplementKind: String, Codable, Sendable, CaseIterable {
    case macro
    case dose

    /// Devine la nature depuis le nom ; modifiable par l'utilisateur.
    public static func infer(from name: String) -> SupplementKind {
        let key = TextNormalizer.basic(name)
        let macroWords = ["whey", "protein", "proteine", "caseine", "casein", "gainer", "barre", "isolat", "mass"]
        return macroWords.contains { key.contains($0) } ? .macro : .dose
    }
}

/// Unité d'une dose simple.
public enum SupplementUnit: String, Codable, Sendable, CaseIterable {
    case g, mg, µg, ml, gelule, comprime, sachet
}

/// Détail d'un complément possédé (spec 007).
public struct SupplementInfo: Codable, Sendable, Equatable {
    /// Nature choisie ; nil = déduite du nom.
    public var kind: SupplementKind?
    // Complément à macros, valeurs par dose.
    /// Taille d'une dose, en g (ex. 30 g, un scoop).
    public var servingG: Double?
    public var kcalPerServing: Double?
    /// Protéines par dose, en g (ex. 24 g pour une whey).
    public var proteinPerServingG: Double?
    public var carbsPerServingG: Double?
    public var fatPerServingG: Double?
    // Dose simple.
    /// Quantité par prise (ex. 5 pour 5 g de créatine).
    public var doseAmount: Double?
    public var doseUnit: SupplementUnit?
    public var dosesPerDay: Int?
    /// Goût (ex. « chocolat ») ; nil = neutre ou non précisé.
    public var flavor: String?

    public init(
        kind: SupplementKind? = nil, servingG: Double? = nil, kcalPerServing: Double? = nil,
        proteinPerServingG: Double? = nil, carbsPerServingG: Double? = nil, fatPerServingG: Double? = nil,
        doseAmount: Double? = nil, doseUnit: SupplementUnit? = nil, dosesPerDay: Int? = nil, flavor: String? = nil
    ) {
        self.kind = kind
        self.servingG = servingG
        self.kcalPerServing = kcalPerServing
        self.proteinPerServingG = proteinPerServingG
        self.carbsPerServingG = carbsPerServingG
        self.fatPerServingG = fatPerServingG
        self.doseAmount = doseAmount
        self.doseUnit = doseUnit
        self.dosesPerDay = dosesPerDay
        self.flavor = flavor
    }

    public var isEmpty: Bool { self == SupplementInfo() }

    public func resolvedKind(for name: String) -> SupplementKind { kind ?? SupplementKind.infer(from: name) }
}
