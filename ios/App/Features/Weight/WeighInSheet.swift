import ShreddishCore
import SwiftData
import SwiftUI

/// Pesée (spec 035) : règle à glisser ou poids tapé, plateau de la balance qui penche, un jour passé possible (FR-016b), puis
/// recalcul des cibles proposé si le poids a changé (FR-017).
struct WeighInSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \WeightEntry.dayKey) private var entries: [WeightEntry]
    @Query private var profiles: [Profile]
    @State private var weight = 70.0
    @State private var input = ""
    @State private var day: LocalDay?
    @State private var isPickingDay = false
    @State private var saved = 0
    /// Pesée enregistrée qui change le poids du profil : cibles à recalculer.
    @State private var recalc: Double?
    @FocusState private var isTyping: Bool

    private var chosen: LocalDay { day ?? model.today }
    private var isPast: Bool { chosen < model.today }
    private var parsed: Double? {
        guard let value = Format.parse(input), NutritionCalculator.weightRange.contains(value) else { return nil }
        return value
    }

    var body: some View {
        Group {
            if let recalc, let profile = profiles.first {
                RecalcSheet(weight: recalc, profile: profile)
            } else if isPickingDay {
                daySheet
            } else {
                scaleSheet
            }
        }
        .sensoryFeedback(.success, trigger: saved)
        .onAppear {
            weight = entries.last?.weightKg ?? profiles.first?.weightKg ?? 70
            input = Format.number(weight)
        }
    }

    // MARK: Balance

    private var scaleSheet: some View {
        MarketSheet("Pesée", closeLabel: "Annuler", spacing: 14) {
            HStack(spacing: 12) {
                Button { withAnimation(Motion.snappy) { isPickingDay = true } } label: {
                    HStack(spacing: 8) {
                        Ico("cal", size: 19)
                        Text(isPast ? Format.day(chosen, calendar: model.clock.calendar) : String(localized: "Aujourd'hui"))
                    }
                    .font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 18).frame(minHeight: 46)
                    .background(Theme.well, in: Capsule())
                }
                .buttonStyle(SpringPressStyle())
                .accessibilityHint("Choisir le jour de la pesée")
                .accessibilityIdentifier("weightDay")
                Spacer(minLength: 0)
                NoteText("Le matin, à jeun").multilineTextAlignment(.trailing)
            }
            scale
            comparison
            WeightRuler(value: $weight, range: NutritionCalculator.weightRange) { isTyping = false }
                .frame(height: 100)
                .padding(.horizontal, -20)
        } footer: {
            HStack(spacing: 10) {
                step("minus", "Retirer 100 g", -0.1)
                Button(action: save) {
                    if saved > 0 { IconText("Pesée notée", icon: "check") } else { Text("Enregistrer") }
                }
                .buttonStyle(.market(saved > 0 ? .tinted(Theme.leaf) : .primary))
                .disabled(parsed == nil)
                .accessibilityIdentifier("saveWeight")
                step("plus", "Ajouter 100 g", 0.1)
            }
        }
        .keyboardDoneButton()
        .onChange(of: weight) { _, new in if !isTyping { input = Format.number(new) } }
        .onChange(of: input) { if isTyping, let parsed { weight = parsed } }
    }

    private var previous: WeightEntry? { entries.last { $0.dayKey < chosen.key } }

    /// Plateau de verre et corps rouge ; le plateau penche avec l'écart, le poids se tape dans la fenêtre.
    private var scale: some View {
        let delta = previous.map { weight - $0.weightKg } ?? 0
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                Color(light: 0xDCE6F4, dark: 0x3B4F68).frame(height: 10)
                UnevenRoundedRectangle(bottomLeadingRadius: 60, bottomTrailingRadius: 60, style: .continuous)
                    .fill(Color(light: 0xB9CBE4, dark: 0x2C3E55)).frame(height: 28).padding(.horizontal, 6)
            }
            .frame(width: 262)
            .rotationEffect(.degrees(reduceMotion ? 0 : max(-5, min(5, delta * 3))))
            .animation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.5), value: weight)
            VStack(spacing: -4) {
                TextField("70", text: $input)
                    .font(Theme.display(58, .heavy, relativeTo: .largeTitle)).tracking(-2)
                    .multilineTextAlignment(.center)
                    .keyboardType(.decimalPad)
                    .focused($isTyping)
                    .foregroundStyle(Theme.ink)
                    .accessibilityLabel("Poids (kg)")
                    .accessibilityIdentifier("weightInput")
                Text(verbatim: "kg").font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.muted)
            }
            .padding(.bottom, 10)
            .frame(width: 216, height: 132, alignment: .bottom)
            .background(Theme.card, in: window(96, 28))
            .padding(.top, 32)
            .padding(.bottom, 22)
            .frame(width: 264)
            .background(Theme.awning, in: window(110, 34))
        }
        .frame(maxWidth: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .contentShape(Rectangle())
        .onTapGesture { isTyping = true }
    }

    private func window(_ top: CGFloat, _ bottom: CGFloat) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: top, bottomLeadingRadius: bottom, bottomTrailingRadius: bottom, topTrailingRadius: top, style: .continuous
        )
    }

    private var comparison: some View {
        Group {
            if let known, isPast {
                Text("Déjà \(Format.number(known.weightKg)) kg ce jour-là : remplacé à l'enregistrement.")
            } else if let previous {
                let delta = weight - previous.weightKg, date = Format.shortDate(previous.day)
                Text(abs(delta) < 0.05
                    ? String(localized: "Comme le \(date)") : String(localized: "\(Format.signed(delta, digits: 1)) kg depuis le \(date)"))
                    .contentTransition(.numericText())
            } else {
                Text("Une pesée par jour, le matin à jeun.")
            }
        }
        .font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    private var known: WeightEntry? { entries.first { $0.dayKey == chosen.key } }

    private func step(_ icon: String, _ label: LocalizedStringKey, _ delta: Double) -> some View {
        RoundButton(label, icon: icon, kind: .well, side: 56) {
            isTyping = false
            let range = NutritionCalculator.weightRange
            weight = min(max(((weight + delta) * 10).rounded() / 10, range.lowerBound), range.upperBound)
        }
        .buttonRepeatBehavior(.enabled)
    }

    // MARK: Jour

    private var daySheet: some View {
        MarketSheet(
            "Quel jour ?", subtitle: String(localized: "Jusqu'à un an en arrière."),
            closeLabel: "Annuler", close: { withAnimation(Motion.snappy) { isPickingDay = false } }
        ) {
            MonthCalendar(
                selection: Binding(get: { chosen }, set: { day = $0 }), marked: Set(entries.map(\.dayKey)),
                range: model.today.adding(days: -WeightEntry.pastDays)...model.today
            )
            if let known {
                NoticeCard(palette: Theme.leaf, icon: "info", message: String(localized: """
                    Déjà \(Format.number(known.weightKg)) kg ce jour-là : remplacé à l'enregistrement.
                    """))
            }
        } footer: {
            Button {
                if let known { weight = known.weightKg }
                input = Format.number(weight)
                withAnimation(Motion.snappy) { isPickingDay = false }
            } label: {
                Text(isPast ? "Peser le \(Format.weekdayLong(chosen))" : "Peser aujourd'hui")
            }
            .buttonStyle(.market)
            .accessibilityIdentifier("confirmWeightDay")
        }
    }

    private func save() {
        guard let parsed, saved == 0 else { return }
        isTyping = false
        // Pesée antérieure à la dernière : poids actuel inchangé, pas de recalcul.
        let isLatest = WeightEntry.log(parsed, on: chosen, at: model.clock.now, in: context)
        try? context.save()
        withAnimation(Motion.snappy) { saved += 1 }
        let changes = isLatest && profiles.first.map { abs($0.weightKg - parsed) >= 0.1 } == true
        Task {
            try? await Task.sleep(for: .milliseconds(800))
            if changes { withAnimation(Motion.snappy) { recalc = parsed } } else { dismiss() }
        }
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
