// Icônes, écran de lancement et nom dessiné de Shreddish (spec 040), depuis les tracés de l'app. Voir README.md.
import AppKit
import CoreText
import SwiftUI

let root = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? ".")

func rgb(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

struct Tint {
    var skin = 0xE23F4F, skinShade = 0xB92A3E, flesh = 0xFFF8F0, fleshShade = 0xF0DFD0, leaf = 0x3B9157, leafDeep = 0x1D5536, shine = 0xF3B2B9, face = 0x1E2A22
}

/// Formes du radis tranché, déjà coupées : couleur et tracé. Tranche du milieu plus haute que dans l'app et visage plus grand,
/// lisible en petit. `leaves` : taille des fanes, réduites vers leur attache.
func radish(_ tint: Tint, cuts: [CGFloat] = [-104, 128], gap: CGFloat = 28, shift: CGFloat = 46, leaves: CGFloat = 1) -> [(Int, CGPath)] {
    var crown = CGAffineTransform(translationX: 0, y: -210).scaledBy(x: leaves, y: leaves).translatedBy(x: 0, y: 210)
    var shapes = [(tint.leafDeep, RadishArt.sideLeaves.cgPath.copy(using: &crown)!), (tint.leaf, RadishArt.middleLeaf.cgPath.copy(using: &crown)!)]
    let shine = RadishArt.shine.cgPath.copy(strokingWithWidth: RadishArt.shineWidth, lineCap: .round, lineJoin: .round, miterLimit: 10)
    for index in 0...cuts.count {
        let slide = RadishArt.slide(index, by: shift)
        let slice = RadishArt.bulb.cgPath.intersection(RadishArt.band(index, cuts: cuts, gap: gap).cgPath)
        let flesh = slice.subtracting(RadishArt.skin.cgPath)
        for (color, path) in [
            (tint.flesh, flesh), (tint.fleshShade, flesh.intersection(RadishArt.fleshShade.cgPath)),
            (tint.skin, slice.intersection(RadishArt.skin.cgPath)), (tint.skinShade, slice.intersection(RadishArt.skinShade.cgPath)),
            (tint.shine, index == 0 ? slice.intersection(shine) : CGMutablePath()),
        ] where !path.isEmpty {
            var move = CGAffineTransform(translationX: slide.width, y: slide.height)
            shapes.append((color, path.copy(using: &move)!))
        }
    }
    // Visage sur la tranche du milieu.
    let slide = RadishArt.slide(1, by: shift)
    var move = CGAffineTransform(translationX: slide.width, y: slide.height)
    for side in [-1.0, 1] {
        let eye = RadishArt.eye(side, x: 88, y: -22, radius: 35)
        shapes += [(tint.face, CGPath(ellipseIn: eye.ball, transform: &move)), (0xFFFFFF, CGPath(ellipseIn: eye.glint, transform: &move))]
    }
    var grow = move.translatedBy(x: 0, y: -10).scaledBy(x: 1.25, y: 1.25)
    let smile = RadishArt.smile.cgPath.copy(strokingWithWidth: RadishArt.smileWidth, lineCap: .round, lineJoin: .round, miterLimit: 10)
    shapes.append((tint.face, smile.copy(using: &grow)!))
    return shapes
}

/// Inclinaison du radis sur les images.
let tilt: CGFloat = 14

// MARK: Images

/// Place du radis dans un carré de 1024, centrée à l'œil et à la mesure : centre du cadre et centre de la surface colorée de part et
/// d'autre du milieu (fanes et tranche glissée tirent à droite, racine fine tire vers le bas).
struct Framing {
    /// Icône : radis grand, regard au milieu, fanes plus courtes, bout de la racine coupé par le bord.
    static let icon = Framing(scale: 1.14, center: CGPoint(x: 473, y: 564), leaves: 0.82)
    /// Radis entier : écran de lancement, cadran rond de la montre.
    static let whole = Framing(scale: 0.98, center: CGPoint(x: 475, y: 554)), watch = Framing(scale: 0.86, center: CGPoint(x: 477, y: 552))
    let scale: CGFloat, center: CGPoint
    var leaves: CGFloat = 1
}

/// PNG carré, sans canal alpha si `background` est donné (exigé pour l'icône de l'App Store), sauf `alpha`. `corner` : coins
/// arrondis. `mask` : silhouette blanche, visage et bord de la feuille du milieu évidés (seul l'alpha compte sur Android).
func png(
    _ path: String, side: Int, background: Int?, framing: Framing = .icon, tint: Tint = Tint(), alpha: Bool = false, corner: CGFloat = 0,
    mask: Bool = false
) {
    let info = background == nil || alpha ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast
    let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info.rawValue
    )!
    let unit = CGFloat(side) / 1024
    context.translateBy(x: 0, y: CGFloat(side))
    context.scaleBy(x: unit, y: -unit)
    if corner > 0 {
        context.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 1024, height: 1024), cornerWidth: corner, cornerHeight: corner, transform: nil))
        context.clip()
    }
    if let background {
        context.setFillColor(rgb(background))
        context.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
    }
    context.translateBy(x: framing.center.x, y: framing.center.y)
    context.rotate(by: tilt * .pi / 180)
    context.scaleBy(x: framing.scale, y: framing.scale)
    for (index, (color, shape)) in radish(tint, gap: mask ? 40 : 28, leaves: framing.leaves).enumerated() {
        if mask, index == 1 {
            context.setBlendMode(.clear)
            context.addPath(shape)
            context.setLineWidth(40)
            context.strokePath()
        }
        context.setBlendMode(mask && color == tint.face ? .clear : .normal)
        context.addPath(shape)
        context.setFillColor(mask ? rgb(0xFFFFFF) : rgb(color))
        context.setStrokeColor(rgb(0xFFFFFF))
        context.setLineWidth(6)
        // Silhouette : trait fin en plus, sans lui un joint apparaît entre peau et chair.
        context.drawPath(using: mask && color != tint.face ? .fillStroke : .fill)
    }
    let url = root.appending(path: path)
    let image = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
    CGImageDestinationAddImage(image, context.makeImage()!, nil)
    CGImageDestinationFinalize(image)
}

