import SwiftUI
import UIKit

/// Thème choisi dans les réglages : celui de l'iPhone par défaut, ou clair / sombre forcé.
enum AppAppearance: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    static let storageKey = "appearance"

    var id: Self { self }

    var label: LocalizedStringKey {
        switch self {
        case .system: "Automatique"
        case .light: "Clair"
        case .dark: "Sombre"
        }
    }

    /// Pour SwiftUI ; `nil` : thème de l'iPhone.
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    private var style: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    /// Appliqué aux fenêtres (feuilles et barres UIKit comprises) ; `.preferredColorScheme(nil)` ne revient pas
    /// toujours au thème de l'iPhone.
    @MainActor
    func apply() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            // Fenêtre inchangée si déjà au bon style : réassigner relance le rendu des barres (grands titres).
            for window in scene.windows where window.overrideUserInterfaceStyle != style {
                window.overrideUserInterfaceStyle = style
            }
        }
    }
}
