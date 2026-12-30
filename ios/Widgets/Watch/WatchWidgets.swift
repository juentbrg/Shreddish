import SwiftUI
import WidgetKit

/// Complications de l'Apple Watch (spec 036, FR-3604).
@main
struct ShreddishComplications: WidgetBundle {
    private static let families: [WidgetFamily] = [.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline]

    var body: some Widget {
        NextMealComplication()
        DayLeftComplication()
    }

    struct NextMealComplication: Widget {
        var body: some WidgetConfiguration {
            StaticConfiguration(kind: "next", provider: GlanceProvider()) { entry in
                NextMealAccessory(glance: entry.glance).containerBackground(.clear, for: .widget)
            }
            .configurationDisplayName("Prochain repas")
            .description("L'heure et le plat du prochain repas.")
            .supportedFamilies(families)
        }
    }

    struct DayLeftComplication: Widget {
        var body: some WidgetConfiguration {
            StaticConfiguration(kind: "left", provider: GlanceProvider()) { entry in
                DayLeftAccessory(glance: entry.glance).containerBackground(.clear, for: .widget)
            }
            .configurationDisplayName("Reste du jour")
            .description("Les kcal et les protéines qu'il te reste.")
            .supportedFamilies(families)
        }
    }
}