// MARK: SVG

func number(_ value: CGFloat) -> String { String(format: "%.1f", value).replacingOccurrences(of: ".0", with: "") }

func data(_ path: CGPath) -> String {
    var text = ""
    path.applyWithBlock { element in
        let points = element.pointee.points
        func pair(_ index: Int) -> String { "\(number(points[index].x)) \(number(points[index].y))" }
        switch element.pointee.type {
        case .moveToPoint: text += "M\(pair(0))"
        case .addLineToPoint: text += "L\(pair(0))"
        case .addQuadCurveToPoint: text += "Q\(pair(0)) \(pair(1))"
        case .addCurveToPoint: text += "C\(pair(0)) \(pair(1)) \(pair(2))"
        case .closeSubpath: text += "Z"
        @unknown default: break
        }
    }
    return text
}

func svg(_ path: String, shapes: [(Int, CGPath)], margin: CGFloat = 0) {
    let box = shapes.map(\.1.boundingBoxOfPath).reduce(CGRect.null) { $0.union($1) }.insetBy(dx: -margin, dy: -margin)
    var move = CGAffineTransform(translationX: -box.minX, y: -box.minY)
    let body = shapes.map { color, shape in "<path fill=\"#\(String(format: "%06X", color))\" d=\"\(data(shape.copy(using: &move)!))\"/>" }.joined()
    let size = "width=\"\(number(box.width))\" height=\"\(number(box.height))\" viewBox=\"0 0 \(number(box.width)) \(number(box.height))\""
    let url = root.appending(path: path)
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! "<svg xmlns=\"http://www.w3.org/2000/svg\" \(size) fill=\"none\">\(body)</svg>\n".write(to: url, atomically: true, encoding: .utf8)
}

