import SwiftUI

// Motion design : arrivée douce des cartes, chiffres qui défilent, jauges qui se remplissent sur place,
// appui qui s'enfonce. Tout est coupé par « Réduire les animations » (spec 017, FR-1713).

/// Carte qui apparaît en fondu en montant à peine, décalée selon son rang (sans mise à l'échelle :
/// rien ne bouge à l'intérieur).
private struct CascadeIn: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let index: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        let hidden = !reduceMotion && !shown
        content
            .opacity(hidden ? 0 : 1)
            .offset(y: hidden ? 10 : 0)
            .onAppear {
                guard !reduceMotion, !shown else { return }
                withAnimation(.easeOut(duration: 0.35).delay(Double(min(index, 8)) * 0.04)) { shown = true }
            }
    }
}

/// Chiffre qui défile quand sa valeur change (kcal, macros, ticket).
private struct RollingNumber: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let value: Double

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content
                .contentTransition(.numericText(value: value))
                .animation(.spring(duration: 0.5, bounce: 0.15), value: value)
        }
    }
}

extension View {
    /// Arrivée en fondu ; `index` : rang dans la liste.
    func cascadeIn(_ index: Int) -> some View { modifier(CascadeIn(index: index)) }

    /// Chiffre animé quand il change.
    func rollingNumber(_ value: Double) -> some View { modifier(RollingNumber(value: value)) }
}

/// Carte ou bouton qui s'enfonce au toucher.
struct PressableStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

/// Remplissage d'une jauge dans son cadre (déjà posé) : part de zéro à l'apparition, puis suit la valeur.
/// Seule la largeur du remplissage s'anime, par un état explicite : la barre ne se déplace jamais.
struct FillingBar: View {
    /// Part remplie, 0 à 1.
    let fraction: Double
    let fill: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double = 0

    var body: some View {
        GeometryReader { proxy in
            Capsule()
                .fill(fill)
                .frame(width: proxy.size.width * (reduceMotion ? fraction : shown))
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 0.7).delay(0.15)) { shown = fraction }
        }
        .onChange(of: fraction) { _, new in
            withAnimation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.15)) { shown = new }
        }
    }
}
