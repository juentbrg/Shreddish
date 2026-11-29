import Foundation
import Testing
@testable import ShreddishCore

/// Jeux de référence pour le portage Android (spec 030) : sorties du code Swift sur de nombreuses entrées,
/// écrites dans `shared/golden/` et rejouées par les tests Kotlin. Ici : le fichier doit correspondre au code.
/// `SHREDDISH_WRITE_SHARED=1 swift test --filter SharedGolden` : réécrit les fichiers.
struct SharedGoldenTests {
    static let root = SharedRulesTests.root.appending(path: "golden")

    static func check(_ name: String, _ object: Any) throws {
        var data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(0x0A)
        let file = root.appending(path: "\(name).json")
        if ProcessInfo.processInfo.environment["SHREDDISH_WRITE_SHARED"] == "1" {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try data.write(to: file)
        }
        #expect(try Data(contentsOf: file) == data, "shared/golden/\(name).json périmé : SHREDDISH_WRITE_SHARED=1 swift test --filter SharedGolden")
    }

    /// Noms Ciqual, libellés de produits et mots des règles : toutes les chaînes que la normalisation voit.
    static var normalizationInputs: [String] {
        var inputs = Set(FoodCatalog.shared.foods.map(\.name))
        inputs.formUnion(PriceCatalog.shared.productsById.values.flatMap { [$0.label, $0.id] })
        for family in Allergen.allCases {
            inputs.formUnion(family.synonyms + family.words + family.allowedMentions)
        }
        for diet in Diet.allCases { inputs.formUnion(diet.forbidden + diet.allowedMentions) }
        inputs.formUnion([
            "Œufs brouillés", "Bœuf haché 5 %", "Crème fraîche épaisse", "Pâtes — complètes", "2–3 tranches",
            "Choux-fleurs", "Ail", "Volaille", "  Beurre   d’arachides,  ", "Straße", "Ñoquis", "Çà et là", "Ærø",
            "Kiwi 🥝", "naïve", "Noël", "Häagen-Dazs", "BRIOCHÉS", "jus", "pois", "riz", "maïs", "ananas",
        ])
        return inputs.sorted()
    }

    @Test func normalization() throws {
        let cases = Self.normalizationInputs.map { input in
            [
                "input": input,
                "basic": TextNormalizer.basic(input),
                "singular": TextNormalizer.singular(input),
                "words": TextNormalizer.words(input),
                "without_dashes": TextNormalizer.withoutDashes(input),
            ] as [String: Any]
        }
        try Self.check("normalization", ["about": "TextNormalizer (Swift) : entrée → sorties attendues.", "cases": cases])
    }

    @Test func targets() throws {
        var cases: [[String: Any]] = []
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        func add(_ input: ProfileInput) throws {
            var item: [String: Any] = [
                "sex": input.sex.rawValue, "age": input.age, "height_cm": input.heightCm, "weight_kg": input.weightKg,
                "activity": input.activity.rawValue, "goal": input.goal.rawValue,
                "tdee_adjustment_kcal": input.tdeeAdjustmentKcal,
            ]
            if let v = input.proteinPerKg { item["protein_per_kg"] = v }
            if let v = input.fatPerKg { item["fat_per_kg"] = v }
            if let v = input.calorieAdjustment { item["calorie_adjustment"] = v }
            if let v = input.dailyActivity { item["daily_activity"] = v.rawValue }
            if let t = input.training {
                item["training"] = ["sessions_per_week": t.sessionsPerWeek, "minutes_per_session": t.minutesPerSession,
                                    "intensity": t.intensity.rawValue]
            }
            do {
                let targets = try NutritionCalculator.targets(for: input)
                item["targets"] = try JSONSerialization.jsonObject(with: encoder.encode(targets))
            } catch {
                item["error"] = String(describing: error)
            }
            cases.append(item)
        }
        for sex in Sex.allCases {
            for age in [17, 18, 30, 55, 90, 91] {
                for height in [119.0, 150, 175.5, 200, 231] {
                    for weight in [34.0, 42, 70.3, 120, 251] {
                        for activity in ActivityLevel.allCases {
                            for goal in Goal.allCases {
                                try add(ProfileInput(sex: sex, age: age, heightCm: height, weightKg: weight, activity: activity, goal: goal))
                            }
                        }
                    }
                }
            }
        }
        // Réglages manuels, activité détaillée, entraînement, calibration, valeurs hors bornes.
        for protein in [nil, 1.2, 2.4, 3.1] as [Double?] {
            for fat in [nil, 0.6, 1.0, 1.6] as [Double?] {
                for adjustment in [nil, -0.30, -0.15, 0.2, 0.25] as [Double?] {
                    try add(ProfileInput(sex: .female, age: 28, heightCm: 163, weightKg: 58, activity: .light, goal: .cut,
                                         proteinPerKg: protein, fatPerKg: fat, calorieAdjustment: adjustment))
                }
            }
        }
        for daily in DailyActivity.allCases {
            for training in [nil, TrainingLoad(sessionsPerWeek: 0, minutesPerSession: 15, intensity: .light),
                             TrainingLoad(sessionsPerWeek: 4, minutesPerSession: 75, intensity: .intense),
                             TrainingLoad(sessionsPerWeek: 15, minutesPerSession: 60, intensity: .moderate)] {
                for calibration in [0.0, -250, 700, -900] {
                    try add(ProfileInput(sex: .male, age: 35, heightCm: 180, weightKg: 82, activity: .moderate, goal: .bulk,
                                         dailyActivity: daily, training: training, tdeeAdjustmentKcal: calibration))
                }
            }
        }
        // Très petit gabarit : plancher, lipides abaissés, glucides à zéro.
        try add(ProfileInput(sex: .female, age: 70, heightCm: 145, weightKg: 120, activity: .sedentary, goal: .cut, proteinPerKg: 3.0, fatPerKg: 1.5))
        try add(ProfileInput(sex: .female, age: 60, heightCm: 150, weightKg: 40, activity: .sedentary, goal: .cut))
        try Self.check("targets", ["about": "NutritionCalculator.targets (Swift) : profil → cibles ou erreur.", "cases": cases])
    }
}
