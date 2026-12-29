import SwiftUI

/// Vol d'un article vers le panier : départ au dessin de la ligne, arrivée au panier de la barre.
@MainActor @Observable
final class BasketFlight {
    struct Food: Identifiable {
        let id = UUID()
        let art: String
        let from: CGRect
        let to: CGRect
    }

    private(set) var foods: [Food] = []
    /// Article arrivé : le panier sursaute.
    private(set) var landed = 0
    @ObservationIgnored var basket = CGRect.zero

    func launch(_ art: String, from frame: CGRect) {
        guard !UIAccessibility.isReduceMotionEnabled, frame != .zero, basket != .zero else {
            landed += 1
            return
        }
        foods.append(Food(art: art, from: frame, to: basket))
    }

    func land(_ food: Food) {
        foods.removeAll { $0.id == food.id }
        landed += 1
    }
}

/// Articles en vol, au-dessus de la page.
struct FlyingFoods: View {
    let flight: BasketFlight

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            ForEach(flight.foods) { food in
                FlyingFood(food: food, origin: origin) { flight.land(food) }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FlyingFood: View {
    let food: BasketFlight.Food
    let origin: CGPoint
    let land: () -> Void
    @State private var progress = 0.0

    var body: some View {
        FoodImage(food.art, size: food.from.width)
            .modifier(Arc(progress: progress, from: center(food.from), to: center(food.to)))
            .onAppear {
                withAnimation(.timingCurve(0.4, 0.1, 0.5, 1, duration: 0.62)) { progress = 1 } completion: { land() }
            }
    }

    private func center(_ rect: CGRect) -> CGPoint { CGPoint(x: rect.midX - origin.x, y: rect.midY - origin.y) }

    /// Cloche : l'article monte, retombe dans le panier en rapetissant.
    private struct Arc: ViewModifier, @MainActor Animatable {
        var progress: Double
        let from: CGPoint
        let to: CGPoint

        var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        func body(content: Content) -> some View {
            content
                .scaleEffect(1 + 0.25 * sin(progress * .pi) - 0.55 * progress)
                .rotationEffect(.degrees(progress * 50))
                .opacity(progress > 0.92 ? (1 - progress) / 0.08 : 1)
                .position(
                    x: from.x + (to.x - from.x) * progress,
                    y: from.y + (to.y - from.y) * progress * progress - 90 * sin(progress * .pi)
                )
        }
    }
}

/// Panier posé au-dessus de la barre : articles pris, reste à payer ; tout coché, « Valider les courses » ; validé, la date
/// et « Rouvrir ».
struct BasketBar: View {
    let progress: ShoppingProgress
    let validatedOn: String?
    let flight: BasketFlight
    let validate: () -> Void
    let reopen: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            basket
            if let validatedOn {
                validated(validatedOn)
            } else if progress.isFull {
                Button("Valider les courses", action: validate)
                    .buttonStyle(.market)
                    .accessibilityIdentifier("validateShopping")
            } else {
                advance
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .frame(minHeight: 68)
        .background(Theme.ink, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
        .floatingShadow()
        .frame(maxWidth: 560)
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .animation(Motion.snappy, value: progress.isFull)
        .animation(Motion.snappy, value: validatedOn)
        .sensoryFeedback(.impact(flexibility: .rigid), trigger: validatedOn) { old, new in old == nil && new != nil }
    }

    private var basket: some View {
        FoodImage("panier", size: 50)
            .keyframeAnimator(initialValue: CGSize(width: 1, height: 1), trigger: flight.landed) { content, scale in
                content.scaleEffect(reduceMotion ? CGSize(width: 1, height: 1) : scale, anchor: .bottom)
            } keyframes: { _ in
                KeyframeTrack(\.width) {
                    CubicKeyframe(1.16, duration: 0.1)
                    SpringKeyframe(1, duration: 0.35, spring: .bouncy)
                }
                KeyframeTrack(\.height) {
                    CubicKeyframe(0.86, duration: 0.1)
                    SpringKeyframe(1, duration: 0.35, spring: .bouncy)
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { flight.basket = $0 }
    }

    private var advance: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(progress.checked) sur \(progress.total) au panier")
                    .font(Theme.text(.body, .bold))
                    .foregroundStyle(Theme.paper)
                    .contentTransition(.numericText())
                if !typeSize.isAccessibilitySize {
                    MarketBar(
                        value: Double(progress.checked) / Double(max(progress.total, 1)), fill: Color(hex: 0x3B9157),
                        track: Theme.paper.opacity(0.22), height: 6
                    )
                }
            }
            VStack(alignment: .trailing, spacing: 0) {
                Text("Reste").font(Theme.text(.footnote)).foregroundStyle(Theme.paper.opacity(0.8))
                Text(Format.cost(progress.remaining))
                    .font(Theme.display(21, .heavy, relativeTo: .title3))
                    .foregroundStyle(Theme.paper)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .fixedSize()
            .padding(.trailing, 12)
        }
        .animation(Motion.snappy, value: progress)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("remainingCost")
    }

    private func validated(_ day: String) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Courses validées").font(Theme.text(.body, .bold)).foregroundStyle(Theme.paper)
                Text(verbatim: day).font(Theme.text(.footnote)).foregroundStyle(Theme.paper.opacity(0.8))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button("Rouvrir", action: reopen)
                .font(Theme.text(.subheadline, .bold))
                .foregroundStyle(Theme.paper)
                .padding(.horizontal, 18)
                .frame(minHeight: 46)
                .background(Theme.paper.opacity(0.18), in: Capsule())
                .contentShape(Capsule())
                .buttonStyle(SpringPressStyle())
                .accessibilityIdentifier("reopenShopping")
        }
    }
}
