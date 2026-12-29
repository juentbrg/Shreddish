import ShreddishCore
import SwiftUI
import UIKit

/// Direction de design « Marché » : papier crème, vert sapin, tomate ; Bricolage Grotesque pour les
/// titres, DM Sans pour le texte (polices OFL embarquées). Variantes sombres pour le mode nuit.
enum Theme {
    /// Largeur maximale du contenu (cartes, listes) sur grand écran.
    static let readableWidth: CGFloat = 640

    // MARK: Couleurs

    static let paper = Color(light: 0xF5F1E8, dark: 0x131514)
    static let card = Color(light: 0xFFFFFF, dark: 0x1F2220)
    static let ink = Color(light: 0x1E2A22, dark: 0xEFEEEA)
    static let muted = Color(light: 0x4F5B53, dark: 0xAEB2AE)
    static let line = Color(light: 0xE9E2D4, dark: 0x2C2F2D)
    static let tomato = Color(light: 0xC8461F, dark: 0xF08A63)
    static let tomatoSoft = Color(light: 0xF7DCD2, dark: 0x45281E)
    /// Texte d'alerte sur fond `tomatoSoft` : contraste AA (spec 017, FR-1713).
    static let tomatoInk = Color(light: 0x9A3214, dark: 0xF7B094)
    static let wheat = Color(light: 0xF3E3C3, dark: 0x40341C)
    static let wheatInk = Color(light: 0x8A5A12, dark: 0xE9C27A)
    static let sky = Color(light: 0xDCE6F0, dark: 0x1F2E3D)

    // « Couleurs du marché » : tomate en couleur de marque (sélection, actions), vert réservé au
    // « réussi / dans la cible », une teinte par macro et par moment du repas.
    static let accent = Color(light: 0xB9471F, dark: 0xF08A63)
    static let onAccent = Color(light: 0xFFF8F0, dark: 0x1E0F08)
    static let success = Color(light: 0x1D5536, dark: 0x8ED1A8)
    static let successSoft = Color(light: 0xDDEFE2, dark: 0x22382A)
    static let protein = MacroPalette(
        soft: Color(light: 0xFBE3D9, dark: 0x3A2420), ink: Color(light: 0x8E2E12, dark: 0xF7B094),
        bar: Color(light: 0xD9532B, dark: 0xF08A63)
    )
    static let carbs = MacroPalette(
        soft: Color(light: 0xFCEFCF, dark: 0x3A3020), ink: Color(light: 0x7A5205, dark: 0xE9C27A),
        bar: Color(light: 0xE0A021, dark: 0xE9C27A)
    )
    static let fat = MacroPalette(
        soft: Color(light: 0xDEE8F5, dark: 0x1F2E3D), ink: Color(light: 0x234C7E, dark: 0xA9C9F2),
        bar: Color(light: 0x4A7FC1, dark: 0x8FB8EC)
    )
    static let plum = MacroPalette(
        soft: Color(light: 0xEBE3F6, dark: 0x2E2540), ink: Color(light: 0x5B3E86, dark: 0xC4AEEA),
        bar: Color(light: 0x7B5BB0, dark: 0xC4AEEA)
    )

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

/// Trio de teintes d'une catégorie : fond doux, texte lisible dessus, barre de progression.
struct MacroPalette: Sendable {
    let soft: Color
    let ink: Color
    let bar: Color

    /// Comparée pour animer un changement de teinte.
    var key: Int { soft.hashValue }
}

extension Color {
    /// Couleur claire / sombre depuis deux valeurs hexadécimales.
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1
        )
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

    /// Liste ou formulaire sur fond papier, lignes en cartes.
    /// Liste aux couleurs de l'app : sections en cartes arrondies avec marges, fond papier.
    func themedList() -> some View {
        listStyle(.insetGrouped)
            .listSectionSpacing(14)
            .scrollContentBackground(.hidden)
            .background(Theme.paper)
            .modifier(ReadableMargins(minimum: 20))
    }

    /// Écran défilant sur fond papier ; `columns` : contenu plus large sur une grande fenêtre (`SideColumns`, grilles).
    func paperBackground(columns: Bool = false) -> some View {
        background(Theme.paper.ignoresSafeArea())
            .modifier(ReadableMargins(columns: columns))
    }
}

/// Largeur de lecture : sur un grand écran (iPhone Duo ouvert, iPad), contenu défilant centré dans une colonne de
/// `Theme.readableWidth` ; sans effet sur un iPhone classique. Suit les changements de taille de la fenêtre.
struct ReadableMargins: ViewModifier {
    /// Marge minimale (listes : 20 pt, comme les cartes des écrans défilants).
    var minimum: CGFloat = 0
    /// Écran sur deux colonnes quand la fenêtre est assez large.
    var columns = false
    @State private var margin: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, max(margin, minimum), for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                margin = max(0, (width - Theme.contentWidth(in: width, columns: columns)) / 2)
            }
    }
}

/// Titre de section dans un écran défilant.
struct SectionTitle: View {
    /// Clé traduite : une `String` passée à `Text` s'affichait telle quelle (« Au menu » en allemand).
    let title: LocalizedStringKey
    var trailing: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(Theme.display(20, .bold, relativeTo: .title3))
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            if let trailing {
                Text(LocalizedStringKey(trailing))
                    .font(Theme.text(.footnote))
                    .foregroundStyle(Theme.muted)
            }
        }
    }
}

/// Pastille d'information (durée, coût, kcal).
struct InfoPill: View {
    let text: String
    var background = Theme.card
    var bold = true

