import SwiftUI
import WidgetKit

/// Polices et teintes du Marché dans les widgets (spec 035).
enum HomeStyle {
    static func display(_ size: CGFloat) -> Font { .custom("Bricolage Grotesque", size: size, relativeTo: .title3).weight(.heavy) }

    static func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom("DM Sans", size: size, relativeTo: .footnote).weight(weight)
    }

    /// Teinte du moment : jaune, vert, orange, prune (`MealType.palette`).
    static func palette(_ type: String?) -> (soft: Color, ink: Color) {
        switch type {
        case "breakfast": (Theme.carbs.soft, Theme.carbs.ink)
        case "snack": (Theme.protein.soft, Theme.protein.ink)
        case "dinner": (Theme.plum.soft, Theme.plum.ink)
        default: (Theme.successSoft, Theme.success)
        }
    }

    static let plate = GlancePlateStyle(
        plate: Theme.card, line: Theme.line, rim: Theme.radish, check: Color(light: 0x2E7A46, dark: 0x2E7A46), skipped: Color(light: 0x6B736D, dark: 0x6B6B6B),
        palette: palette
    )
}

/// Widget « Ma journée », petit et moyen.
struct DayHome: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var rendering
    let glance: DayGlance?

    var body: some View {
        Group {
            if let glance {
                if family == .systemMedium { medium(glance) } else { small(glance) }
            } else {
                OpenAppHint()
            }
        }
        .containerBackground(Theme.paper, for: .widget)
    }

    private func small(_ glance: DayGlance) -> some View {
        VStack(spacing: 6) {
            plate(glance)
            Text("Reste \(glance.proteinLeftG) g de protéines")
                .font(HomeStyle.text(12, .semibold)).foregroundStyle(Theme.protein.ink).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func medium(_ glance: DayGlance) -> some View {
        HStack(spacing: 14) {
            plate(glance)
            VStack(alignment: .leading, spacing: 3) {
                NextMealText(glance: glance, nameSize: 18, lines: 3)
                Spacer(minLength: 4)
                Text("Reste \(glance.proteinLeftG) g de protéines")
                    .font(HomeStyle.text(12, .semibold)).foregroundStyle(Theme.protein.ink).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(rendering == .fullColor ? Theme.protein.soft : .white.opacity(0.16), in: Capsule())
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private func plate(_ glance: DayGlance) -> some View {
        GlancePlate(meals: glance.meals, next: glance.next?.id, style: HomeStyle.plate) {
            VStack(spacing: -1) {
                Text(glance.balanceLabel).font(HomeStyle.text(9.5, .semibold))
                    .foregroundStyle(glance.balance == .onTarget ? Theme.success : Theme.muted)
                Text(verbatim: GlanceText.number(glance.balanceKcal)).font(HomeStyle.display(20)).foregroundStyle(Theme.ink)
                Text(verbatim: "kcal").font(HomeStyle.text(9.5)).foregroundStyle(Theme.muted)
            }
            .lineLimit(1).minimumScaleFactor(0.5)
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: glance.spokenBalance))
    }
}

/// Widget « Prochain repas », petit : dessins du plat sur la teinte du moment.
struct NextMealHome: View {
    let glance: DayGlance?

    var body: some View {
        Group {
            if let glance {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: -6) {
                        let arts = glance.next?.arts ?? []
                        ForEach(Array((arts.isEmpty ? ["plat"] : arts).prefix(3).enumerated()), id: \.offset) { GlanceFood(name: $1, size: 42) }
                    }
                    Spacer(minLength: 4)
                    NextMealText(glance: glance, nameSize: 17, lines: 3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                OpenAppHint()
            }
        }
        .containerBackground(glance?.next.map { HomeStyle.palette($0.type).soft } ?? Theme.paper, for: .widget)
    }
}

/// Heure et nom du prochain repas, ou pourquoi il n'y en a pas.
private struct NextMealText: View {
    let glance: DayGlance
    let nameSize: CGFloat
    let lines: Int

    var body: some View {
        if let next = glance.next {
            Text(verbatim: [next.time, next.typeLabel].compactMap(\.self).joined(separator: " · "))
                .font(HomeStyle.text(12, .bold)).foregroundStyle(HomeStyle.palette(next.type).ink).lineLimit(1).minimumScaleFactor(0.7)
            Text(verbatim: next.name).font(HomeStyle.display(nameSize)).foregroundStyle(Theme.ink).lineLimit(lines).minimumScaleFactor(0.75)
        } else {
            Text(glance.idleText).font(HomeStyle.display(nameSize)).foregroundStyle(Theme.ink).lineLimit(lines).minimumScaleFactor(0.75)
        }
    }
}

/// Aucune journée connue : app jamais ouverte, ou pas depuis une semaine (FR-3606).
private struct OpenAppHint: View {
    var body: some View {
        VStack(spacing: 8) {
            RadishView(height: 84, mood: .asleep, outlined: true).rotationEffect(.degrees(24)).widgetAccentable()
            Text("Ouvre Shreddish").font(HomeStyle.text(13, .semibold)).foregroundStyle(Theme.ink).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
