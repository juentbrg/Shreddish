import SwiftUI
import Testing
import UIKit

@testable import Shreddish

/// Contraste des textes du kit Marché, calculé (WCAG 1.4.3 : 4,5 au moins), de jour et de nuit. L'audit d'accessibilité
/// des tests d'interface mesure à l'écran et se trompe pendant les animations.
@MainActor
struct ThemeContrastTests {
    private static let palettes: [(String, MacroPalette)] = [
        ("protein", Theme.protein), ("carbs", Theme.carbs), ("fat", Theme.fat), ("plum", Theme.plum), ("leaf", Theme.leaf),
        ("budget", Theme.budget), ("gold", Theme.gold), ("action", Theme.action), ("neutral", Theme.neutral),
    ]

    private struct Pair {
        let name: String
        let text: Color
        let background: Color
    }

    private var pairs: [Pair] {
        let grounds: [(String, Color)] = [("paper", Theme.paper), ("card", Theme.card), ("well", Theme.well)]
        var pairs = [
            Pair(name: "onAccent sur accent", text: Theme.onAccent, background: Theme.accent),
            Pair(name: "paper sur ink", text: Theme.paper, background: Theme.ink),
            Pair(name: "radishSoft sur radishInk", text: Theme.radishSoft, background: Theme.radishInk),
            Pair(name: "radishInk sur radishSoft", text: Theme.radishInk, background: Theme.radishSoft),
            Pair(name: "ink sur segment", text: Theme.ink, background: Theme.segment),
        ]
        for (name, ground) in grounds {
            pairs.append(Pair(name: "ink sur \(name)", text: Theme.ink, background: ground))
            pairs.append(Pair(name: "muted sur \(name)", text: Theme.muted, background: ground))
            pairs.append(Pair(name: "radishInk sur \(name)", text: Theme.radishInk, background: ground))
            pairs.append(Pair(name: "success sur \(name)", text: Theme.success, background: ground))
            if name != "well" { pairs.append(Pair(name: "accent sur \(name)", text: Theme.accent, background: ground)) }
        }
        for (name, palette) in Self.palettes {
            pairs.append(Pair(name: "\(name) encre sur teinte", text: palette.ink, background: palette.soft))
            pairs.append(Pair(name: "\(name) teinte sur encre", text: palette.soft, background: palette.ink))
            pairs.append(Pair(name: "ink sur \(name)", text: Theme.ink, background: palette.soft))
            pairs.append(Pair(name: "\(name) encre sur carte", text: palette.ink, background: Theme.card))
        }
        return pairs
    }

    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func textStaysReadable(style: UIUserInterfaceStyle) {
        let traits = UITraitCollection(userInterfaceStyle: style)
        for pair in pairs {
            let ratio = Self.ratio(Self.luminance(pair.text, traits), Self.luminance(pair.background, traits))
            #expect(ratio >= 4.5, "\(pair.name) : \(ratio)")
        }
    }

    private static func ratio(_ one: Double, _ other: Double) -> Double { (max(one, other) + 0.05) / (min(one, other) + 0.05) }

    private static func luminance(_ color: Color, _ traits: UITraitCollection) -> Double {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        UIColor(color).resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let linear = [red, green, blue].map { value in value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        return Double(0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2])
    }
}
