import ShreddishCore
import SwiftUI

extension Goal {
    var glyph: ArtTile.Glyph {
        switch self {
        case .cut: .food("balance")
        case .recomp: .icon("target")
        case .maintain: .icon("shield")
        case .bulk: .food("boeuf")
        }
    }

    var palette: MacroPalette {
        switch self {
        case .cut: Theme.action
        case .recomp: Theme.leaf
        case .maintain: Theme.fat
        case .bulk: Theme.budget
        }
    }

    var detail: String {
        switch self {
        case .cut: String(localized: "Perdre du gras, garder le muscle")
        case .recomp: String(localized: "Même poids, plus de muscle")
        case .maintain: String(localized: "Garder son poids et ses muscles")
        case .bulk: String(localized: "Prendre du muscle")
        }
    }
}

/// Objectifs en cartes, celui choisi cerclé.
struct GoalPicker: View {
    @Binding var goal: Goal

    var body: some View {
        VStack(spacing: 12) {
            ForEach([Goal.cut, .recomp, .maintain, .bulk], id: \.self) { option in
                let isOn = option == goal
                Button { withAnimation(Motion.snappy) { goal = option } } label: {
                    HStack(spacing: 14) {
                        Group {
                            switch option.glyph {
                            case .food(let name): FoodImage(name, size: 46)
                            case .icon(let name): Ico(name, size: 32).foregroundStyle(option.palette.ink).frame(width: 46)
                            }
                        }
                        .scaleEffect(isOn ? 1.08 : 1)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(option.label).font(Theme.display(20, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                            NoteText(option.detail)
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        CheckCircle(isOn: isOn)
                    }
                    .padding(18)
                    .background { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(isOn ? option.palette.soft : Theme.card).marketShadow() }
                    .overlay { RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(option.palette.ink, lineWidth: isOn ? 2.5 : 0) }
                }
                .buttonStyle(SpringPressStyle())
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
                .accessibilityIdentifier("goal-\(option.rawValue)")
            }
        }
        .sensoryFeedback(.selection, trigger: goal)
    }
}

/// Activité hors sport : quatre niveaux, barres qui montent.
struct DailyActivityPicker: View {
    @Binding var level: DailyActivity

    var body: some View {
        RowCard {
            ForEach(Array(DailyActivity.allCases.enumerated()), id: \.element) { index, option in
                OptionRow(title: Text(verbatim: option.label), detail: option.detail, isOn: option == level) {
                    withAnimation(Motion.snappy) { level = option }
                } leading: { bars(index + 1, isOn: option == level) }
                    .accessibilityIdentifier("activity-\(option.rawValue)")
            }
        }
        .sensoryFeedback(.selection, trigger: level)
    }

    private func bars(_ count: Int, isOn: Bool) -> some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(1...4, id: \.self) { bar in
                Capsule().fill(Theme.carbs.bar.opacity(bar <= count ? 1 : 0.22)).frame(width: 11, height: CGFloat(4 + bar * 8))
            }
        }
        .frame(width: 58, height: 38, alignment: .bottom)
        .scaleEffect(isOn ? 1.06 : 1, anchor: .bottom)
        .accessibilityHidden(true)
    }
}

/// Séances par semaine, durée moyenne, intensité (spec 002, FR-102).
struct TrainingCard: View {
    @Binding var training: TrainingLoad
    let weightKg: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 0) {
                ControlRow(title: "Séances par semaine") {
                    MarketStepper(label: "Séances par semaine", value: $training.sessionsPerWeek, range: TrainingLoad.sessionsRange) { "\($0)" }
                        .accessibilityIdentifier("sessions")
                }
                if training.sessionsPerWeek > 0 {
                    Rectangle().fill(Theme.line).frame(height: 1)
                    ControlRow(title: "Minutes par séance") {
                        MarketStepper(
                            label: "Minutes par séance", value: $training.minutesPerSession, range: TrainingLoad.minutesRange, step: 15
                        ) { "\($0)" }
                            .accessibilityIdentifier("sessionMinutes")
                    }
                }
            }
            if training.sessionsPerWeek > 0 {
                SegmentBar(
                    options: TrainingIntensity.allCases.map { .init($0, verbatim: $0.label, id: "intensity-\($0.rawValue)") },
                    selection: $training.intensity
                )
                HStack(spacing: 10) {
                    NoteText(training.intensity.detail).frame(maxWidth: .infinity, alignment: .leading)
                    if let weightKg {
                        Tag("≈ \(Format.kcal(training.kcalPerSession(weightKg: weightKg)))", icon: "flame", palette: Theme.action)
                            .accessibilityLabel("≈ \(Format.kcal(training.kcalPerSession(weightKg: weightKg))) par séance.")
                    }
                }
            }
        }
        .padding(.top, -8)
        .marketCard()
    }
}

/// Nombre à taper ou à régler par crans : « − 180 cm + ».
struct NumberStepper: View {
    let label: LocalizedStringKey
    @Binding var text: String
    let unit: String
    let step: Double
    let range: ClosedRange<Double>
    let placeholder: Double
    var id: String?

    var body: some View {
        HStack(spacing: 0) {
            button("minus", -step)
            HStack(spacing: 5) {
                TextField(Format.number(placeholder), text: $text)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.center)
                    .fixedSize()
                    .frame(minWidth: 30, alignment: .trailing)
                    .accessibilityLabel(Text(label))
                    .modifier(OptionalIdentifier(id: id))
                Text(verbatim: unit).accessibilityHidden(true)
            }
            .font(Theme.text(.body, .bold)).foregroundStyle(Theme.ink)
            button("plus", step)
        }
        .background(Theme.well, in: Capsule())
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func button(_ icon: String, _ delta: Double) -> some View {
        Button {
            let value = Format.parse(text) ?? placeholder
            text = Format.number(min(max(((value + delta) / step).rounded() * step, range.lowerBound), range.upperBound))
        } label: {
            Ico(icon, size: 18).foregroundStyle(Theme.ink).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(delta < 0 ? "Moins" : "Plus")
    }
}

/// Genre, date de naissance, taille, poids.
struct BodyCard: View {
    @Binding var sex: Sex
    @Binding var birthDate: Date
    @Binding var height: String
    @Binding var weight: String
    var errors: [ProfileValidationError] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SegmentBar(options: Sex.allCases.map { .init($0, verbatim: $0.label, id: "sex-\($0.rawValue)") }, selection: $sex)
            RowCard {
                ControlRow(title: "Date de naissance") { DatePill(label: "Date de naissance", date: $birthDate) }
                ControlRow(title: "Taille") {
                    NumberStepper(
                        label: "Taille (cm)", text: $height, unit: "cm", step: 1, range: NutritionCalculator.heightRange,
                        placeholder: sex == .male ? 180 : 165, id: "height"
                    )
                }
                ControlRow(title: "Poids") {
                    NumberStepper(
                        label: "Poids (kg)", text: $weight, unit: "kg", step: 0.5, range: NutritionCalculator.weightRange,
                        placeholder: sex == .male ? 80 : 65, id: "weight"
                    )
                }
            }
            ProfileErrors(errors: errors)
        }
    }
}

/// Champs hors limites, un par ligne.
struct ProfileErrors: View {
    let errors: [ProfileValidationError]

    var body: some View {
        ForEach(errors, id: \.message) { error in
            HStack(alignment: .top, spacing: 10) {
                Ico("alert", size: 20)
                Text(verbatim: error.message).font(Theme.text(.subheadline, .semibold)).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Theme.radishInk)
            .padding(.horizontal, 6)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("validationError")
        }
    }
}
