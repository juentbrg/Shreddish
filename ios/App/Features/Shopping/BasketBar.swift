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

extension EnvironmentValues {
    /// Courses ouvertes : les articles cochés volent vers le panier de l'onglet.
    @Entry var basketFlight: BasketFlight?
}

/// Panier de l'onglet Courses : point d'arrivée des articles, sursaute à chacun.
struct BasketLanding: ViewModifier {
    let isBasket: Bool
    @Environment(\.basketFlight) private var flight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if isBasket, let flight {
            content
                .keyframeAnimator(initialValue: CGSize(width: 1, height: 1), trigger: flight.landed) { view, scale in
                    view.scaleEffect(reduceMotion ? CGSize(width: 1, height: 1) : scale, anchor: .bottom)
                } keyframes: { _ in
                    KeyframeTrack(\.width) {
                        CubicKeyframe(1.24, duration: 0.1)
                        SpringKeyframe(1, duration: 0.35, spring: .bouncy)
                    }
                    KeyframeTrack(\.height) {
                        CubicKeyframe(0.8, duration: 0.1)
                        SpringKeyframe(1, duration: 0.35, spring: .bouncy)
                    }
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { flight.basket = $0 }
        } else {
            content
        }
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

/// Panier posé sur le comptoir, au-dessus des onglets : articles pris, reste à payer ; tout coché, « Valider les courses » ; validé, la date
/// et « Rouvrir ».
struct BasketBar: View {
    let progress: ShoppingProgress
    let validatedOn: String?
    let validate: () -> Void
    let reopen: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.hasSideRail) private var hasSideRail

    var body: some View {
        HStack(spacing: 12) {
            // Barre latérale : l'onglet est loin, le panier est posé ici.
            if hasSideRail { FoodImage("panier", size: 44).modifier(BasketLanding(isBasket: true)) }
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
        .padding(.horizontal, hasSideRail ? 18 : 22)
        .padding(.vertical, hasSideRail ? 12 : 0)
        .frame(minHeight: 46)
        .background {
            if hasSideRail { RoundedRectangle(cornerRadius: 30, style: .continuous).fill(Theme.card).floatingShadow() }
        }
        .frame(maxWidth: 560)
        .padding(.top, hasSideRail ? 8 : 14)
        .padding(.bottom, hasSideRail ? 14 : 0)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .animation(Motion.snappy, value: progress.isFull)
        .animation(Motion.snappy, value: validatedOn)
        .sensoryFeedback(.impact(flexibility: .rigid), trigger: validatedOn) { old, new in old == nil && new != nil }
    }

    private var advance: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("\(progress.checked) sur \(progress.total) au panier")
                    .font(Theme.text(.body, .bold))
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.numericText())
                if !typeSize.isAccessibilitySize {
                    MarketBar(
                        value: Double(progress.checked) / Double(max(progress.total, 1)), fill: Theme.leaf.bar, height: 6
                    )
                }
            }
            VStack(alignment: .trailing, spacing: 0) {
                Text("Reste").font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                Text(Format.cost(progress.remaining))
                    .font(Theme.display(21, .heavy, relativeTo: .title3))
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .fixedSize()
        }
        .animation(Motion.snappy, value: progress)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("remainingCost")
    }

    private func validated(_ day: String) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Courses validées").font(Theme.text(.body, .bold)).foregroundStyle(Theme.ink)
                Text(verbatim: day).font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button("Rouvrir", action: reopen)
                .buttonStyle(.market(.calm, small: true, hugging: true))
                .accessibilityIdentifier("reopenShopping")
        }
    }
}
