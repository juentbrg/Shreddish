import SwiftUI

/// Retour visuel d'une action réussie (repas mangé, article coché) : anneau qui s'ouvre et éclats qui
/// partent autour du symbole. Monté seulement le temps de l'animation (rien de plus sur chaque ligne au
/// repos). Aucun effet avec « Réduire les animations » (spec 017, FR-1713).
private struct ActionBurst: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let trigger: Int
    let color: Color
    /// Rayon de départ des éclats, en points (moitié de la taille du symbole).
    let radius: CGFloat
    /// Déclencheur en cours de lecture ; `nil` au repos.
    @State private var playing: Int?

    func body(content: Content) -> some View {
        content
            .overlay {
                if let playing, !reduceMotion {
                    BurstShape(color: color, radius: radius)
                        .id(playing)
                        .allowsHitTesting(false)
                }
            }
            .onChange(of: trigger) { _, new in
                playing = new
                Task {
                    try? await Task.sleep(for: .milliseconds(700))
                    if playing == new { playing = nil }
                }
            }
    }
}

/// Anneau et huit éclats, joués une fois à l'apparition.
private struct BurstShape: View {
    let color: Color
    let radius: CGFloat
    @State private var tick = 0

    private struct Frame {
        var ring: CGFloat = 0
        var ringOpacity: Double = 0
        var spread: CGFloat = 0
        var sparkOpacity: Double = 0
    }

    var body: some View {
        let radius = radius
        let color = color
        Color.clear
            .keyframeAnimator(initialValue: Frame(), trigger: tick) { view, frame in
                view.overlay {
                    ZStack {
                        Circle()
                            .stroke(color, lineWidth: 2.5 * (1 - frame.ring / 2))
                            .scaleEffect(0.6 + frame.ring)
                            .opacity(frame.ringOpacity)
                        ForEach(0..<8, id: \.self) { index in
                            Capsule()
                                .fill(color)
                                .frame(width: 3, height: 7)
                                .offset(y: -(radius + frame.spread))
                                .rotationEffect(.degrees(Double(index) * 45 + 22.5))
                                .opacity(frame.sparkOpacity)
                        }
                    }
                    .frame(width: radius * 2, height: radius * 2)
                }
            } keyframes: { _ in
                KeyframeTrack(\.ring) {
                    LinearKeyframe(0, duration: 0.01)
                    SpringKeyframe(1, duration: 0.45, spring: .snappy)
                }
                KeyframeTrack(\.ringOpacity) {
                    LinearKeyframe(0.9, duration: 0.01)
                    LinearKeyframe(0, duration: 0.45)
                }
                KeyframeTrack(\.spread) {
                    LinearKeyframe(0, duration: 0.05)
                    SpringKeyframe(radius * 0.9, duration: 0.5, spring: .bouncy)
                }
                KeyframeTrack(\.sparkOpacity) {
                    LinearKeyframe(0, duration: 0.05)
                    LinearKeyframe(1, duration: 0.08)
                    LinearKeyframe(1, duration: 0.17)
                    LinearKeyframe(0, duration: 0.3)
                }
            }
            .onAppear { tick += 1 }
    }
}

/// Symbole qui « saute » à l'action : gonfle puis revient avec un ressort.
private struct ActionPop: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let trigger: Int

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.keyframeAnimator(initialValue: 1.0, trigger: trigger) { view, scale in
                view.scaleEffect(scale)
            } keyframes: { _ in
                KeyframeTrack {
                    SpringKeyframe(0.7, duration: 0.1, spring: .snappy)
                    SpringKeyframe(1.25, duration: 0.18, spring: .snappy)
                    SpringKeyframe(1, duration: 0.35, spring: .bouncy)
                }
            }
        }
    }
}

/// Petit refus : symbole qui secoue la tête (repas sauté).
private struct ActionShake: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let trigger: Int

    func body(content: Content) -> some View {
        if reduceMotion {
            content
        } else {
            content.keyframeAnimator(initialValue: 0.0, trigger: trigger) { view, angle in
                view.rotationEffect(.degrees(angle))
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(-14, duration: 0.06)
                    LinearKeyframe(12, duration: 0.08)
                    LinearKeyframe(-8, duration: 0.08)
                    LinearKeyframe(5, duration: 0.07)
                    SpringKeyframe(0, duration: 0.2, spring: .snappy)
                }
            }
        }
    }
}

extension View {
    /// Anneau et éclats autour du symbole à chaque incrément de `trigger`.
    func actionBurst(_ trigger: Int, color: Color, radius: CGFloat = 16) -> some View {
        modifier(ActionBurst(trigger: trigger, color: color, radius: radius))
    }

    /// Symbole qui saute à chaque incrément de `trigger`.
    func actionPop(_ trigger: Int) -> some View { modifier(ActionPop(trigger: trigger)) }

    /// Symbole qui secoue à chaque incrément de `trigger`.
    func actionShake(_ trigger: Int) -> some View { modifier(ActionShake(trigger: trigger)) }
}
