import ShreddishCore
import SwiftUI

/// Alerte allergène sur un plat (garde-fou) : jamais une promesse d'absence, seulement un conflit trouvé.
struct AllergyWarning: View {
    let conflict: AllergyConflict

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("Allergène possible : \(conflict.allergy)")
                    .font(Theme.text(.subheadline, .semibold))
                Text("Trouvé dans « \(conflict.food) ». Vérifie les ingrédients et les étiquettes avant de servir.")
                    .font(Theme.text(.caption))
                    .foregroundStyle(Theme.muted)
            }
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.tomato)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("allergyWarning")
    }
}

extension AllergyGuard {
    /// Conflit d'un plat avec les allergies du foyer (préférences absentes : aucune allergie connue).
    static func conflict(in meal: MealDTO, preferences: Preferences?) -> AllergyConflict? {
        guard let preferences else { return nil }
        return conflict(in: meal, allergies: preferences.householdAllergies)
    }
}
