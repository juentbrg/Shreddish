import SwiftUI

/// Cadran de la balance de marché : graduations par kilo, aiguille qui suit le poids montré, plateau blanc posé sur le bord
/// de la page (spec 035).
struct ScaleDial: View {
    /// Dépassement du plateau sous le cadran.
    static let overhang: CGFloat = 84

    /// Poids au milieu du cadran.
    let center: Double
    /// Kilos par grande graduation.
    var step = 1.0
    /// Poids montré ; nil : profil incomplet.
    let value: Double?
    let caption: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle = -80.0

    var body: some View {
        // Dessin de référence : 402 × 196 points, centre en bas au milieu.
        ZStack(alignment: .bottom) {
            Canvas { context, size in draw(&context, size: size) }
            Needle().fill(Theme.accent)
                .rotationEffect(.degrees(angle), anchor: .bottom)
                .animation(reduceMotion ? nil : .spring(duration: 0.7, bounce: 0.35), value: angle)
        }
        .aspectRatio(402 / 196, contentMode: .fit)
        .dynamicTypeSize(.large)
        .overlay(alignment: .bottom) { plate.offset(y: Self.overhang) }
        .frame(maxWidth: 460)
        .onAppear { angle = target }
        .onChange(of: target) { angle = target }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value == nil ? "Poids inconnu" : "Poids")
        .accessibilityValue(Text(verbatim: value.map { "\(Format.number($0)) kg, \(caption)" } ?? ""))
        .accessibilityIdentifier("scaleDial")
    }

    /// 20° par grande graduation, bloquée au bord du cadran.
    private var target: Double {
        guard let value else { return -80 }
        return min(max((value - center) / step * 20, -82), 82)
    }

    private var plate: some View {
        VStack(spacing: 0) {
            if let value {
                Text(verbatim: caption).font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.muted).lineLimit(1)
                Text(Format.number(value))
                    .font(Theme.display(50, .heavy, relativeTo: .largeTitle)).tracking(-1.5)
                    .foregroundStyle(Theme.ink)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: value))
                    .motion(.snappy(duration: 0.25), value: value)
                Text(verbatim: "kg").font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
            } else {
                Text(verbatim: "?").font(Theme.display(54, .heavy, relativeTo: .largeTitle)).foregroundStyle(Theme.muted).padding(.top, 14)
            }
        }
        .minimumScaleFactor(0.6)
        .padding(.top, 22)
        .padding(.horizontal, 22)
        .frame(width: 206, height: 148, alignment: .top)
        .background {
            UnevenRoundedRectangle(
                topLeadingRadius: 100, bottomLeadingRadius: 40, bottomTrailingRadius: 40, topTrailingRadius: 100, style: .continuous
            )
            .fill(Theme.card)
            .floatingShadow()
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        let scale = size.width / 402, origin = CGPoint(x: size.width / 2, y: size.height)
        var face = Path()
        face.addArc(center: origin, radius: 192 * scale, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        face.closeSubpath()
        context.fill(face, with: .color(Theme.card))
        var rim = Path()
        rim.addArc(center: origin, radius: 184 * scale, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
        context.stroke(rim, with: .color(Theme.line), lineWidth: 2)
        let ink = value == nil ? Theme.muted : Theme.leaf.ink
        for index in 0...40 {
            let isMajor = index.isMultiple(of: 5), radians = (Double(index) * 4 - 80 - 90) * .pi / 180
            let point = { (radius: Double) in
                CGPoint(x: origin.x + radius * scale * cos(radians), y: origin.y + radius * scale * sin(radians))
            }
            var tick = Path()
            tick.move(to: point(176))
            tick.addLine(to: point(isMajor ? 156 : 165))
            context.stroke(
                tick, with: .color(ink.opacity(isMajor ? 1 : 0.45)), style: StrokeStyle(lineWidth: isMajor ? 3.5 : 2, lineCap: .round)
            )
            guard isMajor else { continue }
            let label = Format.number(center + Double(index / 5 - 4) * step)
            context.draw(
                Text(verbatim: label).font(Theme.display(14, .bold)).foregroundStyle(ink), at: point(137)
            )
        }
    }

    private struct Needle: Shape {
        func path(in rect: CGRect) -> Path {
            Path {
                $0.move(to: CGPoint(x: rect.midX - 4.5, y: rect.maxY))
                $0.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.width * 152 / 402))
                $0.addLine(to: CGPoint(x: rect.midX + 4.5, y: rect.maxY))
                $0.closeSubpath()
            }
        }
    }
}
