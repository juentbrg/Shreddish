import SwiftUI
import WidgetKit

/// « Prochain repas » en petit : écran verrouillé de l'iPhone et cadrans de l'Apple Watch (FR-3602, FR-3604).
struct NextMealAccessory: View {
    @Environment(\.widgetFamily) private var family
    let glance: DayGlance?

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryRectangular: rectangular
        #if os(watchOS)
        case .accessoryCorner: corner
        #endif
        default: circular
        }
    }

    private var idle: Text { Text(glance?.idleText ?? "Ouvre Shreddish") }

    @ViewBuilder private var inline: some View {
        // Une seule ligne : le système n'y accepte qu'un symbole.
        if let next = glance?.next {
            Label { Text(verbatim: "\(next.clock) \(next.name)") } icon: { Image(systemName: "fork.knife") }
        } else {
            Label { idle } icon: { Image(systemName: "fork.knife") }
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let glance, let next = glance.next {
                Label { Text(verbatim: next.clock) } icon: { RadishGlyph().frame(width: 12, height: 17) }
                    .font(.system(.caption, design: .rounded, weight: .semibold)).widgetAccentable()
                Text(verbatim: next.name).font(.system(.headline, design: .rounded)).lineLimit(1).minimumScaleFactor(0.8)
                Text(verbatim: "\(GlanceText.number(next.kcal)) kcal · \(next.proteinG) g").font(.system(.caption, design: .rounded)).foregroundStyle(.secondary)
            } else {
                Label { Text(verbatim: "Shreddish") } icon: { RadishGlyph().frame(width: 12, height: 17) }
                    .font(.system(.caption, design: .rounded, weight: .semibold)).widgetAccentable()
                idle.font(.system(.headline, design: .rounded)).lineLimit(2).minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                if glance?.next == nil, glance?.meals.isEmpty == false {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).widgetAccentable()
                } else {
                    RadishGlyph().frame(width: 18, height: 25).widgetAccentable()
                }
                if let next = glance?.next, let time = next.time {
                    Text(verbatim: time).font(.system(size: 13, weight: .semibold, design: .rounded)).minimumScaleFactor(0.7).lineLimit(1)
                }
            }
            .padding(4)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(glance?.next.map { Text(verbatim: "\($0.clock), \($0.name)") } ?? idle)
    }

    #if os(watchOS)
    private var corner: some View {
        RadishGlyph().frame(width: 22, height: 31).widgetAccentable()
            .widgetLabel {
                if let next = glance?.next { Text(verbatim: "\(next.clock) \(next.name)") } else { idle }
            }
    }
    #endif
}

/// « Reste du jour » en petit : kcal en jauge, protéines (FR-3603, FR-3604).
struct DayLeftAccessory: View {
    @Environment(\.widgetFamily) private var family
    let glance: DayGlance?

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryRectangular: rectangular
        #if os(watchOS)
        case .accessoryCorner: corner
        #endif
        default: circular
        }
    }

    /// Sans mot à côté : « + » dit le dépassement.
    private var kcal: String {
        guard let glance else { return "–" }
        let number = GlanceText.number(glance.balanceKcal)
        return if case .over = glance.balance { "+\(number)" } else { number }
    }

    @ViewBuilder private var inline: some View {
        if let glance { Text(verbatim: glance.spokenBalance) } else { Text("Ouvre Shreddish") }
    }

    private var circular: some View {
        Gauge(value: glance?.progress ?? 0) {
            Text(verbatim: "kcal")
        } currentValueLabel: {
            Text(verbatim: kcal).minimumScaleFactor(0.5).lineLimit(1)
        }
        .gaugeStyle(.accessoryCircular)
        .widgetAccentable()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(glance.map { Text(verbatim: $0.spokenBalance) } ?? Text("Ouvre Shreddish"))
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let glance {
                Text(verbatim: glance.spokenBalance).font(.system(.headline, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
                Text("Reste \(glance.proteinLeftG) g de protéines").font(.system(.caption, design: .rounded)).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Gauge(value: glance.progress) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity).widgetAccentable()
            } else {
                Text(verbatim: "Shreddish").font(.system(.caption, design: .rounded, weight: .semibold)).widgetAccentable()
                Text("Ouvre Shreddish").font(.system(.headline, design: .rounded))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    #if os(watchOS)
    private var corner: some View {
        Text(verbatim: kcal).font(.system(.title3, design: .rounded, weight: .semibold)).minimumScaleFactor(0.5).widgetAccentable()
            .widgetLabel {
                Gauge(value: glance?.progress ?? 0) { Text(verbatim: "kcal") }.gaugeStyle(.accessoryLinearCapacity)
            }
            .accessibilityLabel(glance.map { Text(verbatim: $0.spokenBalance) } ?? Text("Ouvre Shreddish"))
    }
    #endif
}
