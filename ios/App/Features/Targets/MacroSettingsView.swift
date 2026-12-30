import ShreddishCore
import SwiftData
import SwiftUI

/// Réglage manuel des protéines, lipides et de l'ajustement calorique (FR-003), résultat en direct.
struct MacroSettingsView: View {
    @Environment(AppModel.self) private var model
    @Query var profiles: [Profile]

    var body: some View {
        SubPage("Macros", palette: Theme.carbs, spacing: 14) {
            if let profile = profiles.first {
                let budgetProtein = profile.budgetProteinPerKg(clock: model.clock)
                if let targets = profile.targets(clock: model.clock) {
                    TargetFigure(targets: targets).marketCard()
                    TargetWarnings(targets: targets)
                }
                MacroOverrideCard(
                    title: "Protéines", value: Binding(get: { profile.proteinPerKg }, set: { profile.proteinPerKg = $0 }),
                    defaultValue: profile.goal.defaultProteinPerKg, range: NutritionCalculator.proteinPerKgRange, step: 0.1,
                    palette: Theme.protein, format: { "\(Format.number($0)) g/kg" }, adjusted: budgetProtein,
                    note: proteinNote(profile, adjusted: budgetProtein), id: "proteinOverride"
                )
                MacroOverrideCard(
                    title: "Lipides", value: Binding(get: { profile.fatPerKg }, set: { profile.fatPerKg = $0 }),
                    defaultValue: NutritionCalculator.defaultFatPerKg, range: NutritionCalculator.fatPerKgRange, step: 0.1,
                    palette: Theme.fat, format: { "\(Format.number($0)) g/kg" }, id: "fatOverride"
                )
                MacroOverrideCard(
                    title: "Ajustement calorique", value: Binding(get: { profile.calorieAdjustment }, set: { profile.calorieAdjustment = $0 }),
                    defaultValue: profile.goal.defaultCalorieAdjustment, range: NutritionCalculator.calorieAdjustmentRange, step: 0.01,
                    palette: Theme.budget, format: { Format.percent($0, signed: true) }, id: "calorieOverride"
                )
                NoteText(Self.origin(profile, budgetAdjusted: budgetProtein != nil)).padding(.horizontal, 4)
            }
        }
        .toolbar {
            if let profile = profiles.first, Self.isPersonal(profile) {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        withAnimation(Motion.snappy) {
                            profile.proteinPerKg = nil
                            profile.fatPerKg = nil
                            profile.calorieAdjustment = nil
                        }
                    } label: { BarLabel(title: "Revenir aux valeurs calculées", icon: "refresh") }
                        .tint(Theme.ink)
                        .accessibilityIdentifier("resetMacros")
                }
            }
        }
    }

    private static func isPersonal(_ profile: Profile) -> Bool {
        profile.proteinPerKg != nil || profile.fatPerKg != nil || profile.calorieAdjustment != nil
    }

    /// D'où viennent les valeurs affichées : jamais « par défaut » quand le budget ou un réglage les a changées.
    private static func origin(_ profile: Profile, budgetAdjusted: Bool) -> String {
        if isPersonal(profile) { return String(localized: "Avec tes réglages. Chaque changement s'applique tout de suite.") }
        if budgetAdjusted { return String(localized: "Calculées pour ton objectif, protéines ajustées à ton budget.") }
        return String(localized: "Calculées pour ton objectif, à personnaliser si besoin. Chaque changement s'applique tout de suite.")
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
}

/// Valeur calculée ou personnalisée : interrupteur, puis curseur.
private struct MacroOverrideCard: View {
    let title: LocalizedStringKey
    @Binding var value: Double?
    let defaultValue: Double
    let range: ClosedRange<Double>
    let step: Double
    let palette: MacroPalette
    let format: (Double) -> String
    var adjusted: Double?
    var note: LocalizedStringKey?
    let id: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(get: { value != nil }, set: { on in withAnimation(Motion.snappy) { value = on ? defaultValue : nil } })) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) { heading.fixedSize(); Spacer(minLength: 0); figure }
                    VStack(alignment: .leading, spacing: 2) { heading; figure }
                }
            }
            .tint(Color(hex: 0x3B9157))
            .accessibilityHint("Personnaliser")
            .accessibilityIdentifier(id)
            if let current = value {
                Slider(
                    value: Binding(get: { current }, set: { value = ($0 / step).rounded() * step }), in: range
                ) { Text(title) } minimumValueLabel: { bound(range.lowerBound) } maximumValueLabel: { bound(range.upperBound) }
                    .tint(palette.bar)
                    .accessibilityValue(Text(format(current)))
                    .accessibilityIdentifier("\(id)Slider")
                    .sensoryFeedback(.selection, trigger: current)
            }
            if let note {
                Text(note).font(Theme.text(.footnote, .semibold)).foregroundStyle(adjusted == nil ? Theme.radishInk : Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .marketCard()
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(Theme.display(21, .bold, relativeTo: .title3)).tracking(-0.4).foregroundStyle(Theme.ink)
            if value == nil {
                NoteText(adjusted.map { String(localized: "Ajustées à ton budget : \(format($0))") } ?? String(localized: "Par défaut \(format(defaultValue))"))
            }
        }
    }

    @ViewBuilder private var figure: some View {
        if let value {
            Text(format(value)).font(Theme.display(21, .heavy, relativeTo: .title3)).foregroundStyle(palette.ink).monospacedDigit()
                .contentTransition(.numericText(value: value))
        }
    }

    private func bound(_ value: Double) -> some View {
        Text(format(value)).font(Theme.text(.caption)).foregroundStyle(Theme.muted)
    }
}
