import ShreddishCore
import SwiftData
import SwiftUI

/// Eau bue un jour (spec 034, FR-3403) : verre qui se remplit, un verre de plus, annulation ; détail au toucher.
struct HydrationCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    /// Saisies de l'app : la carte se recalcule à chaque ajout ou annulation.
    @Query(sort: \WaterEntry.drankAt) private var entries: [WaterEntry]
    let day: LocalDay
    let open: () -> Void

    var body: some View {
        let isToday = day == model.today
        let drunk = model.hydration.drunk(from: day, to: day, in: context)[day] ?? 0
        let goal = model.hydration.goalMl(in: context, includeTodayActivity: isToday)
        let hasEntries = entries.contains { $0.dayKey == model.today.key }
        VStack(alignment: .leading, spacing: 0) {
            Button(action: open) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Eau")
                        .font(Theme.display(20, .bold, relativeTo: .headline))
                        .accessibilityAddTraits(.isHeader)
                        .padding(.trailing, 40)
                    Spacer(minLength: 14)
                    Text(Format.liters(drunk))
                        .font(Theme.display(32, .heavy, relativeTo: .title))
                        .tracking(-0.6)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .rollingNumber(Double(drunk))
                    Text(drunk >= goal ? String(localized: "Objectif atteint") : String(localized: "sur \(Format.liters(goal))"))
                        .font(Theme.text(.footnote, drunk >= goal ? .bold : .regular))
                    Spacer(minLength: 12)
                }
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(isToday ? "Eau bue aujourd'hui" : "Eau bue ce jour")
            .accessibilityValue(Text(verbatim: "\(Format.ml(drunk)) / \(Format.ml(goal))"))
            .accessibilityIdentifier("hydrationProgress")
            if isToday {
                Button {
                    Task { await model.hydration.add(ml: model.hydration.settings.glassMl, context: context) }
                } label: {
                    IconText("Un verre", icon: "plus", size: 18)
                }
                .buttonStyle(.market(.tinted(Theme.fat), small: true))
                .accessibilityIdentifier("hydrationAddGlass")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 186, maxHeight: .infinity, alignment: .topLeading)
        .background {
            WaterLevel(level: Double(drunk) / Double(max(goal, 1)))
                .background(Theme.fat.soft)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .overlay(alignment: .topTrailing) {
            if isToday, hasEntries {
                RoundButton("Annuler la dernière saisie d'eau", icon: "minus", kind: .clear, tint: Theme.fat.ink) {
                    Task { await model.hydration.undoLast(context: context) }
                }
                .padding(6)
                .accessibilityIdentifier("hydrationUndo")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hydrationCard")
        .sensoryFeedback(.impact(flexibility: .soft), trigger: entries.count) { old, new in new > old }
    }
}

/// Eau qui monte, surface ondulée ; niveau posé sans mouvement si les animations sont réduites. Vague jouée par le moteur
/// d'affichage : aucun calcul de l'app tant que le niveau ne change pas.
struct WaterLevel: View {
    /// Part remplie, 0 à 1.
    let level: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Wave(level: min(max(level, 0), 1), isStill: reduceMotion).accessibilityHidden(true)
    }

    private struct Wave: UIViewRepresentable {
        let level: Double
        let isStill: Bool

        func makeUIView(context: Context) -> UIView { WaveView() }

        func updateUIView(_ view: UIView, context: Context) { (view as? WaveView)?.show(level, isStill: isStill) }
    }
}

private final class WaveView: UIView {
    /// Longueur d'une ondulation, parcourue en 5 s.
    private static let period: CGFloat = 100
    /// Monte et descend avec le niveau ; la vague y défile.
    private let water = CALayer()
    private let wave = CAShapeLayer()
    private var level = 0.0
    private var isStill = false
    private var drawn = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        water.addSublayer(wave)
        layer.addSublayer(water)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Self, _) in view.tint() }
        tint()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { nil }

    private func tint() { wave.fillColor = UIColor(Theme.wave).resolvedColor(with: traitCollection).withAlphaComponent(0.55).cgColor }

    /// Haut de l'eau ; jamais tout à fait pleine.
    private var top: CGFloat { bounds.height * (1 - min(level, 0.96)) }

    func show(_ level: Double, isStill: Bool) {
        let old = self.level
        self.level = level
        self.isStill = isStill
        flow()
        guard level != old, bounds.height > 0 else { return }
        let start = water.presentation()?.position.y ?? water.position.y
        place()
        guard !isStill, window != nil else { return }
        let rise = CASpringAnimation(perceptualDuration: 0.9, bounce: 0.3)
        rise.keyPath = "position.y"
        rise.fromValue = start
        rise.toValue = top
        rise.duration = rise.settlingDuration
        water.add(rise, forKey: "niveau")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != drawn else { return }
        drawn = bounds.size
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: bounds.height + 60))
        for x in stride(from: 0, through: bounds.width + Self.period + 4, by: 4) {
            path.addLine(to: CGPoint(x: x, y: 5 * sin(x / Self.period * 2 * .pi)))
        }
        path.addLine(to: CGPoint(x: bounds.width + Self.period + 4, y: bounds.height + 60))
        path.closeSubpath()
        wave.path = path
        place()
        flow()
    }

    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        water.isHidden = level <= 0
        water.position = CGPoint(x: 0, y: top)
        CATransaction.commit()
    }

    private func flow() {
        guard !isStill, level > 0 else { return wave.removeAnimation(forKey: "vague") }
        guard wave.animation(forKey: "vague") == nil else { return }
        let flow = CABasicAnimation(keyPath: "transform.translation.x")
        flow.fromValue = 0
        flow.toValue = -Self.period
        flow.duration = 5
        flow.repeatCount = .infinity
        // Gardée en arrière-plan et sur un onglet caché.
        flow.isRemovedOnCompletion = false
        wave.add(flow, forKey: "vague")
    }
}

