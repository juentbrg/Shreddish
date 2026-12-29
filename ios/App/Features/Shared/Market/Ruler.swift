import SwiftUI

/// Règle graduée à glisser : aiguille au centre, un cran sous le doigt à chaque graduation. Dix graduations par repère chiffré.
struct MarketRuler: View {
    let label: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>
    /// Valeur d'une graduation (0,1 kg, 1 cm).
    let tick: Double
    var palette = Theme.leaf
    let format: (Double) -> String
    var onDrag: () -> Void = {}
    @State private var start: Double?

    private static let pitch: CGFloat = 9

    var body: some View {
        Canvas { context, size in
            let center = size.width / 2, position = value / tick
            let span = Int(center / Self.pitch) + 2, first = Int(position.rounded(.down))
            let top = size.height * 0.14
            for index in (first - span)...(first + span) where range.contains(Double(index) * tick) {
                let x = center + (CGFloat(index) - CGFloat(position)) * Self.pitch
                let isMajor = index.isMultiple(of: 10), isHalf = index.isMultiple(of: 5)
                let height = size.height * (isMajor ? 0.34 : isHalf ? 0.24 : 0.15)
                context.fill(
                    Path(roundedRect: CGRect(x: x - 1.25, y: top, width: 2.5, height: height), cornerRadius: 1.25),
                    with: .color(palette.ink.opacity(isMajor ? 0.9 : 0.4))
                )
                if isMajor {
                    context.draw(
                        Text(verbatim: "\(Int((Double(index) * tick).rounded()))").font(Theme.display(15, .bold)).foregroundStyle(palette.ink),
                        at: CGPoint(x: x, y: size.height * 0.68)
                    )
                }
            }
            context.fill(
                Path(roundedRect: CGRect(x: center - 2, y: size.height * 0.06, width: 4, height: size.height * 0.5), cornerRadius: 2),
                with: .color(Theme.accent)
            )
        }
        .background(palette.soft)
        .contentShape(Rectangle())
        .gesture(
            HorizontalPan { drag in
                let origin = start ?? value
                if start == nil { start = value; onDrag() }
                set(origin - drag.translation / Self.pitch * tick)
            } ended: { drag in
                let origin = start ?? value
                start = nil
                withAnimation(Motion.snappy) { set(origin - drag.predictedTranslation / Self.pitch * tick) }
            }
        )
        .sensoryFeedback(.selection, trigger: Int((value / tick).rounded()))
        .accessibilityElement()
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: format(value)))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: set(value + tick)
            case .decrement: set(value - tick)
            @unknown default: break
            }
        }
    }

    private func set(_ new: Double) {
        let snapped = (min(max(new, range.lowerBound), range.upperBound) / tick).rounded() * tick
        // 78,30000000000001 : arrondi au millième.
        value = (snapped * 1000).rounded() / 1000
    }
}

/// Glissement horizontal seulement : un geste vertical commencé sur la vue fait défiler la page, sans rien changer.
struct HorizontalPan: UIGestureRecognizerRepresentable {
    struct Drag {
        let start: CGPoint
        let location: CGPoint
        let velocity: CGFloat

        var translation: CGFloat { location.x - start.x }
        /// Avec l'élan au lâcher.
        var predictedTranslation: CGFloat { translation + velocity * 0.2 }
    }

    let changed: (Drag) -> Void
    let ended: (Drag) -> Void

    init(changed: @escaping (Drag) -> Void, ended: @escaping (Drag) -> Void) {
        self.changed = changed
        self.ended = ended
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> HorizontalLock { HorizontalLock() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let point = context.converter.localLocation
        if recognizer.state == .began { context.coordinator.last = point }
        guard let start = context.coordinator.last else { return }
        let drag = Drag(start: start, location: point, velocity: recognizer.velocity(in: recognizer.view).x)
        switch recognizer.state {
        case .began, .changed: changed(drag)
        case .ended, .cancelled, .failed:
            ended(drag)
            context.coordinator.last = nil
        default: break
        }
    }
}

/// Refuse un glissement plutôt vertical : la page défile.
final class HorizontalLock: NSObject, UIGestureRecognizerDelegate {
    var last: CGPoint?

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
        let velocity = pan.velocity(in: pan.view)
        return abs(velocity.x) > abs(velocity.y)
    }
}
