import SwiftUI
import WidgetKit

struct GlanceEntry: TimelineEntry {
    let date: Date
    let glance: DayGlance?
}

/// Journée écrite par l'app (`GlanceStore`), un affichage par jour connu (spec 036, FR-3606). Jamais de calcul de
/// nutrition ni de réseau ici.
struct GlanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> GlanceEntry { GlanceEntry(date: .now, glance: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) {
        let step = GlanceStep.steps(from: GlanceStore().read(), now: .now, calendar: .current)[0]
        // Galerie avant la première ouverture de l'app : exemple.
        completion(GlanceEntry(date: step.date, glance: step.glance ?? (context.isPreview ? .sample : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        let steps = GlanceStep.steps(from: GlanceStore().read(), now: .now, calendar: .current)
        // Suite : l'app demande un nouvel affichage dès que la journée change.
        completion(Timeline(entries: steps.map { GlanceEntry(date: $0.date, glance: $0.glance) }, policy: .never))
    }
}

extension DayGlance {
    /// Exemple de la galerie de widgets.
    static var sample: DayGlance {
        func meal(_ order: Int, _ time: String, _ label: String, _ name: String, _ type: String, _ arts: [String], _ status: String) -> WatchDay.Meal {
            .init(dayKey: 0, order: order, time: time, typeLabel: label, name: name, kcal: 500, proteinG: 35, status: status, type: type, arts: arts)
        }
        return DayGlance(WatchDay(
            dayKey: 0,
            meals: [
                meal(0, "08:00", String(localized: "Petit-déjeuner"), "", "breakfast", ["avoine", "banane"], "eaten"),
                meal(1, "12:30", String(localized: "Déjeuner"), String(localized: "Poulet, riz et brocolis"), "lunch", ["poulet", "riz", "brocoli"], "planned"),
                meal(2, "17:00", String(localized: "Collation"), "", "snack", ["skyr", "amandes", "pomme"], "planned"),
                meal(3, "20:00", String(localized: "Dîner"), "", "dinner", ["oeuf", "patate", "oignon"], "planned"),
            ],
            targetKcal: 2000, targetProteinG: 140, eatenKcal: 500, eatenProteinG: 35, weighedToday: false, updatedAt: .now
        ))
    }

    /// Mots de l'assiette de l'app : « Reste », « Dans la cible », « Au-dessus », « Mangé ».
    var balanceLabel: LocalizedStringResource {
        switch balance {
        case .unknown: "Mangé"
        case .left: "Reste"
        case .onTarget: "Dans la cible"
        case .over: "Au-dessus"
        }
    }

    var balanceKcal: Int {
        switch balance {
        case .unknown, .onTarget: eatenKcal
        case let .left(kcal), let .over(kcal): kcal
        }
    }

    /// Sans prochain repas : pourquoi.
    var idleText: LocalizedStringResource { meals.isEmpty ? "Pas de planning" : "Repas du jour finis" }

    var spokenBalance: String { "\(String(localized: balanceLabel)) \(GlanceText.number(balanceKcal)) kcal" }
}

enum GlanceText {
    /// Milliers séparés par une espace présente dans les polices de l'app (comme `Format.printable`).
    static func number(_ value: Int) -> String {
        value.formatted().replacingOccurrences(of: "\u{202F}", with: "\u{00A0}")
    }
}

extension WatchDay.Meal {
    /// « 12:30 », sinon le moment.
    var clock: String { time ?? typeLabel }
}
