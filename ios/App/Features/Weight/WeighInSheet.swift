import ShreddishCore
import SwiftData
import SwiftUI

/// Pesée (spec 035) : règle à glisser ou poids tapé, plateau de la balance qui penche, un jour passé possible (FR-016b).
struct WeighInSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \WeightEntry.dayKey) private var entries: [WeightEntry]
    @Query private var profiles: [Profile]
    @State private var weight = 70.0
    @State private var input = ""
    /// Jour passé choisi ; nil : aujourd'hui.
    @State private var pastDay: LocalDay?
    @State private var isPickingDay = false
    @State private var saved = 0
    @FocusState private var isTyping: Bool

    private var day: LocalDay { pastDay ?? model.today }
    private var parsed: Double? {
        guard let value = Format.parse(input), NutritionCalculator.weightRange.contains(value) else { return nil }
        return value
    }

    var body: some View {
        MarketSheet("Pesée", closeLabel: "Annuler", spacing: 14) {
            Button { withAnimation(Motion.snappy) { isPickingDay.toggle() } } label: {
                ChipLabel(
                    text: Text(pastDay.map { Format.weekdayLong($0).capitalizedFirst } ?? String(localized: "Aujourd'hui")), isOn: false,
                    icon: "cal"
                )
            }
            .buttonStyle(SpringPressStyle())
            .frame(maxWidth: .infinity)
            .accessibilityHint("Choisir le jour de la pesée")
            .accessibilityIdentifier("weightDay")
            if isPickingDay { WeighInDatePicker(pastDay: $pastDay).marketCard(padding: 12) }
            scale
            WeightRuler(value: $weight, range: NutritionCalculator.weightRange) { isTyping = false }
                .frame(height: 96)
            note
        } footer: {
            Button(action: save) {
                if saved > 0 { IconText("Pesée notée", icon: "check") } else { Text("Enregistrer") }
            }
            .buttonStyle(.market(saved > 0 ? .tinted(Theme.leaf) : .primary))
            .disabled(parsed == nil)
            .accessibilityIdentifier("saveWeight")
        }
        .keyboardDoneButton()
        .sensoryFeedback(.success, trigger: saved)
        .onAppear {
            weight = entries.last?.weightKg ?? profiles.first?.weightKg ?? 70
            input = Format.number(weight)
        }
        .onChange(of: weight) { _, new in if !isTyping { input = Format.number(new) } }
        .onChange(of: input) { if isTyping, let parsed { weight = parsed } }
        .onChange(of: pastDay) {
            if let known = entries.first(where: { $0.dayKey == day.key }) { weight = known.weightKg }
            withAnimation(Motion.snappy) { isPickingDay = false }
        }
    }

    private var previous: WeightEntry? { entries.last { $0.dayKey < day.key } }

    /// Balance : poids tapable, écart à la pesée précédente, − et +.
    private var scale: some View {
        let delta = previous.map { weight - $0.weightKg } ?? 0
        return VStack(spacing: 0) {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.well)
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.line, lineWidth: 1.5))
                .frame(width: 210, height: 14)
                .rotationEffect(.degrees(reduceMotion ? 0 : max(-6, min(6, delta * 3))))
                .animation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.5), value: weight)
            Rectangle().fill(Theme.tomatoInk).frame(width: 26, height: 14)
            HStack(spacing: 8) {
                step("minus", "Retirer 100 g", -0.1)
                VStack(spacing: 0) {
                    TextField("70", text: $input)
                        .font(Theme.display(60, .heavy, relativeTo: .largeTitle))
                        .tracking(-2)
                        .multilineTextAlignment(.center)
                        .keyboardType(.decimalPad)
                        .focused($isTyping)
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(Theme.onAccent)
                        .accessibilityLabel("Poids (kg)")
                        .accessibilityIdentifier("weightInput")
                    Text(verbatim: previous == nil || abs(delta) < 0.05 ? "kg" : String(localized: "kg, \(Format.signed(delta, digits: 1)) depuis la dernière"))
                        .font(Theme.text(.footnote, .semibold))
                        .foregroundStyle(Theme.onAccent.opacity(0.9))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                step("plus", "Ajouter 100 g", 0.1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 20)
            .background(Theme.accent, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        }
        .padding(.top, 6)
    }

    private func step(_ icon: String, _ label: LocalizedStringKey, _ delta: Double) -> some View {
        Button {
            isTyping = false
            let range = NutritionCalculator.weightRange
            weight = min(max(((weight + delta) * 10).rounded() / 10, range.lowerBound), range.upperBound)
        } label: {
            Ico(icon, size: 24).foregroundStyle(Theme.ink).frame(width: 60, height: 60).background(Theme.card, in: Circle())
        }
        .buttonStyle(SpringPressStyle())
        .buttonRepeatBehavior(.enabled)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel(label)
    }

    private var note: some View {
        Group {
            if let known = entries.first(where: { $0.dayKey == day.key }), pastDay != nil {
                NoteText("Déjà \(Format.number(known.weightKg)) kg ce jour-là : remplacé à l'enregistrement.")
            } else if let last = entries.last {
                NoteText("Dernière pesée : \(Format.number(last.weightKg)) kg, \(Format.weekdayLong(last.day)). Une par jour, le matin à jeun.")
            } else {
                NoteText("Une pesée par jour, le matin à jeun.")
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private func save() {
        guard let parsed, saved == 0 else { return }
        isTyping = false
        WeightEntry.log(parsed, on: day, at: model.clock.now, in: context)
        try? context.save()
        withAnimation(Motion.snappy) { saved += 1 }
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            dismiss()
        }
    }
}

/// Date de la pesée : aujourd'hui, ou un jour des 12 derniers mois.
struct WeighInDatePicker: View {
    @Environment(AppModel.self) private var model
    @Binding var pastDay: LocalDay?

    var body: some View {
        let calendar = model.clock.calendar
        let today = model.today
        DatePicker("Date", selection: Binding(
            get: { (pastDay ?? today).startDate(calendar: calendar) },
            set: {
                let day = LocalDay(date: $0, calendar: calendar)
                pastDay = day < today ? day : nil
            }
        ), in: today.adding(days: -WeightEntry.pastDays).startDate(calendar: calendar)...model.clock.now, displayedComponents: .date)
            .datePickerStyle(.graphical)
            .tint(Theme.accent)
            .environment(\.locale, Format.locale)
            .accessibilityIdentifier("weightDate")
    }
}

/// Règle graduée à glisser : 9 pt par 100 g, aiguille au centre, un cran sous le doigt à chaque graduation.
struct WeightRuler: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let onDrag: () -> Void
    @State private var start: Double?

    private static let pitch: CGFloat = 9

    var body: some View {
        Canvas { context, size in
            let center = size.width / 2
            let tenths = Int((value * 10).rounded(.down))
            let span = Int(center / Self.pitch) + 2
            for tenth in (tenths - span)...(tenths + span) where range.contains(Double(tenth) / 10) {
                let x = center + (CGFloat(tenth) - CGFloat(value * 10)) * Self.pitch
                let isKilo = tenth.isMultiple(of: 10), isHalf = tenth.isMultiple(of: 5)
                let height: CGFloat = isKilo ? 34 : isHalf ? 24 : 15
                context.fill(
                    Path(roundedRect: CGRect(x: x - 1.25, y: 14, width: 2.5, height: height), cornerRadius: 1.25),
                    with: .color(Theme.leaf.ink.opacity(isKilo ? 0.9 : 0.4))
                )
                if isKilo {
                    context.draw(
                        Text(verbatim: "\(tenth / 10)").font(Theme.display(15, .bold)).foregroundStyle(Theme.leaf.ink),
                        at: CGPoint(x: x, y: 66)
                    )
                }
            }
            context.fill(Path(roundedRect: CGRect(x: center - 2, y: 6, width: 4, height: 50), cornerRadius: 2), with: .color(Theme.accent))
        }
        .background(Theme.leaf.soft)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 4)
                .onChanged { drag in
                    let origin = start ?? value
                    if start == nil { start = value; onDrag() }
                    set(origin - drag.translation.width / Self.pitch / 10)
                }
                .onEnded { drag in
                    let origin = start ?? value
                    start = nil
                    withAnimation(Motion.snappy) { set(origin - drag.predictedEndTranslation.width / Self.pitch / 10) }
                }
        )
        .sensoryFeedback(.selection, trigger: Int((value * 10).rounded()))
        .accessibilityElement()
        .accessibilityLabel("Poids")
        .accessibilityValue(Text(verbatim: "\(Format.number(value)) kg"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(value + 0.1)
            case .decrement: set(value - 0.1)
            @unknown default: break
            }
        }
    }

    private func set(_ new: Double) {
        value = (min(max(new, range.lowerBound), range.upperBound) * 10).rounded() / 10
    }
}
