import ShreddishCore
import SwiftData
import SwiftUI

/// Réglage manuel des protéines, lipides et de l'ajustement calorique (FR-003).
struct MacroSettingsView: View {
    @Environment(AppModel.self) private var model
    @Query var profiles: [Profile]

    var body: some View {
        Form {
            if let profile = profiles.first {
                let budgetProtein = profile.budgetProteinPerKg(clock: model.clock)
                if let targets = profile.targets(clock: model.clock) {
                    Section {
                        PageHero(
                            symbol: "chart.pie.fill", tint: Theme.protein.ink,
                            title: String(localized: "\(Format.kcal(Double(targets.targetKcal))) par jour"),
                            message: Format.macros(
                                protein: Format.grams(Double(targets.proteinG)), carbs: Format.grams(Double(targets.carbsG)),
                                fat: Format.grams(Double(targets.fatG))
                            ) + " · " + Self.origin(profile, budgetAdjusted: budgetProtein != nil)
                        )
                    }
                }
                overrideSection(
                    title: "Protéines", unit: "g/kg",
                    value: Binding(get: { profile.proteinPerKg }, set: { profile.proteinPerKg = $0 }),
                    defaultValue: profile.goal.defaultProteinPerKg,
                    range: NutritionCalculator.proteinPerKgRange, step: 0.1,
                    format: { "\(Format.number($0)) g/kg" },
                    adjusted: budgetProtein,
                    note: proteinNote(profile, adjusted: budgetProtein)
                )
                overrideSection(
                    title: "Lipides", unit: "g/kg",
                    value: Binding(get: { profile.fatPerKg }, set: { profile.fatPerKg = $0 }),
                    defaultValue: NutritionCalculator.defaultFatPerKg,
                    range: NutritionCalculator.fatPerKgRange, step: 0.1,
                    format: { "\(Format.number($0)) g/kg" }
                )
                overrideSection(
                    title: "Ajustement calorique", unit: "%",
                    value: Binding(get: { profile.calorieAdjustment }, set: { profile.calorieAdjustment = $0 }),
                    defaultValue: profile.goal.defaultCalorieAdjustment,
                    range: NutritionCalculator.calorieAdjustmentRange, step: 0.01,
                    format: { Format.percent($0, signed: true) }
                )
                if let targets = profile.targets(clock: model.clock) {
                    ThemedSection("Résultat") {
                        LabeledContent("Cible", value: Format.kcal(Double(targets.targetKcal)))
                        MacroLine(macros: targets.macros)
                    }
                }
            }
        }
        .themedList()
        .navigationTitle("Macros")
    }

    /// D'où viennent les valeurs affichées : jamais « par défaut » quand le budget ou un réglage les a changées.
    private static func origin(_ profile: Profile, budgetAdjusted: Bool) -> String {
        if profile.proteinPerKg != nil || profile.fatPerKg != nil || profile.calorieAdjustment != nil {
            return String(localized: "avec tes réglages, modifiables ci-dessous.")
        }
        if budgetAdjusted {
            return String(localized: "calculées pour ton objectif, protéines ajustées à ton budget.")
        }
        return String(localized: "valeurs par défaut calculées pour ton objectif, à personnaliser si besoin.")
    }

    /// Protéines (FR-2717) : sèche sous 1,6 g/kg, réduites par le budget, ou réglage manuel au-dessus du budget.
    private func proteinNote(_ profile: Profile, adjusted: Double?) -> LocalizedStringKey? {
        if BudgetProtein.risksMuscleLoss(goal: profile.goal, manualPerKg: profile.proteinPerKg) {
            return """
            Attention, perte musculaire : en sèche, sous 1,6 g/kg, le corps puise davantage dans les muscles. \
            Remonte à 1,6 g/kg au moins pour les préserver.
            """
        }
        if adjusted != nil {
            return """
            Réduites pour tenir ton budget, jamais sous 1,6 g/kg : au-delà, le bénéfice sur les muscles devient faible. \
            Personnalise pour garder ta valeur ; le panier coûtera alors plus cher.
            """
        }
        if profile.manualProteinExceedsBudget(clock: model.clock) {
            return """
            Avec ce réglage, ton budget ne suffit pas : le panier coûtera plus cher et les repas ne pourront pas rester \
            bon marché.
            """
        }
        return nil
    }

    private func overrideSection(
        title: LocalizedStringKey, unit: String, value: Binding<Double?>, defaultValue: Double,
        range: ClosedRange<Double>, step: Double, format: @escaping (Double) -> String,
        adjusted: Double? = nil, note: LocalizedStringKey? = nil
    ) -> some View {
        Section {
            Toggle("Personnaliser", isOn: Binding(
                get: { value.wrappedValue != nil },
                set: { value.wrappedValue = $0 ? defaultValue : nil }
            ))
            if let current = value.wrappedValue {
                Stepper(
                    format(current),
                    value: Binding(get: { current }, set: { value.wrappedValue = ($0 / step).rounded() * step }),
                    in: range, step: step
                )
            } else if let adjusted {
                LabeledContent("Ajustées à ton budget", value: format(adjusted))
            } else {
                LabeledContent("Par défaut", value: format(defaultValue))
            }
        } header: {
            Text(title)
        } footer: {
            if let note {
                Text(note)
                    .font(Theme.text(.caption))
                    .foregroundStyle(adjusted == nil ? Theme.tomato : Theme.muted)
            }
        }
    }
}
