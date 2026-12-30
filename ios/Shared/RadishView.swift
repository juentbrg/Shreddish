import SwiftUI

/// Teintes du radis dessiné (spec 040).
struct RadishTint: Sendable {
    var skin = Color(radish: 0xE23F4F)
    var skinShade = Color(radish: 0xB92A3E)
    var flesh = Color(radish: 0xFFF8F0)
    var fleshShade = Color(radish: 0xF0DFD0)
    var leaf = Color(radish: 0x3B9157)
    var leafDeep = Color(radish: 0x1D5536)
    var face = Color(radish: 0x1E2A22)
    var mouth = Color(radish: 0x6E1424)

    static let day = RadishTint()
    /// Fanes éclaircies sur fond sombre.
    static let night = RadishTint(leaf: Color(radish: 0x8CCB9C), leafDeep: Color(radish: 0x5BAA72))
}

extension Color {
    fileprivate init(radish hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}

/// Humeur de la mascotte.
enum RadishMood { case happy, surprised, asleep }

/// Radis de la marque, tranché : mascotte, chargement, ou jauge de la journée (une tranche par repas, vidée depuis la pointe).
/// Chaque tranche est dessinée une fois, puis seulement déplacée. Décoratif : jamais lu, le texte voisin dit la même chose.
struct RadishView: View {
    var height: CGFloat = 200
    var slices = 3
    /// Tranches déjà mangées, depuis la pointe.
    var gone = 0
    var mood: RadishMood?
    /// Écart entre les tranches : 0 entier, 1 tranché.
    var open: Double = 1
    /// Filet autour de la chair, pour un fond clair.
    var outlined = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let shift: CGFloat = 46
    private static let gap: CGFloat = 30

    var body: some View {
        let unit = height / RadishArt.box.height, tint = scheme == .dark ? RadishTint.night : .day, count = max(1, slices)
        // Trois tranches : coupes de l'icône, le visage tient sur celle du milieu.
        let cuts = count == 3 ? [-66, 92] : RadishArt.cuts(count)
        ZStack {
            RadishLeaves(tint: tint, unit: unit).offset(move(0, of: count, unit: unit))
            ForEach(0..<count, id: \.self) { index in
                let isGone = index >= count - gone
                RadishSlice(index: index, cuts: cuts, tint: tint, unit: unit, isGhost: true, outlined: false)
                    .opacity(isGone ? 1 : 0)
                    .offset(move(index, of: count, unit: unit))
                ZStack {
                    RadishSlice(index: index, cuts: cuts, tint: tint, unit: unit, isGhost: false, outlined: outlined)
                    if let mood, index == (count == 3 ? 1 : 0) { RadishFace(mood: mood, tint: tint, unit: unit) }
                }
                .opacity(isGone ? 0 : 1)
                .offset(x: isGone && !reduceMotion ? height * 0.3 : 0)
                .offset(move(index, of: count, unit: unit))
            }
        }
        .frame(width: height * RadishArt.box.width / RadishArt.box.height, height: height)
        .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.3), value: gone)
        .accessibilityHidden(true)
    }

    /// Le long de la coupe, puis en travers.
    private func move(_ index: Int, of count: Int, unit: CGFloat) -> CGSize {
        guard count > 1 else { return .zero }
        let along = RadishArt.slide(index, by: Self.shift), across = (CGFloat(index) - CGFloat(count - 1) / 2) * Self.gap
        let angle = RadishArt.slope * .pi / 180, scale = unit * open
        return CGSize(width: (along.width - across * sin(angle)) * scale, height: (along.height + across * cos(angle)) * scale)
    }
}

extension GraphicsContext {
    /// Repère du radis : origine au cœur du bulbe.
    fileprivate mutating func enterRadish(_ size: CGSize, unit: CGFloat) {
        translateBy(x: size.width / 2, y: -RadishArt.box.minY * unit)
        scaleBy(x: unit, y: unit)
    }
}

/// Brin de fanes seul, posé sur le bord d'une assiette.
struct RadishSprout: View {
    var height: CGFloat = 60
    @Environment(\.colorScheme) private var scheme

    private static let box = RadishArt.middleLeaf.union(RadishArt.sideLeaves).boundingRect

    var body: some View {
        let unit = height / Self.box.height, tint = scheme == .dark ? RadishTint.night : .day
        Canvas { context, _ in
            context.scaleBy(x: unit, y: unit)
            context.translateBy(x: -Self.box.minX, y: -Self.box.minY)
            context.fill(RadishArt.sideLeaves, with: .color(tint.leafDeep))
            context.fill(RadishArt.middleLeaf, with: .color(tint.leaf))
        }
        .frame(width: Self.box.width * unit, height: height)
        .accessibilityHidden(true)
    }
}

