import ShreddishCore
import SwiftUI

/// Mode cuisine : pile de cartes, une étape à la fois en grand, au doigt ou aux boutons ; écran gardé allumé.
struct CookingModeView: View {
    let steps: [String]
    var foods: [IngredientDTO] = []
    let title: String
    let start: Int
    /// Étapes passées, cochées dans la frise au retour.
    let onClose: (Set<Int>) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrolledStep: Int?
    @State private var step = 0

    var body: some View {
        let index = min(step, max(steps.count - 1, 0))
        VStack(spacing: 18) {
            header(index)
            cards
            HStack(spacing: 10) {
                RoundButton("Précédente", icon: "left", side: 62) { go(to: index - 1) }
                    .disabled(index == 0)
                    .opacity(index == 0 ? 0.45 : 1)
                Button(index == steps.count - 1 ? "Terminé" : "Étape suivante") {
                    if index == steps.count - 1 { close(upTo: steps.count) } else { go(to: index + 1) }
                }
                .buttonStyle(.market(.tinted(Theme.action)))
                .accessibilityIdentifier("nextStep")
            }
        }
        .padding(20)
        // iPad : étape en grand dans une colonne centrée, pas sur toute la largeur.
        .readableWidth(760)
        .background(Theme.protein.soft.ignoresSafeArea())
        .motion(value: step)
        .sensoryFeedback(.selection, trigger: step)
        .onAppear {
            step = start
            scrolledStep = start
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func header(_ index: Int) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 9) {
                Text(title.isEmpty ? String(localized: "Mode cuisine") : title)
                    .font(Theme.text(.subheadline, .bold)).foregroundStyle(Theme.action.ink).lineLimit(1)
                HStack(spacing: 5) {
                    ForEach(steps.indices, id: \.self) { dot in
                        Capsule().fill(Theme.action.ink.opacity(dot <= index ? 1 : 0.25)).frame(height: 7)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Étape \(index + 1) sur \(steps.count)")
            }
            RoundButton("Fermer", icon: "x", side: 50) { close(upTo: index) }
                .accessibilityIdentifier("closeCookingMode")
        }
    }

    private var cards: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 14) {
                ForEach(steps.indices, id: \.self) { position in
                    card(position)
                        .containerRelativeFrame(.horizontal) { width, _ in width - 40 }
                        .scrollTransition(.interactive) { view, phase in
                            view.rotationEffect(.degrees(reduceMotion ? 0 : phase.value * 3), anchor: .bottom)
                                .scaleEffect(reduceMotion || phase.isIdentity ? 1 : 0.94)
                        }
                        .id(position)
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $scrolledStep)
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .padding(.horizontal, -20)
        .onChange(of: scrolledStep) { _, new in step = new ?? 0 }
        .accessibilityIdentifier("currentStep")
    }

    private func card(_ position: Int) -> some View {
        let arts = FoodArt.cited(in: steps[position], ingredients: foods)
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(verbatim: "\(position + 1)")
                    .font(Theme.display(72, .heavy, relativeTo: .largeTitle)).foregroundStyle(Theme.action.ink)
                    .accessibilityHidden(true)
                HStack(spacing: 18) {
                    ForEach(arts + (arts.count < 2 ? ["casserole"] : []), id: \.self) { FoodImage($0, size: 118) }
                }
                .frame(maxWidth: .infinity)
                .modifier(Bob())
                Text(steps[position])
                    .font(Theme.display(30, .bold, relativeTo: .title)).tracking(-0.5)
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(26)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 36, style: .continuous))
        .marketShadow()
    }

    private func go(to target: Int) {
        guard steps.indices.contains(target) else { return }
        withAnimation(Motion.snappy) { scrolledStep = target }
    }

    /// Étapes avant `upTo` comptées comme faites.
    private func close(upTo: Int) {
        onClose(Set(0..<min(upTo, steps.count)))
        dismiss()
    }
}