/// « Eau » : grand verre, objectif, prévu à cette heure, autre quantité, 7 derniers jours.
struct HydrationSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \WaterEntry.drankAt) private var entries: [WaterEntry]
    let day: LocalDay
    @State private var otherAmount = false

    var body: some View {
        let hydration = model.hydration
        let today = model.today
        let isToday = day == today
        let totals = hydration.drunk(from: min(today.adding(days: -6), day), to: max(today, day), in: context)
        let drunk = totals[day] ?? 0
        let goal = hydration.goalMl(in: context, includeTodayActivity: isToday)
        MarketSheet("Eau") {
            VStack(alignment: .leading, spacing: 6) {
                WrapLayout {
                    Text(isToday ? "Eau bue aujourd'hui" : "Eau bue ce jour")
                        .font(Theme.text(.body, .medium)).foregroundStyle(Theme.fat.ink)
                        .frame(minHeight: 28)
                    Text(drunk >= goal ? String(localized: "Objectif atteint") : String(localized: "Objectif \(Format.liters(goal))"))
                        .font(Theme.text(.footnote, .bold)).foregroundStyle(Theme.fat.ink)
                        .padding(.horizontal, 11).frame(minHeight: 28).background(Theme.card, in: Capsule())
                }
                Text(Format.liters(drunk))
                    .font(Theme.display(64, .heavy, relativeTo: .largeTitle))
                    .tracking(-2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .rollingNumber(Double(drunk))
                    .padding(.top, 14)
                if isToday, drunk < goal {
                    Text("Prévu à cette heure : \(Format.liters(expected(goal)))").font(Theme.text(.subheadline, .semibold))
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 230, alignment: .topLeading)
            .background {
                WaterLevel(level: Double(drunk) / Double(max(goal, 1)))
                    .background(Theme.fat.soft)
                    .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            }
            if isToday {
                HStack(spacing: 8) {
                    let glass = hydration.settings.glassMl
                    Button { Task { await hydration.add(ml: glass, context: context) } } label: {
                        IconText("Un verre, \(Format.ml(glass))", icon: "plus")
                    }
                    .buttonStyle(.market)
                    if entries.contains(where: { $0.dayKey == today.key }) {
                        RoundButton("Annuler la dernière saisie d'eau", icon: "hist", kind: .well, side: 56) {
                            Task { await hydration.undoLast(context: context) }
                        }
                    }
                }
                Button("Autre quantité") { otherAmount = true }
                    .buttonStyle(.market(.card))
                    .accessibilityIdentifier("hydrationOther")
            }
            history(totals, goal: goal)
        }
        .sheet(isPresented: $otherAmount) { WaterAmountSheet() }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: entries.count) { old, new in new > old }
    }

    private func expected(_ goal: Int) -> Int {
        let now = Calendar.current.dateComponents([.hour, .minute], from: model.clock.now)
        return HydrationPlan.expectedMl(at: (now.hour ?? 0) * 60 + (now.minute ?? 0), goalMl: goal, window: model.hydration.settings.window)
    }

    /// Eau bue des 7 derniers jours (FR-3403).
    private func history(_ totals: [LocalDay: Int], goal: Int) -> some View {
        let days = (-6...0).map { model.today.adding(days: $0) }
        let reached = days.filter { (totals[$0] ?? 0) >= goal }.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("7 derniers jours").font(Theme.text(.body, .bold)).foregroundStyle(Theme.ink)
                Spacer(minLength: 4)
                Text("\(reached) objectifs atteints").font(Theme.text(.footnote)).foregroundStyle(Theme.fat.ink)
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days, id: \.key) { day in
                    let ml = totals[day] ?? 0
                    VStack(spacing: 6) {
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.card)
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(ml >= goal ? Theme.leaf.bar : Theme.wave)
                                        .frame(height: proxy.size.height * min(Double(ml) / Double(max(goal, 1)), 1))
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .frame(maxWidth: 38)
                        .frame(height: 70)
                        Text(Format.weekdayShort(day))
                            .font(Theme.text(.caption, day == self.day ? .bold : .regular))
                            .foregroundStyle(day == self.day ? Theme.ink : Theme.fat.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Format.weekdayLong(day)) : \(Format.ml(ml))")
                }
            }
        }
        .softCard(Theme.fat)
    }
}

