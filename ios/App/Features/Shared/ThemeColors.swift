import SwiftUI
import UIKit

/// Direction de design « Marché » : papier crème, vert sapin, tomate ; Bricolage Grotesque pour les
/// titres, DM Sans pour le texte (polices OFL embarquées). Variantes sombres pour le mode nuit.
/// Couleurs seules ici : fichier aussi compilé dans les widgets (spec 036).
enum Theme {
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
