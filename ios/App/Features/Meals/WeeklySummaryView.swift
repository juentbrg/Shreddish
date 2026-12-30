import ShreddishCore
import SwiftData
import SwiftUI

/// Bilan hebdomadaire : adhérence, moyennes réelles face aux cibles, réel et prévu par jour (FR-018b).
struct WeeklySummaryView: View {
    @Environment(AppModel.self) private var model
    let plan: WeeklyPlan

    var body: some View {
        let summary = Totals.weeklySummary(days: plan.sortedDays.map(\.log), clock: model.clock)
        let targets = plan.targets
        SubPage("Bilan", subtitle: Format.shortRange(plan), palette: Theme.leaf, mood: summary.adherenceRate.map { $0 >= 0.8 ? .happy : .surprised }) {
            if summary.adherenceRate == nil {
                // Aucun jour terminé : état vide lisible plutôt qu'un anneau « – » (QA 2026-12-14).
                EmptyPlate(
                    mood: .asleep, title: "Bilan à venir", message: Text("Aucun jour terminé. Le jour compte à partir de 21 h.")
                ) { EmptyView() }
                .padding(.top, 20)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("weeklySummaryEmpty")
            } else {
                Adherence(summary: summary)
            }
            if summary.elapsedDays > 0, let targets { averages(summary.averageActual, targets: targets) }
            DailyChart(days: plan.sortedDays, targetKcal: Double(targets?.targetKcal ?? 0), today: model.today)
        }
    }

    private func averages(_ average: MacroTotals, targets: NutritionTargets) -> some View {
        let target = Double(max(targets.targetKcal, 1))
        return VStack(alignment: .leading, spacing: 14) {
            SectionHead("Moyenne par jour", size: 20, note: String(localized: "cible \(targets.targetKcal)")).padding(.horizontal, -4)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.number(average.kcal, digits: 0))
                    .font(Theme.display(46, .heavy, relativeTo: .largeTitle)).tracking(-1.4)
                    .rollingNumber(average.kcal)
                Text(verbatim: "kcal").font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
            }
            .lineLimit(1)
            .foregroundStyle(Theme.ink)
            .accessibilityElement(children: .combine)
            MarketBar(value: average.kcal / target, fill: average.kcal > target * 1.1 ? Theme.accent : Theme.leaf.bar)
            MacroTileRow {
                MacroProgressTile(title: "Protéines", value: average.proteinG, target: Double(targets.proteinG), palette: Theme.protein)
                MacroProgressTile(title: "Glucides", value: average.carbsG, target: Double(targets.carbsG), palette: Theme.carbs)
                MacroProgressTile(title: "Lipides", value: average.fatG, target: Double(targets.fatG), palette: Theme.fat)
            }
        }
        .marketCard()
    }
}

/// Adhérence : anneau des repas mangés, jours comptés.
private struct Adherence: View {
    let summary: WeeklySummary

    var body: some View {
        HStack(spacing: 20) {
            MarketRing(value: summary.adherenceRate ?? 0, side: 140, lineWidth: 17) {
                Text(summary.adherenceRate.map { Format.percent($0) } ?? "–")
                    .font(Theme.display(34, .heavy, relativeTo: .title)).tracking(-1)
                    .foregroundStyle(Theme.ink)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Adhérence"))
            .accessibilityValue(summary.adherenceRate.map { Format.percent($0) } ?? "")
            .accessibilityIdentifier("adherence")
            VStack(alignment: .leading, spacing: 5) {
                Text("Adhérence").font(Theme.display(22, .heavy, relativeTo: .title3)).foregroundStyle(Theme.ink)
                Text("\(summary.eatenCount) repas mangés sur \(summary.plannedCount)")
                    .font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                Text(summary.elapsedDays > 1 ? "\(summary.elapsedDays) jours comptés" : "\(summary.elapsedDays) jour compté")
                    .font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 6)
    }
}

/// Réel (plein) face au prévu (contour) chaque jour, ligne de la cible.
private struct DailyChart: View {
    let days: [DayPlan]
    let targetKcal: Double
    let today: LocalDay

    private static let barHeight: CGFloat = 140

    var body: some View {
        let top = max((days.map { max($0.plannedTotals.kcal, $0.actualTotals.kcal) } + [targetKcal]).max() ?? 1, 1) * 1.1
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Par jour", size: 20).padding(.horizontal, -4)
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(days) { day in
                    bar(day, top: top)
                }
            }
            .frame(height: Self.barHeight + 22, alignment: .bottom)
            .overlay(alignment: .bottom) {
                if targetKcal > 0 {
                    Line().stroke(Theme.ink.opacity(0.5), style: StrokeStyle(lineWidth: 2.5, dash: [6, 5]))
                        .frame(height: 2.5)
                        .offset(y: -(22 + Self.barHeight * targetKcal / top))
                }
            }
            HStack(spacing: 14) {
                legend(Theme.leaf.bar, filled: true, "Mangé")
                legend(Self.plannedStroke, filled: false, "Prévu")
                if targetKcal > 0 {
                    Text("— Cible \(Format.kcal(targetKcal))")
                        .font(Theme.text(.caption))
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .marketCard()
    }

    /// Contour « Prévu » : au moins 3:1 sur la carte, en clair comme en sombre (texte secondaire à 70 %).
    static let plannedStroke = Theme.muted.opacity(0.7)

    private func bar(_ day: DayPlan, top: Double) -> some View {
        let actual = day.actualTotals.kcal
        let planned = day.plannedTotals.kcal
        let isToday = day.day == today
        return VStack(spacing: 6) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Self.plannedStroke, lineWidth: 2)
                    .frame(height: max(8, Self.barHeight * planned / top))
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    // Même vert que la légende « Mangé » ; aujourd'hui se repère à son libellé.
                    .fill(Theme.leaf.bar)
                    .frame(height: actual > 0 ? max(8, Self.barHeight * actual / top) : 0)
            }
            // Abréviation courte non ambiguë (« MAR », « MER »), jamais deux « M ».
            Text(Format.weekdayShort(day.day))
                .font(Theme.text(.caption2, .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(isToday ? Theme.accent : Theme.muted)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Format.weekdayLong(day.day)))
        .accessibilityValue(Text("\(Format.kcal(actual)), prévu \(Format.kcal(planned))"))
    }

    private func legend(_ color: Color, filled: Bool, _ title: LocalizedStringKey) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3)
                .strokeBorder(color, lineWidth: filled ? 0 : 2)
                .background(RoundedRectangle(cornerRadius: 3).fill(filled ? color : .clear))
                .frame(width: 12, height: 12)
            Text(title).font(Theme.text(.caption)).foregroundStyle(Theme.muted)
        }
    }
}

/// Trait horizontal (pointillés de la cible).
struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}
