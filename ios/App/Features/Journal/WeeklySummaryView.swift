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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if summary.adherenceRate == nil {
                    // Aucun jour terminé : état vide lisible plutôt qu'un anneau « – » (QA 2026-12-14).
                    EmptyState(
                        title: "Bilan à venir", systemImage: "chart.bar.xaxis",
                        message: "Aucun jour terminé. Le jour compte à partir de 21 h."
                    )
                    .frame(maxWidth: .infinity)
                    .card(padding: 18, radius: 24)
                    .accessibilityIdentifier("weeklySummaryEmpty")
                    .cascadeIn(0)
                } else {
                    AdherenceCard(summary: summary)
                        .cascadeIn(0)
                }
                if summary.elapsedDays > 0, let targets {
                    averages(summary.averageActual, targets: targets)
                        .cascadeIn(1)
                }
                DailyChart(days: plan.sortedDays, targetKcal: Double(targets?.targetKcal ?? 0), today: model.today)
                    .cascadeIn(2)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: Theme.readableWidth)
            .frame(maxWidth: .infinity)
        }
        .paperBackground()
        .navigationTitle("Bilan de la semaine")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func averages(_ average: MacroTotals, targets: NutritionTargets) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitle(title: "Moyenne par jour")
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.number(average.kcal, digits: 0))
                    .font(Theme.display(34, .heavy, relativeTo: .largeTitle))
                    .rollingNumber(average.kcal)
                    .lineLimit(1)
                    .layoutPriority(1)
                Text("/ \(Format.kcal(Double(targets.targetKcal)))")
                    .font(Theme.text(.callout))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .foregroundStyle(Theme.ink)
            ProgressBar(
                value: average.kcal / Double(max(targets.targetKcal, 1)),
                fill: average.kcal > Double(targets.targetKcal) * 1.1 ? Theme.tomato : Theme.ink, height: 8
            )
            HStack(spacing: 8) {
                MacroProgressTile(title: "Protéines", value: average.proteinG, target: Double(targets.proteinG),
                    palette: Theme.protein)
                MacroProgressTile(title: "Glucides", value: average.carbsG, target: Double(targets.carbsG),
                    palette: Theme.carbs)
                MacroProgressTile(title: "Lipides", value: average.fatG, target: Double(targets.fatG), palette: Theme.fat)
            }
        }
        .card(padding: 18, radius: 24)
    }
}

/// Adhérence : anneau des repas mangés, jours comptés.
private struct AdherenceCard: View {
    let summary: WeeklySummary

    var body: some View {
        HStack(spacing: 18) {
            ZStack {
                Circle().stroke(Theme.line, lineWidth: 12)
                Circle()
                    .trim(from: 0, to: summary.adherenceRate ?? 0)
                    .stroke(Theme.success, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(summary.adherenceRate.map { Format.percent($0) } ?? "–")
                    .font(Theme.display(24, .heavy, relativeTo: .title2))
                    .foregroundStyle(Theme.ink)
            }
            .frame(width: 104, height: 104)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Adhérence"))
            .accessibilityValue(summary.adherenceRate.map { Format.percent($0) } ?? "")
            .accessibilityIdentifier("adherence")
            VStack(alignment: .leading, spacing: 6) {
                Text("Adhérence")
                    .font(Theme.text(.footnote, .medium))
                    .foregroundStyle(Theme.muted)
                if summary.adherenceRate != nil {
                    Text("\(summary.eatenCount) repas mangés sur \(summary.plannedCount)")
                        .font(Theme.text(.headline, .bold))
                        .foregroundStyle(Theme.ink)
                    Text(summary.elapsedDays > 1 ? "\(summary.elapsedDays) jours comptés" : "\(summary.elapsedDays) jour compté")
                        .font(Theme.text(.caption))
                        .foregroundStyle(Theme.muted)
                } else {
                    Text("Aucun jour terminé. Le jour compte à partir de 21 h.")
                        .font(Theme.text(.subheadline))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .card(padding: 18, radius: 24)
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
            SectionTitle(title: "Par jour")
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(days) { day in
                    bar(day, top: top)
                }
            }
            .frame(height: Self.barHeight + 22, alignment: .bottom)
            .overlay(alignment: .bottom) {
                if targetKcal > 0 {
                    Rectangle()
                        .fill(Theme.ink.opacity(0.35))
                        .frame(height: 1)
                        .offset(y: -(22 + Self.barHeight * targetKcal / top))
                }
            }
            HStack(spacing: 14) {
                legend(Theme.success, filled: true, "Mangé")
                legend(Self.plannedStroke, filled: false, "Prévu")
                if targetKcal > 0 {
                    Text("— Cible \(Format.kcal(targetKcal))")
                        .font(Theme.text(.caption))
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .card(padding: 18, radius: 24)
    }

    /// Contour « Prévu » : au moins 3:1 sur la carte, en clair comme en sombre (texte secondaire à 70 %).
    static let plannedStroke = Theme.muted.opacity(0.7)

    private func bar(_ day: DayPlan, top: Double) -> some View {
        let actual = day.actualTotals.kcal
        let planned = day.plannedTotals.kcal
        let isToday = day.day == today
        return VStack(spacing: 6) {
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Self.plannedStroke, lineWidth: 2)
                    .frame(height: max(8, Self.barHeight * planned / top))
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    // Même vert que la légende « Mangé » ; aujourd'hui se repère à son libellé.
                    .fill(Theme.success)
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
