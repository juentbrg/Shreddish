import Foundation
import Testing
@testable import ShreddishCore

/// Règles partagées avec l'app Android (spec 030) : `shared/rules/*.json` exportés depuis le code Swift, cas de
/// `shared/fixtures/*.json` joués ici comme côté Android.
/// `SHREDDISH_WRITE_SHARED=1 swift test --filter SharedRules` : réécrit les fichiers de règles.
struct SharedRulesTests {
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "shared")

    static var allergens: [String: Any] {
        [
            "about": "Généré depuis ios/Packages/ShreddishCore/Sources/ShreddishCore/Nutrition/Allergen.swift (SharedRulesTests). Ne pas modifier à la main.",
            "version": 1,
            "normalization": "Texte comparé mot à mot après normalisation : minuscules, accents retirés, œ → oe, æ → ae, "
                + "tout caractère autre que lettre ou chiffre → espace ; mots de plus de 3 lettres : « ux » final → « u », "
                + "« s » final retiré sauf « ss ». Mentions permises retirées avant la recherche ; qualificatif présent : "
                + "nom entier accepté pour la famille.",
            "families": Allergen.allCases.map { family in
                [
                    "id": family.rawValue,
                    "synonyms": family.synonyms,
                    "words": family.words,
                    "allowed_mentions": family.allowedMentions,
                    "exempting_qualifiers": family.exemptingQualifiers,
                    "open_food_facts_tags": Allergen.openFoodFactsTags.filter { $0.value == family }.keys.sorted(),
                ] as [String: Any]
            },
            "seafood_terms": Allergen.seafoodTerms,
            "ambiguous_in_prose": Allergen.ambiguousInProse.sorted(),
            "ciqual_dairy_group": Allergen.ciqualDairyGroup,
            "ciqual_plant_markers": Allergen.plantMarkers,
        ]
    }

    static var diets: [String: Any] {
        [
            "about": "Généré depuis ios/Packages/ShreddishCore/Sources/ShreddishCore/Nutrition/Diet.swift (SharedRulesTests). Ne pas modifier à la main.",
            "version": 1,
            "diets": Diet.allCases.map { diet in
                [
                    "id": diet.rawValue,
                    "forbidden": diet.forbidden,
                    "allowed_mentions": diet.allowedMentions,
                    "exempting_qualifiers": diet.exemptingQualifiers,
                ] as [String: Any]
            },
            "kosher_meat_with_dairy": [
                "meat": Diet.pescatarian.forbidden,
                "dairy": Diet.dairy,
                "dairy_allowed_mentions": Diet.lactoseFree.allowedMentions,
                "dairy_exemptions": Diet.dairyExemptions,
            ] as [String: Any],
        ]
    }

    static var illustrations: [String: Any] {
        [
            "about": "Généré depuis ios/Packages/ShreddishCore/Sources/ShreddishCore/Model/FoodArt.swift (SharedRulesTests). Ne pas modifier à la main.",
            "version": 1,
            "arts": FoodArt.words.map { ["art": $0.art, "words": $0.words.map(FoodArt.normalized)] as [String: Any] },
            "condiments": FoodArt.condiments.sorted(),
            "aisles": Dictionary(uniqueKeysWithValues: Aisle.allCases.map { ($0.rawValue, FoodArt.fallback($0)) }),
        ]
    }

    static func data(_ object: [String: Any]) throws -> Data {
        var data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        data.append(0x0A)
        return data
    }

    @Test(arguments: ["allergens", "diets", "illustrations"])
    func rulesMatchTheSwiftCode(_ name: String) throws {
        let file = Self.root.appending(path: "rules/\(name).json")
        let rules = ["allergens": Self.allergens, "diets": Self.diets, "illustrations": Self.illustrations]
        let expected = try Self.data(#require(rules[name]))
        if ProcessInfo.processInfo.environment["SHREDDISH_WRITE_SHARED"] == "1" {
            try expected.write(to: file)
        }
        let copy = try Data(contentsOf: file)
        #expect(copy == expected, "shared/rules/\(name).json périmé : SHREDDISH_WRITE_SHARED=1 swift test --filter SharedRules")
    }

    static func fixture(_ name: String) throws -> [String: Any] {
        let data = try Data(contentsOf: root.appending(path: "fixtures/\(name).json"))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func allergyCasesPass() throws {
        let file = try Self.fixture("allergy_cases")
        for case let item as [String: Any] in try #require(file["meal_cases"] as? [Any]) {
            var dto = meal(
                name: item["dish"] as? String ?? "", ingredients: (item["ingredients"] as? [String] ?? []).map { ingredient($0, 100) }
            )
            dto.steps = item["steps"] as? [String] ?? []
            let found = AllergyGuard.conflict(in: dto, allergies: item["allergies"] as? [String] ?? [])?.food
            #expect(found == item["expected"] as? String, "\(item)")
        }
        for case let item as [String: Any] in try #require(file["catalog_cases"] as? [Any]) {
            let ingredients = (item["ingredients"] as? [[String: Any]] ?? []).map { entry in
                var value = ingredient(entry["name"] as? String ?? "", 100)
                value.foodCode = entry["food_code"] as? Int
                return value
            }
            let dto = meal(name: item["dish"] as? String ?? "", ingredients: ingredients)
            let found = AllergyGuard.conflict(in: dto, allergies: item["allergies"] as? [String] ?? [])?.food
            #expect(found == item["expected"] as? String, "\(item)")
        }
        for case let item as [String: Any] in try #require(file["family_cases"] as? [Any]) {
            let families = Allergen.families(for: item["input"] as? String ?? "").map(\.rawValue).sorted()
            #expect(families == (item["families"] as? [String] ?? []).sorted(), "\(item)")
        }
        for case let item as [String: Any] in try #require(file["product_cases"] as? [Any]) {
            let conflict = AllergyGuard.conflict(
                product: item["name"] as? String ?? "",
                allergens: Set((item["allergen_tags"] as? [String] ?? []).compactMap(Allergen.openFoodFacts(tag:))),
                traces: Set((item["trace_tags"] as? [String] ?? []).compactMap(Allergen.openFoodFacts(tag:))),
                allergies: item["allergies"] as? [String] ?? []
            )
            #expect(conflict?.food == item["expected"] as? String, "\(item)")
            #expect((conflict?.isTrace ?? false) == (item["trace"] as? Bool ?? false), "\(item)")
        }
    }

    @Test func dietCasesPass() throws {
        let file = try Self.fixture("diet_cases")
        for case let item as [String: Any] in try #require(file["cases"] as? [Any]) {
            let dto = meal(
                name: item["dish"] as? String ?? "", ingredients: (item["ingredients"] as? [String] ?? []).map { ingredient($0, 100) }
            )
            let diets = (item["diets"] as? [String] ?? []).compactMap(Diet.init(rawValue:))
            #expect(Diet.violation(in: dto, diets: diets)?.food == item["expected"] as? String, "\(item)")
        }
        for case let item as [String: Any] in try #require(file["normalization_cases"] as? [Any]) {
            #expect(TextNormalizer.words(item["input"] as? String ?? "") == item["words"] as? [String], "\(item)")
        }
    }

    /// Ordre des repas du jour, joué aussi côté Android.
    @Test func mealOrderCasesPass() throws {
        let file = try Self.fixture("meal_order")
        for case let item as [String: Any] in try #require(file["cases"] as? [Any]) {
            let meals = try #require(item["meals"] as? [[String: Any]]).map { meal in
                (time: meal["time"] as? String, type: MealType(rawValue: meal["type"] as? String ?? "") ?? .lunch,
                 order: meal["order"] as? Int ?? 0)
            }
            let sorted = MealOrder.sorted(meals, time: \.time, type: \.type, order: \.order).map(\.order)
            #expect(sorted == item["expected"] as? [Int], "\(item["label"] ?? "")")
        }
    }

    /// Jours atteignables depuis le journal (2026-12-20), joué aussi côté Android.
    @Test func journalDaysCasesPass() throws {
        let file = try Self.fixture("journal_days")
        for case let item as [String: Any] in try #require(file["cases"] as? [Any]) {
            let days = try #require(item["days"] as? [[String: Any]]).map { day in
                (id: day["id"] as? String ?? "", day: LocalDay(key: day["day"] as? Int ?? 0),
                 current: day["current"] as? Bool ?? false, created: Date(timeIntervalSince1970: day["created"] as? Double ?? 0))
            }
            let resolved = JournalWindow.days(
                days, focusDays: Set(item["focus"] as? [Int] ?? []), today: LocalDay(key: item["today"] as? Int ?? 0),
                day: \.day, isCurrent: \.current, createdAt: \.created
            )
            #expect(resolved.map(\.id) == item["expected"] as? [String], "\(item["label"] ?? "")")
        }
        for case let item as [String: Any] in try #require(file["freeCases"] as? [Any]) {
            let free = JournalWindow.freeDays(
                covered: Set(item["covered"] as? [Int] ?? []), logged: Set(item["logged"] as? [Int] ?? []),
                hasPlans: item["hasPlans"] as? Bool ?? false, today: LocalDay(key: item["today"] as? Int ?? 0)
            )
            #expect(free.map(\.key) == item["expected"] as? [Int], "\(item["label"] ?? "")")
        }
    }
}

/// Schémas JSON stricts des réponses de l'IA, partagés avec l'app Android (spec 030).
struct SharedSchemasTests {
    @Test func schemasMatchTheSwiftCode() throws {
        let kinds: [ResponseSchemas.Kind] = [.week, .day, .meal, .mealDraft, .recipe, .foodMatch, .prepSession]
        var object: [String: Any] = ["about": "Généré depuis ResponseSchemas.swift (SharedSchemasTests). Ne pas modifier à la main."]
        for kind in kinds { object[kind.rawValue] = ResponseSchemas.schema(kind) }
        let file = SharedRulesTests.root.appending(path: "ai/schemas.json")
        let expected = try SharedRulesTests.data(object)
        if ProcessInfo.processInfo.environment["SHREDDISH_WRITE_SHARED"] == "1" {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try expected.write(to: file)
        }
        #expect(try Data(contentsOf: file) == expected, "shared/ai/schemas.json périmé : SHREDDISH_WRITE_SHARED=1 swift test --filter SharedSchemas")
    }
}