/// Autre quantité d'eau, en ml : raccourcis ou saisie.
private struct WaterAmountSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var text = "330"
    @FocusState private var focused: Bool

    private var amount: Int? { Int(text.filter(\.isNumber)).flatMap { (1...3000).contains($0) ? $0 : nil } }

    var body: some View {
        MarketSheet("Autre quantité", closeLabel: "Annuler") {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField("330", text: $text)
                    .font(Theme.display(68, .heavy, relativeTo: .largeTitle))
                    .foregroundStyle(Theme.ink)
                    .keyboardType(.numberPad)
                    .focused($focused)
                    .multilineTextAlignment(.trailing)
                    .fixedSize()
                    .accessibilityLabel("Quantité bue, en ml.")
                    .accessibilityIdentifier("hydrationOtherAmount")
                Text(verbatim: "ml").font(Theme.display(24, .heavy, relativeTo: .title2)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { focused = true }
            HStack(spacing: 8) {
                ForEach([150, 330, 500, 750], id: \.self) { ml in
                    ChipButton(verbatim: Format.ml(ml), isOn: amount == ml) { text = "\(ml)" }
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity)
        } footer: {
            Button("Ajouter") {
                guard let amount else { return }
                Task { await model.hydration.add(ml: amount, context: context) }
                dismiss()
            }
            .buttonStyle(.market)
            .disabled(amount == nil)
            .accessibilityIdentifier("saveWater")
        }
    }
}
