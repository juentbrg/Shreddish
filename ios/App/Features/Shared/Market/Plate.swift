import ShreddishCore
import SwiftUI
import UIKit

/// Part de l'assiette : un repas du jour.
struct PlatePart: Identifiable, Equatable {
    enum State: Equatable {
        case planned
        /// Part mangée, 0 à 1.
        case eaten(Double)
        case skipped
    }

    let id: Int
    /// Poids de la part (kcal).
    let weight: Double
    let palette: MacroPalette
    let arts: [String]
    let state: State
    /// Lu par VoiceOver : « Déjeuner : Poulet, riz et brocolis, 425 kcal, mangé ».
    let label: String

    static func == (a: PlatePart, b: PlatePart) -> Bool {
        a.id == b.id && a.weight == b.weight && a.arts == b.arts && a.state == b.state && a.label == b.label
    }
}

/// Angles d'une part, en degrés depuis le haut.
struct Slice: Equatable {
    let start: Double
    let end: Double
    var middle: Double { (start + end) / 2 }
    var width: Double { end - start }

    /// Parts proportionnelles aux kcal, jamais sous 34° : une petite collation reste lisible et touchable.
    static func plate(_ weights: [Double]) -> [Slice] {
        guard !weights.isEmpty else { return [] }
        let minimum = min(34, 360 / Double(weights.count))
        let total = max(weights.reduce(0, +), 1)
        var widths = weights.map { max($0 / total * 360, minimum) }
        let excess = widths.reduce(0, +) - 360
        let spare = widths.map { $0 - minimum }.reduce(0, +)
        if excess > 0, spare > 0 { widths = widths.map { $0 - excess * ($0 - minimum) / spare } }
        var angle = -60.0
        return widths.map { width in
            defer { angle += width }
            return Slice(start: angle, end: angle + width)
        }
    }
}

/// Assiette du jour (spec 035) : une part par repas, qui tourne au doigt pour servir le repas choisi en bas ; part mangée
/// vidée, coche à la place. « Réduire les animations » : changement direct.
struct PlateView<Center: View>: View {
    let parts: [PlatePart]
    @Binding var selection: Int
    var side: CGFloat = 300
    @ViewBuilder let center: Center

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rotation: Double?
    @State private var dragging = false

    var body: some View {
        let slices = Slice.plate(parts.map(\.weight))
        let chosen = parts.firstIndex { $0.id == selection } ?? 0
        let turn = rotation ?? (slices.indices.contains(chosen) ? 180 - slices[chosen].middle : 0)
        let unit = side / 300
        ZStack {
            Circle().fill(Color(light: 0x3C2814, dark: 0x000000).opacity(0.12)).frame(width: 292 * unit).offset(y: 16 * unit)
            Circle().fill(Theme.card)
            Circle().strokeBorder(Theme.line, lineWidth: 2 * unit).padding(9 * unit)
            ZStack {
                ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                    PlateSlice(part: part, slice: slices[index], turn: turn, isServed: index == chosen, unit: unit)
                }
                ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                    badge(part, slice: slices[index], turn: turn, isServed: index == chosen, unit: unit)
                }
            }
            .frame(width: side, height: side)
            .rotationEffect(.degrees(turn))
            center
                .frame(width: 104 * unit, height: 104 * unit)
                .background(Circle().fill(Theme.card).padding(-6 * unit))
                .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1.5).padding(-6 * unit))
                .allowsHitTesting(false)
        }
        .frame(width: side, height: side)
        .contentShape(Circle())
        .gesture(PlateSpin(changed: { delta in spin(by: delta, slices: slices) }, ended: { momentum in settle(momentum, slices: slices) }, radius: side / 2))
        .onChange(of: selection) { serve(slices) }
        .onChange(of: parts.map(\.weight)) { serve(Slice.plate(parts.map(\.weight))) }
        .onAppear { if rotation == nil { arrive(slices) } }
        .sensoryFeedback(.selection, trigger: selection)
    }

    /// Bouton d'une part, au-dessus du dessin : sert le repas ; coche ou croix une fois le repas noté.
    private func badge(_ part: PlatePart, slice: Slice, turn: Double, isServed: Bool, unit: CGFloat) -> some View {
        Button {
            selection = part.id
        } label: {
            PlateBadge(state: part.state, unit: unit)
                .frame(width: 84 * unit, height: 84 * unit)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .rotationEffect(.degrees(-turn - slice.middle))
        .offset(y: -(isServed ? 104 : 98) * unit)
        .rotationEffect(.degrees(slice.middle))
        .accessibilityLabel(part.label)
        .accessibilityAddTraits(isServed ? .isSelected : [])
        .accessibilityIdentifier("platePart-\(part.id)")
    }

    private var spring: Animation? { reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.28) }

    /// Première apparition : l'assiette arrive d'un quart de tour.
    private func arrive(_ slices: [Slice]) {
        guard let index = parts.firstIndex(where: { $0.id == selection }), slices.indices.contains(index) else { return }
        let target = 180 - slices[index].middle
        guard !reduceMotion else { rotation = target; return }
        rotation = target - 70
        withAnimation(.spring(duration: 0.8, bounce: 0.22)) { rotation = target }
    }

    /// Repas choisi amené en bas, par le plus court chemin.
    private func serve(_ slices: [Slice]) {
        guard !dragging, let index = parts.firstIndex(where: { $0.id == selection }), slices.indices.contains(index) else { return }
        let current = rotation ?? 0
        var target = 180 - slices[index].middle
        while target - current > 180 { target -= 360 }
        while target - current < -180 { target += 360 }
        withAnimation(spring) { rotation = target }
    }

    private func spin(by delta: Double, slices: [Slice]) {
        dragging = true
        rotation = (rotation ?? 0) + delta
        if let index = nearest(rotation ?? 0, slices), parts[index].id != selection { selection = parts[index].id }
    }

    private func settle(_ momentum: Double, slices: [Slice]) {
        guard dragging else { return }
        if let index = nearest((rotation ?? 0) + momentum, slices) { selection = parts[index].id }
        dragging = false
        serve(slices)
    }

    private func nearest(_ rotation: Double, _ slices: [Slice]) -> Int? {
        slices.indices.min { distance(slices[$0], rotation) < distance(slices[$1], rotation) }
    }

    private func distance(_ slice: Slice, _ rotation: Double) -> Double {
        abs((slice.middle + rotation - 180).remainder(dividingBy: 360))
    }
}