private struct RadishLeaves: View {
    let tint: RadishTint
    let unit: CGFloat

    var body: some View {
        Canvas { context, size in
            context.enterRadish(size, unit: unit)
            context.fill(RadishArt.sideLeaves, with: .color(tint.leafDeep))
            context.fill(RadishArt.middleLeaf, with: .color(tint.leaf))
        }
    }
}

private struct RadishSlice: View {
    let index: Int
    let cuts: [CGFloat]
    let tint: RadishTint
    let unit: CGFloat
    let isGhost: Bool
    let outlined: Bool

    var body: some View {
        Canvas { context, size in
            context.enterRadish(size, unit: unit)
            // Tranches un peu plus hautes que leur bande : pas de filet entre elles, radis entier.
            context.clip(to: RadishArt.band(index, cuts: cuts, gap: -2))
            guard !isGhost else { return context.fill(RadishArt.bulb, with: .color(.primary.opacity(0.12))) }
            context.clip(to: RadishArt.bulb)
            context.fill(RadishArt.bulb, with: .color(tint.flesh))
            context.fill(RadishArt.fleshShade, with: .color(tint.fleshShade))
            if outlined { context.stroke(RadishArt.bulb, with: .color(tint.fleshShade), lineWidth: 36) }
            context.fill(RadishArt.skin, with: .color(tint.skin))
            context.fill(RadishArt.skinShade, with: .color(tint.skinShade))
            // Trois tranches : reflet sur la première seulement, comme l'icône.
            guard index == 0 || cuts.count != 2 else { return }
            context.stroke(RadishArt.shine, with: .color(.white.opacity(0.6)), style: StrokeStyle(lineWidth: RadishArt.shineWidth, lineCap: .round))
        }
    }
}

private struct RadishFace: View {
    let mood: RadishMood
    let tint: RadishTint
    let unit: CGFloat

    var body: some View {
        Canvas { context, size in
            context.enterRadish(size, unit: unit)
            let line = StrokeStyle(lineWidth: 20, lineCap: .round)
            if mood == .asleep {
                context.stroke(Path(svg: "M-98 -20C-80 6 -64 6 -46 -20M46 -20C64 6 80 6 98 -20M-24 44C-12 58 12 58 24 44"), with: .color(tint.face), style: line)
                return
            }
            let eye: CGFloat = mood == .happy ? 21 : 27
            for x in [-70.0, 70] {
                context.fill(Path(ellipseIn: CGRect(x: x - eye, y: -20 - eye, width: 2 * eye, height: 2 * eye)), with: .color(tint.face))
                context.fill(Path(ellipseIn: CGRect(x: x + eye * 0.05, y: -20 - eye * 0.7, width: eye * 0.7, height: eye * 0.7)), with: .color(.white))
            }
            if mood == .happy {
                context.stroke(Path(svg: "M-44 34C-30 92 30 92 44 34"), with: .color(tint.face), style: line)
            } else {
                // Bouche ouverte, plus foncée que la peau : pas un troisième œil.
                context.fill(Path(ellipseIn: CGRect(x: -20, y: 34, width: 40, height: 48)), with: .color(tint.mouth))
            }
        }
    }
}

/// Radis qu'on tranche en boucle, pour une attente. « Réduire les animations » : tranché, immobile.
struct RadishLoader: View {
    var height: CGFloat = 200
    var slices = 4
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            RadishView(height: height, slices: slices)
        } else {
            RadishView(height: height, slices: slices).hidden().overlay {
                PhaseAnimator([0.0, 1, 1.001]) { open in
                    RadishView(height: height, slices: slices, open: open).rotationEffect(.degrees(open * 6 - 3))
                } animation: { open in
                    open == 0 ? .easeInOut(duration: 0.45) : open == 1 ? .spring(duration: 0.6, bounce: 0.45) : .linear(duration: 0.5)
                }
            }
        }
    }
}

/// Silhouette d'une seule couleur : écran verrouillé, cadrans, widgets teintés.
struct RadishGlyph: Shape {
    var slices = 3

    func path(in rect: CGRect) -> Path {
        let cuts: [CGFloat] = slices == 3 ? [-66, 92] : RadishArt.cuts(slices)
        var whole = RadishArt.middleLeaf.union(RadishArt.sideLeaves)
        for index in 0...cuts.count {
            let slide = RadishArt.slide(index, by: 46)
            let slice = RadishArt.bulb.intersection(RadishArt.band(index, cuts: cuts, gap: 44))
            whole.addPath(slice.offsetBy(dx: slide.width, dy: slide.height))
        }
        let box = whole.boundingRect, unit = min(rect.width / box.width, rect.height / box.height)
        return whole.applying(
            CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: unit, y: unit).translatedBy(x: -box.midX, y: -box.midY)
        )
    }
}
