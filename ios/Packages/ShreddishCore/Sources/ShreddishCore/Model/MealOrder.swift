import Foundation

/// Ordre des repas dans la journée, partagé avec Android (`shared/fixtures/meal_order.json`) : heure prévue, sinon
/// heure habituelle du moment ; rang d'origine à égalité. Sert à l'affichage, au planning envoyé à l'IA, aux
/// compléments et aux rangs de « Réduire le coût ».
public enum MealOrder {
    public static func minutes(time: String?, type: MealType) -> Int {
        SupplementPlacement.minutes(time) ?? type.typicalMinutes
    }

    public static func sorted<T>(
        _ meals: [T], time: (T) -> String?, type: (T) -> MealType, order: (T) -> Int
    ) -> [T] {
        meals.sorted {
            (minutes(time: time($0), type: type($0)), order($0)) < (minutes(time: time($1), type: type($1)), order($1))
        }
    }
}
