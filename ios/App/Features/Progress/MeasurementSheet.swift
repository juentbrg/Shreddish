import ShreddishCore
import SwiftData
import SwiftUI

/// Mesure du corps, dans l'ordre d'enregistrement historique.
enum Measure: Int, CaseIterable {
    case waist, hips, chest, arm, thigh

    var label: String {
        switch self {
        case .waist: String(localized: "Tour de taille")
        case .hips: String(localized: "Hanches")
        case .chest: String(localized: "Poitrine")
        case .arm: String(localized: "Bras")
        case .thigh: String(localized: "Cuisse")
        }
    }

    var path: ReferenceWritableKeyPath<BodyMeasurement, Double?> {
        switch self {
        case .waist: \.waistCm
        case .hips: \.hipsCm
        case .chest: \.chestCm
        case .arm: \.armCm
        case .thigh: \.thighCm
        }
    }

    func value(_ entry: BodyMeasurement) -> Double? { entry[keyPath: path] }

    /// Point de départ sans mesure précédente.
    var typical: Double {
        switch self {
        case .waist: 85
        case .hips: 95
        case .chest: 98
        case .arm: 33
        case .thigh: 55
        }
    }
}

/// Mensurations du jour : silhouette à ceindre, une mesure à la fois ; seules les mesures réglées sont gardées.
struct MeasurementSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    /// Mesures passées, la plus récente d'abord.
    let last: [BodyMeasurement]
    @State private var current = Measure.waist
    @State private var values: [Measure: Double] = [:]
    @State private var input = ""
    @FocusState private var isTyping: Bool

    private static let range = 10.0...250.0

    var body: some View {
        MarketSheet("Mensurations", subtitle: String(localized: "Remplis seulement ce que tu mesures."), closeLabel: "Annuler") {
            Silhouette(current: current, done: Set(values.keys)) { select($0) }
                .frame(height: 230)
                .frame(maxWidth: .infinity)
                .background(Theme.budget.soft, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            figure
            if isTyping, !input.isEmpty, values[current] == nil {
                Text("De 10 à 250 cm.").font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.radishInk).frame(maxWidth: .infinity)
            }
            WrapLayout(spacing: 8) {
                ForEach(Measure.allCases, id: \.self) { measure in
                    ChipButton(verbatim: measure.label, isOn: measure == current, icon: values[measure] == nil ? nil : "check") { select(measure) }
                        .accessibilityIdentifier("measure-\(measure.rawValue)")
                }
            }
        } footer: {
            Button("Enregistrer", action: save)
                .buttonStyle(.market)
                .disabled(values.isEmpty)
                .accessibilityIdentifier("saveMeasurement")
        }
        .sensoryFeedback(.selection, trigger: values[current])
        .onChange(of: input) {
            guard isTyping else { return }
            values[current] = Format.parse(input).flatMap { Self.range.contains($0) ? $0 : nil }
        }
    }

    /// Mesure du jour, sinon la dernière connue en grisé.
    private var shown: Double { values[current] ?? last.compactMap(current.value).first ?? current.typical }

    private var figure: some View {
        HStack {
            RoundButton("Moins", icon: "minus", side: 58) { step(-0.5) }.buttonRepeatBehavior(.enabled)
            VStack(spacing: 0) {
                Text(verbatim: current.label).font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.muted)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    TextField(Format.number(shown), text: $input)
                        .keyboardType(.decimalPad)
                        .focused($isTyping)
                        .font(Theme.display(46, .heavy, relativeTo: .largeTitle)).tracking(-1.3)
                        .foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize()
                        .accessibilityLabel(Text(verbatim: current.label))
                        .accessibilityIdentifier("measureValue")
                    Text(verbatim: "cm").font(Theme.display(21, .bold, relativeTo: .title3)).foregroundStyle(Theme.muted)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { isTyping = true }
            RoundButton("Plus", icon: "plus", side: 58) { step(0.5) }.buttonRepeatBehavior(.enabled)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func select(_ measure: Measure) {
        isTyping = false
        withAnimation(Motion.snappy) { current = measure }
        input = values[measure].map { Format.number($0) } ?? ""
    }

    /// Premier appui : la dernière valeur connue est reprise, puis réglée au demi-centimètre.
    private func step(_ delta: Double) {
        isTyping = false
        let next = min(max(((shown + delta) * 2).rounded() / 2, Self.range.lowerBound), Self.range.upperBound)
        values[current] = next
        input = Format.number(next)
    }

    private func save() {
        guard !values.isEmpty else { return }
        // Une fiche par jour : les mesures oubliées complètent celle du matin.
        let known = last.first { $0.dayKey == model.today.key }
        let entry = known ?? BodyMeasurement(day: model.today, recordedAt: model.clock.now)
        for (measure, value) in values { entry[keyPath: measure.path] = value }
        if known == nil { context.insert(entry) }
        try? context.save()
        dismiss()
    }
}

/// Silhouette et rubans : le ruban de la mesure en cours est rouge.
private struct Silhouette: View {
    let current: Measure
    let done: Set<Measure>
    let select: (Measure) -> Void

    var body: some View {
        ZStack(alignment: .top) {
            Figure().fill(Theme.card)
            band(.chest, width: 88, x: 0, y: 88)
            band(.arm, width: 26, x: -59, y: 108)
            band(.waist, width: 72, x: 0, y: 124)
            band(.hips, width: 86, x: 0, y: 152)
            band(.thigh, width: 38, x: -23, y: 186)
        }
        .frame(width: 180, height: 230)
        .accessibilityHidden(true)
    }

    private func band(_ measure: Measure, width: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Capsule()
            .fill(measure == current ? Theme.accent : done.contains(measure) ? Theme.leaf.bar : Theme.carbs.bar)
            .frame(width: width, height: measure == current ? 12 : 9)
            .contentShape(Rectangle().inset(by: -14))
            .onTapGesture { select(measure) }
            .offset(x: x, y: y)
    }

    private struct Figure: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path(ellipseIn: CGRect(x: rect.midX - 24, y: 18, width: 48, height: 48))
            path.addRoundedRect(in: CGRect(x: rect.midX - 46, y: 72, width: 92, height: 96), cornerSize: CGSize(width: 20, height: 20))
            // Bras écartés, jambes jusqu'au bas du cadre.
            for side in [-1.0, 1.0] {
                let arm = Path(roundedRect: CGRect(x: -11, y: 0, width: 22, height: 92), cornerRadius: 11)
                    .applying(CGAffineTransform(rotationAngle: -side * 0.13).concatenating(CGAffineTransform(translationX: rect.midX + side * 51, y: 78)))
                path.addPath(arm)
                path.addRect(CGRect(x: side < 0 ? rect.midX - 45 : rect.midX + 3, y: 150, width: 42, height: 90))
            }
            return path
        }
    }
}
