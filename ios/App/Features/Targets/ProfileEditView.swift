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

/// Fiche : genre, âge, taille, poids, activité, objectif ; nouvelle cible recalculée sous les yeux. Pesées dans l'onglet Suivi.
struct ProfileEditView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Query var profiles: [Profile]
    @State private var draft: ProfileDraft?

    var body: some View {
        if let profile = profiles.first {
            let binding = Binding(get: { draft ?? ProfileDraft(profile: profile) }, set: { draft = $0 })
            let current = binding.wrappedValue
            SubPage("Mon profil", subtitle: String(localized: "Tes cibles se recalculent à chaque changement."), palette: Theme.action, spacing: 28) {
                section("Toi") {
                    BodyCard(
                        sex: binding.sex, birthDate: binding.birthDate, height: binding.height, weight: binding.weight,
                        errors: current.fieldErrors(clock: model.clock)
                    )
                }
                section("Objectif") { GoalPicker(goal: binding.goal) }
                section("Au quotidien, hors sport") { DailyActivityPicker(level: binding.dailyActivity) }
                section("Entraînement") { TrainingCard(training: binding.training, weightKg: Format.parse(current.weight)) }
            }
            .scrollDismissesKeyboard(.interactively)
            .pinnedAction { saveBar(profile, draft: current) }
        }
    }

    private func section(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead(title)
            content()
        }
    }

    private func saveBar(_ profile: Profile, draft: ProfileDraft) -> some View {
        let isValid = draft.input(clock: model.clock) != nil && draft.validationMessage(clock: model.clock) == nil
        let targets = isValid ? preview(profile, draft: draft) : nil
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Nouvelle cible").font(Theme.text(.footnote)).foregroundStyle(Theme.paper.opacity(0.75))
                Text(verbatim: targets.map { Format.kcal(Double($0.targetKcal)) } ?? "—")
                    .font(Theme.display(22, .heavy, relativeTo: .title3)).foregroundStyle(Theme.paper)
                    .rollingNumber(Double(targets?.targetKcal ?? 0))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button("Enregistrer") {
                draft.apply(to: profile)
                dismiss()
            }
            .buttonStyle(.market(.primary, hugging: true))
            .fixedSize()
            .disabled(!isValid)
            .accessibilityIdentifier("saveProfile")
        }
        .padding(.leading, 22)
        .padding(8)
        .background(Theme.ink, in: Capsule())
        .floatingShadow()
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    /// Cibles du profil modifié, réglages personnels et calibration compris, sans rien enregistrer.
    private func preview(_ profile: Profile, draft: ProfileDraft) -> NutritionTargets? {
        guard let edited = draft.input(clock: model.clock) else { return nil }
        var input = profile.input(clock: model.clock)
        input.sex = edited.sex
        input.age = edited.age
        input.heightCm = edited.heightCm
        input.weightKg = edited.weightKg
        input.goal = edited.goal
        input.dailyActivity = edited.dailyActivity
        input.training = edited.training
        return try? NutritionCalculator.targets(for: input)
    }
}
