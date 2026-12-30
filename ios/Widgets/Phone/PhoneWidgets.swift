import SwiftUI
import WidgetKit

@main
struct ShreddishWidgets: WidgetBundle {
    var body: some Widget {
        DayWidget()
        NextMealWidget()
        DayLeftWidget()
    }
}

/// « Ma journée » : assiette, reste à manger, prochain repas (FR-3601).
struct DayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "day", provider: GlanceProvider()) { entry in
            DayHome(glance: entry.glance).widgetURL(entry.glance?.link)
        }
        .configurationDisplayName("Ma journée")
        .description("Ce qu'il te reste à manger et ton prochain repas.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// « Prochain repas » : accueil et écran verrouillé (FR-3602).
struct NextMealWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "next", provider: GlanceProvider()) { entry in
            NextMealFamily(glance: entry.glance).widgetURL(entry.glance?.link)
        }
        .configurationDisplayName("Prochain repas")
        .description("L'heure et le plat du prochain repas.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

/// « Reste du jour » : écran verrouillé (FR-3603).
struct DayLeftWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "left", provider: GlanceProvider()) { entry in
            DayLeftAccessory(glance: entry.glance).widgetURL(entry.glance?.link).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Reste du jour")
        .description("Les kcal et les protéines qu'il te reste.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

private struct NextMealFamily: View {
    @Environment(\.widgetFamily) private var family
    let glance: DayGlance?

    var body: some View {
        if family == .systemSmall {
            NextMealHome(glance: glance)
        } else {
            NextMealAccessory(glance: glance).containerBackground(.clear, for: .widget)
        }
    }
}
