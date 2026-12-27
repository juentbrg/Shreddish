import ShreddishCore
import SwiftData
import SwiftUI

extension TargetWarning {
    var message: String {
        switch self {
        case .floorApplied: String(localized: "Cible ramenée au plancher de sécurité : descendre plus bas n'est pas conseillé.")
        case .underweightNoDeficit:
            String(localized: "IMC sous 18,5 : pas de déficit calorique, cible à l'entretien. Parles-en à un médecin avant une sèche.")
        case .fatReduced: String(localized: "Lipides abaissés (minimum 0,6 g/kg) pour garder des glucides.")
        case .carbsAtZero: String(localized: "Protéines et lipides couvrent déjà toute la cible : glucides à 0. Revois tes réglages.")
        }
    }
}

/// Fiche : genre, âge, taille, poids, activité, objectif. Pesées dans l'onglet Suivi.
struct ProfileEditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Query var profiles: [Profile]
    @State private var draft: ProfileDraft?

    var body: some View {
        Form {
            if let profile = profiles.first {
                let binding = Binding(get: { draft ?? ProfileDraft(profile: profile) }, set: { draft = $0 })
                Section {
                    PageHero(
                        symbol: "figure.strengthtraining.traditional", tint: Theme.accent, title: profile.goal.label,
                        message: String(localized: "Tes cibles se recalculent à chaque changement.")
                    )
                }
                ProfileFormView(draft: binding, clock: model.clock)
                Section {
                    // Action principale de l'écran : bouton plein (pas une ligne de liste).
                    Button("Enregistrer") {
                        binding.wrappedValue.apply(to: profile)
                        dismiss()
                    }
                    .buttonStyle(PillButtonStyle())
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                    .accessibilityIdentifier("saveProfile")
                    .disabled(
                        binding.wrappedValue.input(clock: model.clock) == nil
                            || binding.wrappedValue.validationMessage(clock: model.clock) != nil
                    )
                }
            }
        }
        .themedList()
        .navigationTitle("Modifier mon profil")
        .keyboardDoneButton()
    }
}
