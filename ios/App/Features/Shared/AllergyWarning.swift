import ShreddishCore
import SwiftUI

/// Alerte allergène sur un plat (garde-fou) : jamais une promesse d'absence, seulement un conflit trouvé.
struct AllergyWarning: View {
    let conflict: AllergyConflict

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Ico("alert", size: 22).foregroundStyle(Theme.tomatoInk).padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text("Allergène possible : \(conflict.allergy)")
                    .font(Theme.text(.subheadline, .bold))
                    .foregroundStyle(Theme.ink)
                Text("Trouvé dans « \(conflict.food) ». Vérifie les ingrédients et les étiquettes avant de servir.")
                    .font(Theme.text(.footnote))
                    .foregroundStyle(Theme.tomatoInk)
                if conflict.isTrace {
                    Text("L'emballage indique « peut contenir des traces ».")
                        .font(Theme.text(.footnote))
                        .foregroundStyle(Theme.tomatoInk)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .softCard(Theme.action)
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