/// Fond d'une part et ses aliments.
private struct PlateSlice: View {
    let part: PlatePart
    let slice: Slice
    let turn: Double
    let isServed: Bool
    let unit: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isEaten: Bool { if case .eaten = part.state { true } else { false } }

    var body: some View {
        let shape = Wedge(start: slice.start + 2.4, end: slice.end - 2.4, inner: 66 * unit, outer: 131 * unit)
        let middle = slice.middle * .pi / 180
        shape
            .fill(part.palette.soft)
            .overlay(shape.stroke(isServed ? part.palette.ink : .clear, style: StrokeStyle(lineWidth: 3 * unit, lineJoin: .round)))
            .opacity(part.state == .planned ? 1 : 0.3)
            .offset(x: isServed ? 6 * unit * sin(middle) : 0, y: isServed ? -6 * unit * cos(middle) : 0)
            .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.45), value: isServed)
            .animation(.easeOut(duration: 0.4).delay(0.25), value: part.state)
        let shown = Array(part.arts.prefix(slice.width >= 72 ? 3 : slice.width >= 46 ? 2 : 1))
        ForEach(Array(shown.enumerated()), id: \.offset) { index, art in
            let spread = shown.count == 3 ? [-28.0, 0, 28][index] : shown.count == 2 ? [-16.0, 16][index] : 0
            let scale = min(1, slice.width / (shown.count == 3 ? 84 : 58))
            let angle = slice.middle + spread * scale
            FoodImage(art, size: 48 * unit * max(0.72, min(1, 0.4 + scale * 0.6)))
                .modifier(Bite(isEaten: isEaten, order: index))
                .opacity(part.state == .skipped ? 0.3 : 1)
                .rotationEffect(.degrees(-turn - angle))
                .offset(y: -((isServed ? 105 : 99) - (spread == 0 ? 2 : 0)) * unit)
                .rotationEffect(.degrees(angle))
        }
        .allowsHitTesting(false)
    }
}

/// Aliment mangé : gonfle, puis disparaît en tournant ; les aliments partent l'un après l'autre.
private struct Bite: ViewModifier {
    let isEaten: Bool
    let order: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isEaten ? 0.001 : 1)
            .rotationEffect(.degrees(isEaten && !reduceMotion ? 30 : 0))
            .opacity(isEaten && reduceMotion ? 0 : 1)
            .animation(
                reduceMotion ? nil : isEaten
                    ? .timingCurve(0.5, -0.75, 0.75, 0.4, duration: 0.46).delay(Double(order) * 0.07)
                    : .spring(duration: 0.45, bounce: 0.4).delay(Double(order) * 0.04),
                value: isEaten
            )
    }
}

/// Coche verte (repas mangé, part indiquée) ou croix grise (sauté), posée une fois la part vidée.
private struct PlateBadge: View {
    let state: PlatePart.State
    let unit: CGFloat
    @State private var burst = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if case .eaten(let fraction) = state {
                Group {
                    if fraction < 0.99 {
                        Text(verbatim: Format.shortFraction(fraction)).font(Theme.display(19 * unit, .bold)).dynamicTypeSize(.large)
                    } else {
                        Ico("check", size: 24 * unit).dynamicTypeSize(.large)
                    }
                }
                .foregroundStyle(.white)
                .frame(width: 40 * unit, height: 40 * unit)
                .background(Theme.check, in: Circle())
                .transition(pop(delay: 0.4))
            } else if state == .skipped {
                Ico("x", size: 20 * unit)
                    .dynamicTypeSize(.large)
                    .foregroundStyle(Theme.card)
                    .frame(width: 36 * unit, height: 36 * unit)
                    .background(Theme.muted, in: Circle())
                    .transition(pop(delay: 0))
            }
        }
        .actionBurst(burst, color: Theme.check, radius: 22 * unit)
        .animation(reduceMotion ? nil : .default, value: state)
        .onChange(of: state) { old, new in
            guard case .eaten = new, old == .planned else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(430))
                burst += 1
            }
        }
    }

    private func pop(delay: Double) -> AnyTransition {
        .asymmetric(
            insertion: .scale(scale: 0.3).combined(with: .opacity).animation(.spring(duration: 0.4, bounce: 0.6).delay(delay)),
            removal: .opacity.animation(.easeOut(duration: 0.15))
        )
    }
}

