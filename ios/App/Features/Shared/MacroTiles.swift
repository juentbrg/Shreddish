import SwiftUI

/// Barre de progression arrondie, plafonnée à 100 %.
struct ProgressBar: View {
    let value: Double
    var fill: Color = Theme.ink
    var track: Color = Theme.well
    var height: CGFloat = 6

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(track)
            FillingBar(fraction: min(max(value, 0), 1), fill: fill)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Tuile de macro : mangé face à la cible, avec sa jauge.
struct MacroProgressTile: View {
    let title: LocalizedStringKey
    let value: Double
    let target: Double?
    let palette: MacroPalette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Texte jamais coupé : la rangée (`MacroTileRow`) empile les tuiles trop larges ; titre un peu réduit
            // seulement en taille de texte normale (`MacroTileScale`).
            Text(title).font(Theme.text(.caption, .bold)).foregroundStyle(palette.ink)
                .lineLimit(1).minimumScaleFactor(MacroTileScale.title(typeSize))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(Format.number(value, digits: 0)).font(Theme.text(.headline, .bold)).foregroundStyle(Theme.ink)
                    .rollingNumber(value)
                if let target {
                    Text("/ \(Format.grams(target))").font(Theme.text(.caption2)).foregroundStyle(Theme.muted)
                }
            }
            if let target, target > 0 {
                ProgressBar(value: value / target, fill: palette.bar, track: palette.ink.opacity(0.15), height: 5)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(10)
        .background(palette.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Tuile de macro (titre, grammes, cible). Texte jamais coupé : la rangée (`MacroTileRow`) empile les tuiles quand
/// l'une d'elles ne tient pas dans sa part ; titre un peu réduit seulement en taille de texte normale (`MacroTileScale`).
struct MacroTile: View {
    let title: LocalizedStringKey
    let value: Double
    let target: Double?
    let palette: MacroPalette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.text(.caption, .bold)).foregroundStyle(palette.ink)
                .lineLimit(1).minimumScaleFactor(MacroTileScale.title(typeSize))
            Text(Format.grams(value)).font(Theme.text(.headline, .bold)).foregroundStyle(Theme.ink)
            if let target {
                Text("cible \(Int(target.rounded()))").font(Theme.text(.caption2, .medium)).foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(10)
        .background(palette.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Réduction admise du titre d'une tuile : jusqu'à 70 % en taille de texte normale ou plus petite (« Kohlenhydrate »
/// côte à côte), aucune au-delà : la rangée s'empile plutôt (grande police, audit d'accessibilité).
enum MacroTileScale {
    static func title(_ size: DynamicTypeSize) -> CGFloat { size <= .large ? 0.7 : 1 }
}

/// Rangée de tuiles de macros (`MacroTileLayout`), réduction du titre selon la taille de texte.
struct MacroTileRow<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        MacroTileLayout(minimumScale: MacroTileScale.title(typeSize)) { content }
    }
}

/// Tuiles de même largeur et de même hauteur ; empilées sur toute la largeur si la plus large ne tient pas sur une
/// ligne dans sa part, même réduite de `minimumScale` (grande police, allemand), plutôt qu'un texte coupé.
struct MacroTileLayout: Layout {
    var spacing: CGFloat = 8
    var minimumScale: CGFloat = 1

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let width = proposal.width ?? idealRowWidth(subviews)
        if let share = share(in: width, subviews: subviews) {
            return CGSize(width: width, height: rowHeight(share: share, subviews: subviews))
        }
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(subviews.count - 1))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard !subviews.isEmpty else { return }
        if let share = share(in: bounds.width, subviews: subviews) {
            let height = rowHeight(share: share, subviews: subviews)
            for (index, subview) in subviews.enumerated() {
                let x = bounds.minX + CGFloat(index) * (share + spacing)
                subview.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: share, height: height))
            }
        } else {
            var y = bounds.minY
            for subview in subviews {
                let height = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil)).height
                subview.place(at: CGPoint(x: bounds.minX, y: y), proposal: ProposedViewSize(width: bounds.width, height: height))
                y += height + spacing
            }
        }
    }

    /// Part de chaque tuile côte à côte, nil si la plus large n'y tient pas sur une ligne.
    private func share(in width: CGFloat, subviews: Subviews) -> CGFloat? {
        let share = (width - spacing * CGFloat(subviews.count - 1)) / CGFloat(subviews.count)
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return widest * minimumScale <= share ? share : nil
    }

    private func rowHeight(share: CGFloat, subviews: Subviews) -> CGFloat {
        subviews.map { $0.sizeThatFits(ProposedViewSize(width: share, height: nil)).height }.max() ?? 0
    }

    private func idealRowWidth(_ subviews: Subviews) -> CGFloat {
        let widest = subviews.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0
        return widest * CGFloat(subviews.count) + spacing * CGFloat(subviews.count - 1)
    }
}

/// Répartition des calories entre protéines, glucides et lipides (4 / 4 / 9 kcal par gramme).
struct MacroSplitBar: View {
    let proteinG: Double
    let carbsG: Double
    let fatG: Double

    var body: some View {
        let parts = [(proteinG * 4, Theme.protein.bar), (carbsG * 4, Theme.carbs.bar), (fatG * 9, Theme.fat.bar)]
        let total = max(parts.reduce(0) { $0 + $1.0 }, 1)
        GeometryReader { proxy in
            HStack(spacing: 3) {
                ForEach(parts.indices, id: \.self) { index in
                    Capsule()
                        .fill(parts[index].1)
                        .frame(width: max(0, (proxy.size.width - 6) * parts[index].0 / total))
                }
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}
