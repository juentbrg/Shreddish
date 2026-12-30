import SwiftUI
import WidgetKit

/// Couleurs de l'assiette : celles du soir sur la montre, claires ou sombres dans les widgets (spec 036).
struct GlancePlateStyle: Sendable {
    let plate: Color
    let line: Color
    /// Peau du radis, autour de l'assiette (spec 040).
    let rim: Color
    let check: Color
    let skipped: Color
    /// Fond et trait du moment (`MealType`).
    let palette: @Sendable (String?) -> (soft: Color, ink: Color)
}

/// Dessin d'un aliment (catalogue Illustrations). Décoratif : jamais lu.
struct GlanceFood: View {
    let name: String
    let size: CGFloat

    var body: some View {
        Image("Food/\(name)").resizable().widgetAccentedRenderingMode(.desaturated).scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
    }
}

/// Assiette du jour, le prochain repas servi en bas ; vide sans journée reçue.
struct GlancePlate<Center: View>: View {
    var meals: [WatchDay.Meal] = []
    var next: String?
    let style: GlancePlateStyle
    @ViewBuilder let center: Center
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Widget teinté par l'utilisateur : fonds réduits à un voile, sinon tout devient blanc plein.
    @Environment(\.widgetRenderingMode) private var rendering

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height), unit = side / 300, step = 360 / Double(max(meals.count, 1))
            let chosen = meals.firstIndex { $0.id == next } ?? 0
            ZStack {
                Circle().fill(rendering == .fullColor ? style.plate : .white.opacity(0.08))
                Circle().strokeBorder(rendering == .fullColor ? style.rim : .white.opacity(0.3), lineWidth: 8 * unit)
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
        let (soft, ink) = style.palette(meal.type)
        let shape = GlanceWedge(start: middle - width / 2 + 2.5, end: middle + width / 2 - 2.5, inner: 68 * unit, outer: 130 * unit)
        shape.fill(rendering == .fullColor ? soft : .white.opacity(0.16)).opacity(meal.status == "planned" ? 1 : 0.4)
            .overlay { shape.stroke(isNext ? ink : .clear, lineWidth: 4 * unit) }
        if meal.status == "planned" {
            let arts = Array((meal.arts ?? []).prefix(width >= 72 ? 3 : 1))
            ForEach(Array(arts.enumerated()), id: \.offset) { index, art in
                let angle = (middle + (arts.count == 3 ? [-28.0, 0, 28][index] : arts.count == 2 ? [-16.0, 16][index] : 0)) * .pi / 180
                GlanceFood(name: art, size: 50 * unit).offset(x: 99 * unit * sin(angle), y: -99 * unit * cos(angle))
                    .transition(.scale.combined(with: .opacity))
            }
        } else {
            let angle = middle * .pi / 180
            Image(systemName: meal.status == "eaten" ? "checkmark" : "xmark").font(.system(size: 22 * unit, weight: .bold)).foregroundStyle(.white)
                .frame(width: 44 * unit, height: 44 * unit)
                .background(rendering != .fullColor ? .white.opacity(0.25) : meal.status == "eaten" ? style.check : style.skipped, in: Circle())
                .offset(x: 99 * unit * sin(angle), y: -99 * unit * cos(angle))
                .transition(.scale.combined(with: .opacity))
        }
    }
}

/// Part d'anneau, angles en degrés depuis le haut.
private struct GlanceWedge: Shape {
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
