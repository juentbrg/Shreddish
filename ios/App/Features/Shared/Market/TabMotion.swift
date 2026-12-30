import SwiftUI
import UIKit

// Mouvement de la barre d'onglets, confié au moteur d'affichage du système : la pastille glisse et le dessin rebondit sans à-coup,
// même pendant que la page qui arrive se construit.

/// Changement d'onglet : celui quitté, et son rang (chaque page ne le rejoue qu'une fois).
struct TabArrival: Equatable {
    let from: AppModel.Tab
    let count: Int
}

/// Élément d'une barre : rejoue le dernier changement d'onglet quand sa page arrive à l'écran.
private class ArrivingView: UIView {
    var arrival: (() -> TabArrival)?
    private var played = 0

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, let last = arrival?(), last.count != played else { return }
        played = last.count
        arrived()
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        layoutIfNeeded()
        play(from: last.from)
    }

    func arrived() {}
    func play(from tab: AppModel.Tab) {}
}

/// Pastille de la couleur de la page, sous l'onglet choisi.
struct TabPill: UIViewRepresentable {
    let tab: AppModel.Tab
    let arrival: (() -> TabArrival)?

    func makeUIView(context: Context) -> UIView { PillView(tab: tab) }

    func updateUIView(_ view: UIView, context: Context) { (view as? PillView)?.arrival = arrival }

    private final class PillView: ArrivingView {
        private let tab: AppModel.Tab
        private let pill = UIView()

        init(tab: AppModel.Tab) {
            self.tab = tab
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            pill.layer.cornerCurve = .continuous
            addSubview(pill)
            show(tab)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            show(tab)
        }

        private func show(_ tab: AppModel.Tab) {
            let tabs = AppModel.Tab.allCases, width = bounds.width / CGFloat(tabs.count)
            pill.bounds = CGRect(x: 0, y: 0, width: width, height: bounds.height)
            pill.center = CGPoint(x: width * (CGFloat(tabs.firstIndex(of: tab) ?? 0) + 0.5), y: bounds.midY)
            pill.layer.cornerRadius = min(width, bounds.height) / 2
            pill.backgroundColor = UIColor(tab.palette.soft)
        }

        override func play(from start: AppModel.Tab) {
            UIView.performWithoutAnimation { show(start) }
            // Rebond de même ampleur quel que soit le trajet : jamais hors de la barre.
            let tabs = AppModel.Tab.allCases, steps = abs((tabs.firstIndex(of: tab) ?? 0) - (tabs.firstIndex(of: start) ?? 0))
            UIView.animate(springDuration: 0.5, bounce: 0.3 / CGFloat(max(1, steps)), options: .allowUserInteraction) { self.show(self.tab) }
        }

        override func arrived() { UISelectionFeedbackGenerator(view: self).selectionChanged() }
    }
}

/// Dessin d'un onglet : grandit avec rebond une fois choisi.
struct TabArt: UIViewRepresentable {
    let tab: AppModel.Tab
    let size: CGFloat
    let isOn: Bool
    let arrival: (() -> TabArrival)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeUIView(context: Context) -> UIView { ArtView(tab: tab, isOn: isOn) }

    func updateUIView(_ view: UIView, context: Context) {
        guard let view = view as? ArtView else { return }
        view.arrival = arrival
        view.turn(isOn, animated: !reduceMotion)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? { CGSize(width: size, height: size) }

    private final class ArtView: ArrivingView {
        private let tab: AppModel.Tab
        private var isOn: Bool
        private let image: UIImageView

        init(tab: AppModel.Tab, isOn: Bool) {
            self.tab = tab
            self.isOn = isOn
            image = UIImageView()
            super.init(frame: .zero)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            image.contentMode = .scaleAspectFit
            // Posé sur sa base : il grandit vers le haut.
            image.layer.anchorPoint = CGPoint(x: 0.5, y: 1)
            addSubview(image)
            show(isOn)
        }

        @available(*, unavailable) required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            // Tracé à sa plus grande taille : net une fois choisi.
            image.image = Drawings.image("Food/\(tab.art)", side: bounds.width * 1.14, scale: max(1, traitCollection.displayScale))
            image.bounds = CGRect(origin: .zero, size: bounds.size)
            image.center = CGPoint(x: bounds.midX, y: bounds.maxY)
        }

        private func show(_ isOn: Bool) {
            let scale = isOn ? 1.14 : 0.94
            image.transform = CGAffineTransform(scaleX: scale, y: scale)
        }

        /// Choix changé sur place (barre latérale).
        func turn(_ isOn: Bool, animated: Bool) {
            guard isOn != self.isOn else { return }
            self.isOn = isOn
            if animated, window != nil { bounce() } else { show(isOn) }
        }

        override func play(from start: AppModel.Tab) {
            guard isOn || tab == start else { return }
            UIView.performWithoutAnimation { show(!isOn) }
            bounce()
        }

        private func bounce() {
            UIView.animate(springDuration: 0.45, bounce: 0.5, options: .allowUserInteraction) { self.show(self.isOn) }
        }
    }
}