/// « shreddish » en Bricolage Grotesque extra-gras, tranché d'une coupe, un brin de fanes à la place du point du i.
func wordmark(_ color: Int, leaf: Int, leafDeep: Int) -> [(Int, CGPath)] {
    let file = root.appending(path: "ios/App/Resources/Fonts/BricolageGrotesque.ttf")
    let descriptor = (CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as! [CTFontDescriptor])[0]
    let axes: [Int: Double] = [0x6F70737A: 96, 0x77676874: 800, 0x77647468: 100] // opsz, wght, wdth
    let varied = CTFontDescriptorCreateCopyWithAttributes(descriptor, [kCTFontVariationAttribute: axes] as CFDictionary)
    let font = CTFontCreateWithFontDescriptor(varied, 1000, nil)
    let letters = CGMutablePath()
    var x: CGFloat = 0, dot = CGPoint.zero
    for unit in "shredd\u{131}sh".utf16 {
        var character = unit, glyph = CGGlyph(), advance = CGSize.zero
        CTFontGetGlyphsForCharacters(font, &character, &glyph, 1)
        CTFontGetAdvancesForGlyphs(font, .horizontal, &glyph, &advance, 1)
        let shape = CTFontCreatePathForGlyph(font, glyph, nil)!
        if unit == 0x131 { dot = CGPoint(x: x + shape.boundingBoxOfPath.midX, y: -shape.boundingBoxOfPath.maxY) }
        letters.addPath(shape, transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: x, ty: 0))
        x += advance.width - 22
    }
    let word = letters.normalized(using: .winding), angle = -3 * CGFloat.pi / 180, gap: CGFloat = 30, shift: CGFloat = 46
    func half(_ y: CGFloat, _ height: CGFloat) -> CGPath {
        var place = CGAffineTransform(translationX: x / 2, y: -330).rotated(by: angle)
        return CGPath(rect: CGRect(x: -9000, y: y, width: 18000, height: height), transform: &place)
    }
    var slide = CGAffineTransform(translationX: shift * cos(angle), y: shift * sin(angle))
    // Fanes ramenées au point du i : base posée juste au-dessus de la lettre.
    var sprig = CGAffineTransform(translationX: dot.x, y: dot.y - 14).scaledBy(x: 0.72, y: 0.72).translatedBy(x: 0, y: 194)
    return [
        (color, word.intersection(half(-9000, 9000 - gap / 2))), (color, word.intersection(half(gap / 2, 9000)).copy(using: &slide)!),
        (leafDeep, RadishArt.sideLeaves.cgPath.copy(using: &sprig)!), (leaf, RadishArt.middleLeaf.cgPath.copy(using: &sprig)!),
    ]
}

// MARK: Sorties

let gold = 0xEDB63C
let night = Tint(leaf: 0x8CCB9C, leafDeep: 0x5BAA72)
let grey = Tint(skin: 0xE6E6E6, skinShade: 0xB4B4B4, flesh: 0xFFFFFF, fleshShade: 0xDCDCDC, leaf: 0xC8C8C8, leafDeep: 0x8C8C8C, shine: 0xFFFFFF)
let icon = "ios/App/Resources/Assets.xcassets/AppIcon.appiconset/"
png(icon + "AppIcon.png", side: 1024, background: gold)
png(icon + "AppIcon-dark.png", side: 1024, background: gold) // Jaune aussi en thème sombre (FR-4002).
png(icon + "AppIcon-tinted.png", side: 1024, background: 0x000000, tint: grey)
png("ios/Watch/Assets.xcassets/AppIcon.appiconset/AppIcon.png", side: 1024, background: gold, framing: .watch)
png("backend/static/icon-192.png", side: 192, background: gold)
png("backend/static/icon-32.png", side: 32, background: gold)
for scale in [2, 3] {
    let launch = "ios/App/Resources/Assets.xcassets/LaunchRadish.imageset/radis"
    png(launch + "@\(scale)x.png", side: 240 * scale, background: nil, framing: .whole)
    png(launch + "-nuit@\(scale)x.png", side: 240 * scale, background: nil, framing: .whole, tint: night)
}
// Android : icône adaptative (72 dp visibles sur 108, même cadrage que l'iPhone), icône à thème, ancienne icône, notifications, Play.
let adaptive = Framing(
    scale: Framing.icon.scale * 2 / 3, center: CGPoint(x: 512 + (Framing.icon.center.x - 512) * 2 / 3, y: 512 + (Framing.icon.center.y - 512) * 2 / 3),
    leaves: Framing.icon.leaves
)
for (density, scale) in [("mdpi", 1.0), ("hdpi", 1.5), ("xhdpi", 2), ("xxhdpi", 3), ("xxxhdpi", 4)] {
    let res = "android/app/src/main/res/"
    png(res + "mipmap-\(density)/ic_launcher_foreground.png", side: Int(108 * scale), background: nil, framing: adaptive)
    png(res + "mipmap-\(density)/ic_launcher_monochrome.png", side: Int(108 * scale), background: nil, framing: adaptive, mask: true)
    png(res + "mipmap-\(density)/ic_launcher.png", side: Int(48 * scale), background: gold, alpha: true, corner: 226)
    png(res + "drawable-\(density)/ic_notification.png", side: Int(24 * scale), background: nil, framing: .whole, mask: true)
}
png("android/store/icon-512.png", side: 512, background: gold, alpha: true)
let name = "ios/App/Resources/Assets.xcassets/Wordmark.imageset/"
for folder in [name + "nom", "backend/static/nom"] {
    svg(folder + ".svg", shapes: wordmark(0xE23F4F, leaf: 0x3B9157, leafDeep: 0x1D5536))
    svg(folder + "-nuit.svg", shapes: wordmark(0xFF6B79, leaf: 0x8CCB9C, leafDeep: 0x5BAA72))
}
svg("tools/identity/radis.svg", shapes: radish(Tint()))
