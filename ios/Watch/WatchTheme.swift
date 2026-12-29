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
    static let accent = color(0xF08A63)
    static let onAccent = color(0x1E0F08)
    static let check = color(0x2E7A46)
    static let leaf = Palette(soft: color(0x22382A), ink: color(0x8ED1A8))

    /// Teinte du moment : jaune, vert, rose, prune.
    static func palette(_ type: String?) -> Palette {
        switch type {
        case "breakfast": Palette(soft: color(0x3A3020), ink: color(0xE9C27A))
        case "snack": Palette(soft: color(0x3A2420), ink: color(0xF7B094))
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

struct WatchFood: View {
    let name: String
    let size: CGFloat

    var body: some View {
        Image("Food/\(name)").resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Assiette du jour, le prochain repas servi en bas ; vide sans journée reçue.
struct WatchPlate<Center: View>: View {
    var meals: [WatchDay.Meal] = []
    var next: String?
    @ViewBuilder let center: Center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height), unit = side / 300, step = 360 / Double(max(meals.count, 1))
            let chosen = meals.firstIndex { $0.id == next } ?? 0
            ZStack {
                Circle().fill(WatchTheme.plate)
                Circle().strokeBorder(WatchTheme.line, lineWidth: 2 * unit).padding(9 * unit)
                ForEach(Array(meals.enumerated()), id: \.element.id) { index, meal in
                    let middle = 180 + Double(index - chosen) * step
                    part(meal, middle: middle, width: step, isNext: meal.id == next, unit: unit)
                }
                center.frame(width: 118 * unit, height: 118 * unit)
            }
            .frame(width: side, height: side)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            .animation(reduceMotion ? nil : .spring(duration: 0.6, bounce: 0.28), value: next)
            .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.4), value: meals)
        }
        .dynamicTypeSize(.large)
    }

    @ViewBuilder private func part(_ meal: WatchDay.Meal, middle: Double, width: Double, isNext: Bool, unit: CGFloat) -> some View {
        let palette = WatchTheme.palette(meal.type)
        let shape = WatchWedge(start: middle - width / 2 + 2.5, end: middle + width / 2 - 2.5, inner: 68 * unit, outer: 130 * unit)
        shape.fill(palette.soft).opacity(meal.status == "planned" ? 1 : 0.4)
            .overlay { shape.stroke(isNext ? palette.ink : .clear, lineWidth: 4 * unit) }
        if meal.status == "planned" {
            let arts = Array((meal.arts ?? []).prefix(width >= 72 ? 3 : 1))
            ForEach(Array(arts.enumerated()), id: \.offset) { index, art in
                let angle = (middle + (arts.count == 3 ? [-28.0, 0, 28][index] : arts.count == 2 ? [-16.0, 16][index] : 0)) * .pi / 180
                WatchFood(name: art, size: 50 * unit).offset(x: 99 * unit * sin(angle), y: -99 * unit * cos(angle))
                    .transition(.scale.combined(with: .opacity))
            }
        } else {
            let angle = middle * .pi / 180
            Image(systemName: meal.status == "eaten" ? "checkmark" : "xmark").font(.system(size: 22 * unit, weight: .bold)).foregroundStyle(.white)
                .frame(width: 44 * unit, height: 44 * unit)
                .background(meal.status == "eaten" ? WatchTheme.check : Color(white: 0.42), in: Circle())
                .offset(x: 99 * unit * sin(angle), y: -99 * unit * cos(angle))
                .transition(.scale.combined(with: .opacity))
        }
    }
}

/// Part d'anneau, angles en degrés depuis le haut.
private struct WatchWedge: Shape {
    let start: Double
    let end: Double
    let inner: CGFloat
    let outer: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        var path = Path()
        path.addArc(center: center, radius: outer, startAngle: .degrees(start - 90), endAngle: .degrees(end - 90), clockwise: false)
        path.addArc(center: center, radius: inner, startAngle: .degrees(end - 92.5), endAngle: .degrees(start - 87.5), clockwise: true)
        path.closeSubpath()
        return path
    }
}
