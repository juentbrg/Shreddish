import SwiftUI

/// Tracés du radis de la marque (spec 040), dans une boîte de 660 × 990 dont l'origine est au cœur du bulbe. Communs à l'app, aux
/// widgets, à la montre et au générateur d'icônes (`tools/identity`).
enum RadishArt {
    static let box = CGRect(x: -330, y: -520, width: 660, height: 990)
    /// Pente des coupes, en degrés.
    static let slope = -12.0
    /// Haut et bas du bulbe : tranches réparties entre les deux, la racine reste sur la dernière.
    private static let span: ClosedRange<CGFloat> = -236...330

    static let bulb = Path(svg: """
    M0 -236C150 -250 236 -170 236 -40C236 92 176 196 96 262C52 298 30 322 20 356C10 396 4 420 -14 452C-24 420 -16 392 -22 356C-30 322 \
    -52 298 -96 262C-176 196 -236 92 -236 -40C-236 -170 -150 -250 0 -236Z
    """)
    /// Peau rose, posée sur la chair ; son ombre à droite.
    static let skin = Path(svg: "M-400 -500H400V150C300 120 240 176 170 168C90 158 60 96 -20 132C-90 164 -150 190 -220 150C-290 116 -330 130 -400 150Z")
    static let skinShade = Path(svg: """
    M96 -500H400V150C300 120 240 176 170 168C150 166 132 160 116 152C168 60 176 -60 140 -150C124 -196 108 -230 96 -250Z
    """)
    static let fleshShade = Path(svg: "M126 132C140 136 154 138 170 138C240 146 300 90 400 120V700H-10C60 420 110 260 126 132Z")
    /// Reflet, au trait de 32.
    static let shine = Path(svg: "M-160 -40C-164 -110 -132 -156 -84 -172")
    static let shineWidth: CGFloat = 32

    /// Visage content de la mascotte, sur la tranche du milieu : yeux de part et d'autre de l'axe, sourire au trait de 20.
    static let eyes = (x: CGFloat(70), y: CGFloat(-20), radius: CGFloat(21))
    static let smile = Path(svg: "M-44 34C-30 92 30 92 44 34")
    static let smileWidth: CGFloat = 20

    /// Œil et son reflet, à gauche (`side` -1) ou à droite (1).
    static func eye(_ side: CGFloat, x: CGFloat = eyes.x, y: CGFloat = eyes.y, radius: CGFloat = eyes.radius) -> (ball: CGRect, glint: CGRect) {
        let ball = CGRect(x: side * x - radius, y: y - radius, width: 2 * radius, height: 2 * radius)
        return (ball, CGRect(x: side * x + radius * 0.05, y: y - radius * 0.7, width: radius * 0.7, height: radius * 0.7))
    }

    /// Fanes : feuille du milieu, puis les deux de côté.
    static let middleLeaf = Path(svg: "M0 20C-26 -40 -74 -90 -70 -168C-66 -232 -30 -268 0 -292C30 -268 66 -232 70 -168C74 -90 26 -40 0 20Z").onBulb()
    static let sideLeaves: Path = {
        let leaf = Path(svg: "M0 20C-10 -50 -60 -66 -96 -112C-138 -166 -128 -226 -122 -258C-78 -250 -26 -228 -4 -170C14 -118 6 -50 0 20Z")
            .applying(CGAffineTransform(rotationAngle: -34 * .pi / 180).scaledBy(x: 0.98, y: 0.98))
        var both = leaf
        both.addPath(leaf, transform: CGAffineTransform(scaleX: -1, y: 1))
        return both.onBulb()
    }()

    /// Hauteurs des coupes pour `count` tranches égales.
    static func cuts(_ count: Int) -> [CGFloat] {
        guard count > 1 else { return [] }
        return (1..<count).map { span.lowerBound + (span.upperBound - span.lowerBound) * CGFloat($0) / CGFloat(count) }
    }

    /// Bande gardée par la tranche `index` ; `gap` : vide laissé entre deux tranches.
    static func band(_ index: Int, cuts: [CGFloat], gap: CGFloat) -> Path {
        let top = index == 0 ? -900 : cuts[index - 1] + gap / 2, bottom = index == cuts.count ? 900 : cuts[index] - gap / 2
        return Path(CGRect(x: -900, y: top, width: 1800, height: bottom - top)).applying(CGAffineTransform(rotationAngle: slope * .pi / 180))
    }

    /// Glissement d'une tranche le long de la coupe : la première reste en place.
    static func slide(_ index: Int, by shift: CGFloat) -> CGSize {
        let along = index == 0 ? 0 : [1, -0.2, 0.6, 0.1][(index - 1) % 4] * shift, angle = slope * .pi / 180
        return CGSize(width: along * cos(angle), height: along * sin(angle))
    }
}

extension Path {
    /// Tracé SVG en coordonnées absolues : M, L, H, V, C, Z.
    init(svg: String) {
        self.init()
        var numbers: [CGFloat] = [], command: Character = "M", point = CGPoint.zero, digits = ""
        func flushNumber() {
            if let value = Double(digits) { numbers.append(value) }
            digits = ""
        }
        func run(_ path: inout Path) {
            flushNumber()
            switch command {
            case "M", "L":
                guard numbers.count >= 2 else { break }
                point = CGPoint(x: numbers[0], y: numbers[1])
                if command == "M" { path.move(to: point) } else { path.addLine(to: point) }
            case "H", "V":
                guard let value = numbers.first else { break }
                point = command == "H" ? CGPoint(x: value, y: point.y) : CGPoint(x: point.x, y: value)
                path.addLine(to: point)
            case "C":
                for start in stride(from: 0, to: numbers.count - 5, by: 6) {
                    point = CGPoint(x: numbers[start + 4], y: numbers[start + 5])
                    path.addCurve(
                        to: point, control1: CGPoint(x: numbers[start], y: numbers[start + 1]),
                        control2: CGPoint(x: numbers[start + 2], y: numbers[start + 3])
                    )
                }
            case "Z": path.closeSubpath()
            default: break
            }
            numbers = []
        }
        for character in svg {
            if character.isLetter {
                run(&self)
                command = character
            } else if character == " " || character == "\n" || (character == "-" && !digits.isEmpty) {
                flushNumber()
                if character == "-" { digits = "-" }
            } else {
                digits.append(character)
            }
        }
        run(&self)
    }

    /// Fanes posées sur le haut du bulbe.
    fileprivate func onBulb() -> Path { applying(CGAffineTransform(translationX: 0, y: -214)) }
}