/// Part d'anneau, angles en degrés depuis le haut.
struct Wedge: Shape {
    var start: Double
    var end: Double
    var inner: CGFloat
    var outer: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: .degrees(start - 90), endAngle: .degrees(end - 90), clockwise: false)
        let inset = end - start > 12 ? 2.5 : 0
        path.addArc(
            center: center, radius: inner, startAngle: .degrees(end - 90 - inset), endAngle: .degrees(start - 90 + inset), clockwise: true
        )
        path.closeSubpath()
        return path
    }
}

/// Rotation de l'assiette : un glissement horizontal la fait tourner, un glissement vertical laisse défiler la page.
private struct PlateSpin: UIGestureRecognizerRepresentable {
    /// Degrés tournés depuis le dernier appel.
    let changed: (Double) -> Void
    /// Degrés d'élan au lâcher.
    let ended: (Double) -> Void
    /// Demi-côté de l'assiette : centre de rotation.
    let radius: CGFloat

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        guard let view = recognizer.view else { return }
        let point = context.converter.localLocation
        switch recognizer.state {
        case .began:
            context.coordinator.last = point
        case .changed:
            let center = CGPoint(x: radius, y: radius)
            defer { context.coordinator.last = point }
            guard let last = context.coordinator.last else { return }
            let delta = (atan2(point.y - center.y, point.x - center.x) - atan2(last.y - center.y, last.x - center.x)) * 180 / .pi
            changed(delta.remainder(dividingBy: 360))
        case .ended, .cancelled, .failed:
            let velocity = recognizer.velocity(in: view)
            // Élan : quelques dixièmes de seconde du mouvement, dans le sens de la rotation.
            let y = (context.coordinator.last ?? point).y - radius
            ended(max(-120, min(120, velocity.x * (y > 0 ? -1 : 1) * 0.05)))
            context.coordinator.last = nil
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var last: CGPoint?

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let velocity = pan.velocity(in: pan.view)
            return abs(velocity.x) > abs(velocity.y)
        }
    }
}

/// Assiette posée sans interaction : quelques aliments, pour un état vide ou un titre de fiche.
struct StillPlate: View {
    /// Dessin, centre (0 à 1), taille (0 à 1), opacité.
    struct Item: Hashable {
        let art: String
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        var opacity: Double = 1
    }

    let items: [Item]
    var side: CGFloat = 240
    /// Aliments qui tournent dans l'assiette (degrés), l'ombre reste en bas.
    var turn = 0.0

    /// Aliments répartis dans le creux de l'assiette, le premier devant.
    static func arrange(_ arts: [String], dimmed: Set<String> = []) -> [Item] {
        let spots: [[(CGFloat, CGFloat, CGFloat)]] = [
            [(0.5, 0.5, 0.44)],
            [(0.36, 0.44, 0.38), (0.63, 0.56, 0.38)],
            [(0.33, 0.56, 0.36), (0.55, 0.32, 0.34), (0.66, 0.6, 0.34)],
            [(0.31, 0.55, 0.36), (0.5, 0.3, 0.33), (0.64, 0.62, 0.3), (0.74, 0.35, 0.22)],
            [(0.3, 0.52, 0.33), (0.47, 0.29, 0.3), (0.5, 0.68, 0.28), (0.71, 0.35, 0.24), (0.71, 0.6, 0.24)],
        ]
        let shown = Array(arts.prefix(5))
        guard !shown.isEmpty else { return [] }
        return zip(shown, spots[shown.count - 1]).map { art, spot in
            Item(art: art, x: spot.0, y: spot.1, size: spot.2, opacity: dimmed.contains(art) ? 0.25 : 1)
        }
    }

    var body: some View {
        ZStack {
            Circle().fill(Color(light: 0x3C2814, dark: 0x000000).opacity(0.12)).padding(side * 0.012).offset(y: side * 0.046)
            Circle().fill(Theme.card)
            Circle().strokeBorder(Theme.line, lineWidth: 2.5).padding(side * 0.108)
            ZStack {
                ForEach(items, id: \.self) { item in
                    FoodImage(item.art, size: side * item.size)
                        .opacity(item.opacity)
                        .position(x: side * item.x, y: side * item.y)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .rotationEffect(.degrees(turn))
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }
}
