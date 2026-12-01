import Foundation

/// Schémas JSON stricts envoyés à l'API (`text.format.json_schema`), copie de
/// contracts/ai-meal.schema.json. Strict : tout champ requis, `additionalProperties: false`.
public enum ResponseSchemas {
    public enum Kind: String, Sendable {
        case week = "WeekPlanResponse"
        case day = "DayPlanResponse"
        case meal = "MealReplacementResponse"
        /// Repas remplacé pendant la génération, sans étapes : recette rédigée ensuite (spec 027).
        case mealDraft = "MealDraftResponse"
        case recipe = "RecipeResponse"
        case foodMatch = "FoodMatchResponse"
        /// Déroulé d'une session de batch cooking (spec 025).
        case prepSession = "PrepSessionResponse"
    }

    /// Schéma prêt pour `JSONSerialization` (dictionnaire).
    public static func schema(_ kind: Kind) -> [String: Any] {
        let root: String = switch kind {
        case .week:
            """
            {"type":"object","additionalProperties":false,"required":["infeasible","prep_sessions","days"],
             "properties":{"infeasible":{"$ref":"#/$defs/infeasible"},
              "prep_sessions":{"type":"array","items":{"$ref":"#/$defs/prep_session"}},
              "days":{"type":"array","items":{"$ref":"#/$defs/day"}}}}
            """
        case .day:
            """
            {"type":"object","additionalProperties":false,"required":["infeasible","day"],
             "properties":{"infeasible":{"$ref":"#/$defs/infeasible"},"day":{"$ref":"#/$defs/day"}}}
            """
        case .meal:
            """
            {"type":"object","additionalProperties":false,"required":["infeasible","meal"],
             "properties":{"infeasible":{"$ref":"#/$defs/infeasible"},"meal":{"$ref":"#/$defs/meal"}}}
            """
        case .mealDraft:
            """
            {"type":"object","additionalProperties":false,"required":["infeasible","meal"],
             "properties":{"infeasible":{"$ref":"#/$defs/infeasible"},"meal":{"$ref":"#/$defs/meal_draft"}}}
            """
        case .recipe:
            """
            {"type":"object","additionalProperties":false,"required":["steps"],
             "properties":{"steps":{"type":"array","items":{"type":"string"}}}}
            """
        case .prepSession:
            """
            {"type":"object","additionalProperties":false,"required":["duration_minutes","steps","meals"],
             "properties":{"duration_minutes":{"type":"integer"},"steps":{"type":"array","items":{"type":"string"}},
              "meals":{"type":"array","items":{"type":"object","additionalProperties":false,"required":["index","steps"],
               "properties":{"index":{"type":"integer"},"steps":{"type":"array","items":{"type":"string"}}}}}}}
            """
        case .foodMatch:
            """
            {"type":"object","additionalProperties":false,"required":["matches"],
             "properties":{"matches":{"type":"array","items":{"type":"object","additionalProperties":false,
              "required":["index","code"],"properties":{"index":{"type":"integer"},"code":{"type":["integer","null"]}}}}}}
            """
        }
        var object = parse(root)
        if [.week, .day, .meal, .mealDraft].contains(kind) { object["$defs"] = definitionsWithDraft() }
        return object
    }

    /// Repas de semaine et de jour en brouillon, sans étapes : recettes générées ensuite (spec 010).
    private static func definitionsWithDraft() -> [String: Any] {
        var defs = parse(definitions)
        guard var draft = defs["meal"] as? [String: Any], var properties = draft["properties"] as? [String: Any],
              let required = draft["required"] as? [String], var day = defs["day"] as? [String: Any],
              var dayProperties = day["properties"] as? [String: Any] else { return defs }
        properties["steps"] = nil
        draft["properties"] = properties
        draft["required"] = required.filter { $0 != "steps" }
        defs["meal_draft"] = draft
        dayProperties["meals"] = ["type": "array", "items": ["$ref": "#/$defs/meal_draft"]]
        day["properties"] = dayProperties
        defs["day"] = day
        return defs
    }

    private static func parse(_ json: String) -> [String: Any] {
        // Motif de l'ingrédient échappé pour le JSON (antislashs doublés).
        let text = json.replacingOccurrences(
            of: "INGREDIENT_PATTERN", with: IngredientLine.pattern.replacingOccurrences(of: "\\", with: "\\\\")
        )
        return (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
    }

    private static let definitions = """
    {
     "ingredient":{"type":"string","pattern":"INGREDIENT_PATTERN"},
     "meal":{"type":"object","additionalProperties":false,
      "required":["type","name","ingredients","steps","prep_minutes","kcal","protein_g","carbs_g","fat_g",
       "prep_session_ref","time"],
      "properties":{"type":{"type":"string","enum":["breakfast","lunch","dinner","snack"]},
       "name":{"type":"string"},
       "ingredients":{"type":"array","items":{"$ref":"#/$defs/ingredient"}},
       "steps":{"type":"array","items":{"type":"string"}},
       "prep_minutes":{"type":"integer"},"kcal":{"type":"number"},
       "protein_g":{"type":"number"},"carbs_g":{"type":"number"},"fat_g":{"type":"number"},
       "prep_session_ref":{"type":["integer","null"]},
       "time":{"type":["string","null"],"pattern":"^([01][0-9]|2[0-3]):[0-5][0-9]$"}}},
     "day":{"type":"object","additionalProperties":false,"required":["day_offset","meals"],
      "properties":{"day_offset":{"type":"integer"},"meals":{"type":"array","items":{"$ref":"#/$defs/meal"}}}},
     "prep_session":{"type":"object","additionalProperties":false,
      "required":["index","day_offset","title","duration_minutes","steps"],
      "properties":{"index":{"type":"integer"},"day_offset":{"type":"integer"},"title":{"type":"string"},
       "duration_minutes":{"type":"integer"},"steps":{"type":"array","items":{"type":"string"}}}},
     "infeasible":{"type":["string","null"]}
    }
    """
}
