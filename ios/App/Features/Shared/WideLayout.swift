import SwiftUI

// Grand écran (iPad, spec 021 FR-2117) : décidé par la largeur de la fenêtre, jamais par le type d'appareil (Split View,
// Stage Manager). En dessous de `Theme.wideBreakpoint`, rendu de l'iPhone inchangé.

extension Theme {
    /// Largeur de fenêtre à partir de laquelle un écran passe sur deux colonnes (iPad en paysage, 13 pouces en portrait).
    static let wideBreakpoint: CGFloat = 900
    /// Largeur maximale du contenu sur deux colonnes.
    static let wideWidth: CGFloat = 1080

    /// Largeur de contenu admise dans une fenêtre de largeur `width`.
    static func contentWidth(in width: CGFloat, columns: Bool) -> CGFloat {
        columns && width >= wideBreakpoint ? wideWidth : readableWidth
    }
}

/// Colonne d'un bloc dans `SideColumns`.
enum SideColumn {
    case leading, trailing
}

private struct SideColumnKey: LayoutValueKey {
    static let defaultValue = SideColumn.leading
}

extension View {
    /// Colonne du bloc quand `SideColumns` en affiche deux (gauche par défaut).
    func sideColumn(_ column: SideColumn) -> some View { layoutValue(key: SideColumnKey.self, value: column) }

    /// Bloc hors d'un écran défilant (bouton du bas) : largeur de lecture, centré.
    func readableWidth(_ width: CGFloat = Theme.readableWidth) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }
}

/// Pile verticale sur une fenêtre étroite (comme `VStack`, alignée à gauche), deux colonnes sur une large : chaque bloc
/// va dans la sienne (`sideColumn`), dans l'ordre. Un seul conteneur : la rotation garde l'état des blocs.
struct SideColumns: Layout {
    var spacing: CGFloat
    /// Largeur du contenu à partir de laquelle deux colonnes tiennent (fenêtre large, moins les marges).
    private let minimumWidth = Theme.wideBreakpoint - 40
    private let gutter: CGFloat = 20

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? Theme.readableWidth
        return CGSize(width: width, height: frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: nil)
            )
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        let sideBySide = width >= minimumWidth
        let columnWidth = sideBySide ? (width - gutter) / 2 : width
        var bottoms: [SideColumn: CGFloat] = [:]
        return subviews.map { subview in
            let column = sideBySide ? subview[SideColumnKey.self] : .leading
            let y = bottoms[column].map { $0 + spacing } ?? 0
            let height = subview.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height
            bottoms[column] = y + height
            return CGRect(x: column == .leading ? 0 : columnWidth + gutter, y: y, width: columnWidth, height: height)
        }
    }
}