    var body: some View {
        Text(text)
            .font(Theme.text(.footnote, bold ? .semibold : .regular))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(background, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Bouton plein, arrondi.
struct PillButtonStyle: ButtonStyle {
    var prominent = true
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.text(.body, prominent ? .bold : .semibold))
            // Désactivé (génération en cours, formulaire incomplet) : gris lisible, texte secondaire sur fond neutre.
            .foregroundStyle(!isEnabled ? Theme.muted : prominent ? Theme.onAccent : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 16)
            .background(!isEnabled ? (prominent ? Theme.ink.opacity(0.08) : Theme.card) : prominent ? Theme.accent : Theme.card, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.35), value: configuration.isPressed)
    }
}

/// Petit bouton en ligne (à côté d'un champ, dans une ligne de liste).
struct CompactButtonStyle: ButtonStyle {
    var prominent = true
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.text(.subheadline, .semibold))
            .foregroundStyle(prominent ? Theme.onAccent : Theme.ink)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(prominent ? Theme.accent : Theme.paper, in: Capsule())
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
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
        case .viandePoisson: Theme.tomato
        case .cremerie: Color(light: 0x4E7BA6, dark: 0x8DB4DA)
        case .epicerie: Theme.wheatInk
        case .surgeles: Color(light: 0x3E8FB0, dark: 0x7CC3DE)
        case .boulangerie: Color(light: 0xB07A2E, dark: 0xDDAA62)
        case .autre: Theme.muted
        }
    }
}

/// Icône carrée d'un repas.
struct MealTile: View {
    let type: MealType
    var size: CGFloat = 52

    var body: some View {
        let colors = type.tileColors
        Image(systemName: type.symbol)
            .font(.system(size: size * 0.42, weight: .medium))
            .foregroundStyle(colors.ink)
            .frame(width: size, height: size)
            .background(colors.background, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

// MARK: - Listes

/// Titre de section de liste : petites capitales grises, comme les groupes des réglages.
struct ListHeader<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .font(Theme.text(.footnote, .bold))
            .foregroundStyle(Theme.muted)
            .textCase(.uppercase)
            .accessibilityAddTraits(.isHeader)
    }
}

/// En-tête d'une sous-page : icône de couleur, état en une ligne, explication. Première section d'une liste.
struct PageHero: View {
    let symbol: String
    let tint: Color
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(tint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(Theme.display(19, .bold, relativeTo: .headline))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(message)
                    .font(Theme.text(.footnote))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// Note sous une section de liste : petite, grise.
struct ListFooter<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .font(Theme.text(.footnote))
            .foregroundStyle(Theme.muted)
    }
}

/// `Section("Titre")` au style de l'app.
struct ThemedSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        Section {
            content
        } header: {
            ListHeader { Text(LocalizedStringKey(title)) }
        }
    }
}

/// Barre des feuilles, règle unique (QA 2026-12-14) : « Annuler » (saisie) ou « Fermer » (consultation) en texte à
/// gauche, titre centré (`sheetTitle`, réduit plutôt que coupé), action en texte à droite (`SheetConfirmLabel`).
struct SheetCancelButton: View {
    var title: LocalizedStringKey = "Annuler"
    let action: () -> Void

    var body: some View {
        Button(title, role: .cancel, action: action)
    }
}

/// Validation d'une feuille de saisie : texte en gras couleur de l'app (gris si désactivé).
struct SheetConfirmLabel: View {
    let title: LocalizedStringKey
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Text(title)
            .fontWeight(.semibold)
            .foregroundStyle(isEnabled ? Theme.accent : Theme.muted)
    }
}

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

/// Titre d'un `ContentUnavailableView` : pictogramme couleur de l'app, comme `EmptyState` (une seule couleur partout).
struct EmptyLabel: View {
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        Label {
            Text(title)
        } icon: {
            Image(systemName: systemImage).foregroundStyle(Theme.accent)
        }
    }
}

/// Choix en segments quand tous les libellés tiennent en entier, sinon menu : jamais de segment tronqué
/// (« Abwechs… » en allemand, filtres en anglais, grande police). Tailles d'accessibilité : menu, car le contrôle
/// segmenté ne grossit pas avec Dynamic Type.
struct FittingPicker<Selection: Hashable, Content: View>: View {
    let title: LocalizedStringKey
    @Binding var selection: Selection
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            menu
        } else {
            ViewThatFits(in: .horizontal) {
                Picker(title, selection: $selection, content: content)
                    .pickerStyle(.segmented)
                menu
            }
        }
    }

    private var menu: some View {
        Picker(title, selection: $selection, content: content)
            .pickerStyle(.menu)
            .tint(Theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Compteur : libellé à côté des boutons s'il tient sur une ligne, sinon au-dessus d'eux (très grande taille),
/// jamais un mot coupé (« préparatio/n »).
struct FittingStepper<Value: Strideable>: View {
    let label: Text
    @Binding var value: Value
    let range: ClosedRange<Value>
    var step: Value.Stride = 1

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Stepper(value: $value, in: range, step: step) { label.fixedSize() }
            VStack(alignment: .leading, spacing: 6) {
                label.accessibilityHidden(true)
                Stepper(value: $value, in: range, step: step) { label }
                    .labelsHidden()
            }
        }
    }
}

/// État vide aux couleurs du thème (contraste AA, contrairement au gris système de ContentUnavailableView).
struct EmptyState: View {
    let title: LocalizedStringKey
    let systemImage: String
    let message: LocalizedStringKey

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 44))
                .foregroundStyle(Theme.accent)
                .accessibilityHidden(true)
            Text(title)
                .font(Theme.display(22, .bold, relativeTo: .title2))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(message)
                .font(Theme.text(.subheadline))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
