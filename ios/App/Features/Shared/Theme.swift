import ShreddishCore
import SwiftUI
import UIKit

extension Theme {
    /// Largeur maximale du contenu (cartes, listes) sur grand écran.
    static let readableWidth: CGFloat = 640

    // MARK: Polices

    static func display(_ size: CGFloat, _ weight: Font.Weight = .heavy, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom("Bricolage Grotesque", size: size, relativeTo: style).weight(weight)
    }

    /// Taille de base du style à la taille de texte standard : `relativeTo` l'agrandit ensuite une seule fois
    /// selon le réglage de l'utilisateur (Dynamic Type, spec 017, FR-1713).
    static func text(_ style: Font.TextStyle = .body, _ weight: Font.Weight = .regular) -> Font {
        .custom("DM Sans", size: baseSizes.size(for: style), relativeTo: style).weight(weight)
    }

    /// Tailles de base des styles, lues une fois (appelé des centaines de fois par affichage).
    private static let baseSizes = TextStyleSizes()

    /// Navigation et barre d'onglets aux couleurs et polices du thème.
    @MainActor
    static func applyAppearance() {
        let navigation = UINavigationBarAppearance()
        navigation.configureWithDefaultBackground()
        navigation.largeTitleTextAttributes = [
            .font: uiFont("BricolageGrotesque-96ptExtraBold_ExtraBold", size: 34, style: .largeTitle, maximum: 48),
        ]
        navigation.titleTextAttributes = [
            .font: uiFont("BricolageGrotesque-96ptExtraBold_Bold", size: 17, style: .headline, maximum: 28),
        ]
        UINavigationBar.appearance().standardAppearance = navigation
        // Contrôles segmentés sur petit écran (« Prise de masse », « Recomposition ») : texte réduit plutôt que tronqué.
        let segmentLabel = UILabel.appearance(whenContainedInInstancesOf: [UISegmentedControl.self])
        segmentLabel.adjustsFontSizeToFitWidth = true
        segmentLabel.minimumScaleFactor = 0.7
        // Libellés des contrôles segmentés agrandis avec la taille de texte (13 pt par défaut, fixes sinon), S-23.
        let segment = UISegmentedControl.appearance()
        for (state, weight) in [(UIControl.State.normal, UIFont.Weight.medium), (.selected, .semibold)] {
            let font = UIFontMetrics(forTextStyle: .footnote).scaledFont(
                for: .systemFont(ofSize: 13, weight: weight), maximumPointSize: 24)
            segment.setTitleTextAttributes([.font: font], for: state)
        }
    }

    /// Instance nommée de la police variable (nom PostScript), repli sur la police système ; agrandie selon la
    /// taille de texte jusqu'à `maximum`, titres non tronqués (spec 032 S-23). Lue au lancement : un changement
    /// en cours d'usage s'applique aux titres au prochain lancement, le contenu suit tout de suite.
    private static func uiFont(_ name: String, size: CGFloat, style: UIFont.TextStyle, maximum: CGFloat) -> UIFont {
        let font = UIFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: .bold)
        return UIFontMetrics(forTextStyle: style).scaledFont(for: font, maximumPointSize: maximum)
    }
}

extension Font.TextStyle {
    var uiKit: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}

// MARK: - Composants

extension View {
    /// Carte blanche arrondie sur fond papier.
    func card(padding: CGFloat = 14, radius: CGFloat = 20) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

extension MealType {
    /// Fond et encre de l'icône du repas.
    var tileColors: (background: Color, ink: Color) {
        switch self {
        case .breakfast: (Theme.carbs.soft, Theme.carbs.ink)
        case .lunch: (Theme.successSoft, Theme.success)
        case .snack: (Theme.protein.soft, Theme.protein.ink)
        case .dinner: (Theme.plum.soft, Theme.plum.ink)
        }
    }
}

extension Aisle {
    /// Pastille de couleur du rayon.
    var dotColor: Color {
        switch self {
        case .fruitsLegumes: Color(light: 0xD9A441, dark: 0xE9C27A)
        case .viandePoisson: Theme.radish
        case .cremerie: Color(light: 0x4E7BA6, dark: 0x8DB4DA)
        case .epicerie: Theme.wheatInk
        case .surgeles: Color(light: 0x3E8FB0, dark: 0x7CC3DE)
        case .boulangerie: Color(light: 0xB07A2E, dark: 0xDDAA62)
        case .autre: Theme.muted
        }
    }
}

// MARK: - Listes

extension View {
    /// Titre d'une feuille entre deux boutons texte : une ligne, réduite si besoin (« Ajouter au stock » entier).
    func sheetTitle(_ title: LocalizedStringKey) -> some View {
        navigationTitle(title).toolbar { SheetTitle(text: Text(title)) }
    }

    /// Texte déjà traduit (variable). Moins prioritaire qu'une clé : un littéral passe par le catalogue (QA 2026-12-14,
    /// titres de feuille restés en français en allemand).
    @_disfavoredOverload
    func sheetTitle(_ title: String) -> some View {
        navigationTitle(title).toolbar { SheetTitle(text: Text(title)) }
    }
}

private struct SheetTitle: ToolbarContent {
    let text: Text

    var body: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            // Deux lignes au plus, réduit ensuite : jamais coupé (« Zum Vorrat hinzufügen » entre deux boutons texte).
            text
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// « Prix : estimation France », affichée seulement hors France (spec 017, FR-1712).
struct FrancePriceNote: View {
    var body: some View {
        if Format.pricesAreForeign {
            Label("Prix : estimation France", systemImage: "info.circle")
                .font(Theme.text(.caption))
                .foregroundStyle(Theme.muted)
                .accessibilityIdentifier("francePriceNote")
        }
    }
}

// MARK: - Mouvement

/// « Réduire les animations » (spec 017, FR-1713) : déplacements supprimés, fondus gardés.
@MainActor
enum Motion {
    static var isReduced: Bool { UIAccessibility.isReduceMotionEnabled }
    /// Pour `withAnimation` : `nil` (changement immédiat) si l'utilisateur réduit les animations.
    static var snappy: Animation? { UIAccessibility.isReduceMotionEnabled ? nil : .snappy }
    /// Apparition par le bas, simple fondu si les animations sont réduites.
    static var riseIn: AnyTransition {
        UIAccessibility.isReduceMotionEnabled ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }
}

private struct MotionAnimation<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let animation: Animation
    let value: Value

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? nil : animation, value: value)
    }
}

extension View {
    /// `.animation(_:value:)` désactivée quand « Réduire les animations » est actif.
    func motion(_ animation: Animation = .snappy, value: some Equatable) -> some View {
        modifier(MotionAnimation(animation: animation, value: value))
    }
}

/// Taille de chaque style de texte à la taille standard, mémorisée (sûr entre fils).
private final class TextStyleSizes: @unchecked Sendable {
    private let lock = NSLock()
    private var sizes: [Font.TextStyle: CGFloat] = [:]
    private let standard = UITraitCollection(preferredContentSizeCategory: .large)

    func size(for style: Font.TextStyle) -> CGFloat {
        lock.withLock {
            if let size = sizes[style] { return size }
            let size = UIFont.preferredFont(forTextStyle: style.uiKit, compatibleWith: standard).pointSize
            sizes[style] = size
            return size
        }
    }
}
