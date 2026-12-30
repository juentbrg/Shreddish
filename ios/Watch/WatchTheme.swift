import SwiftUI

/// Couleurs du soir et polices de l'iPhone (spec 035) : la montre est toujours sur fond noir.
enum WatchTheme {
    struct Palette {
        let soft: Color
        let ink: Color
    }

    static let paper = color(0xF4F1EA)
    static let muted = color(0xAEB2AE)
    static let plate = color(0x1F2220)
    static let line = color(0x2C2F2D)
    static let accent = color(0xFF8A94)
    static let onAccent = color(0x2A0C10)
    static let check = color(0x2E7A46)
    static let plateStyle = GlancePlateStyle(plate: plate, line: line, rim: color(0xF0596A), check: check, skipped: Color(white: 0.42)) { type in
        let palette = WatchTheme.palette(type)
        return (palette.soft, palette.ink)
    }
    static let leaf = Palette(soft: color(0x22382A), ink: color(0x8ED1A8))

    /// Teinte du moment : jaune, vert, orange, prune.
    static func palette(_ type: String?) -> Palette {
        switch type {
        case "breakfast": Palette(soft: color(0x3A3020), ink: color(0xE9C27A))
        case "snack": Palette(soft: color(0x3B2718), ink: color(0xF6B88C))
        case "dinner": Palette(soft: color(0x2E2540), ink: color(0xC4AEEA))
        default: leaf
        }
    }

    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .title) -> Font {
        .custom("Bricolage Grotesque", size: size, relativeTo: style).weight(.heavy)
    }

    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("DM Sans", size: size, relativeTo: style).weight(weight)
    }

    private static func color(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
