import Charts
import ShreddishCore
import SwiftData
import SwiftUI

/// Couleur d'une variation de poids selon l'objectif : bonne nouvelle en sèche si elle baisse, en prise de masse si elle monte,
/// neutre en recomposition et en maintien.
extension Goal? {
    private func isProgress(_ delta: Double) -> Bool? {
        switch self {
        case .cut: delta <= 0
        case .bulk: delta >= 0
        case .recomp, .maintain, nil: nil
        }
    }

    func tint(forChange delta: Double) -> Color {
        isProgress(delta).map { $0 ? Theme.success : Theme.wheatInk } ?? Theme.muted
    }

    func palette(forChange delta: Double) -> MacroPalette {
        isProgress(delta).map { $0 ? Theme.leaf : Theme.budget } ?? Theme.neutral
    }
}

/// Toutes les pesées, ouvert depuis le Suivi : évolution, rythme, courbe, historique (US6, FR-016, FR-017).
struct WeightView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.dayKey) var entries: [WeightEntry]
    @Query var profiles: [Profile]
    @State private var isWeighing = false
    @State private var isEditing = false

    var body: some View {
        SubPage("Tes pesées", subtitle: subtitle, palette: Theme.leaf, art: "balance", columns: false, spacing: 16) {
            if entries.isEmpty {
                Text("Une pesée par jour, le matin à jeun. La courbe et le rythme arrivent dès la deuxième.")
                    .font(Theme.text(.body)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .marketCard()
            } else {
                figures
                RecalcProposal()
                if entries.count >= 2 { chart }
                history
            }
        }
        .pinnedAction {
            Button { isWeighing = true } label: { IconText("Me peser", icon: "plus") }
                .buttonStyle(.market)
                .accessibilityIdentifier("weighInFromHistory")
        }
        .sheet(isPresented: $isWeighing) { WeighInSheet() }
    }

    private var subtitle: String? {
        guard let first = entries.first else { return nil }
        return entries.count == 1
            ? String(localized: "1 pesée, le \(Format.shortDate(first.day))")
            : String(localized: "\(entries.count) pesées depuis le \(Format.shortDate(first.day))")
    }

    @ViewBuilder private var figures: some View {
        let points = entries.map(\.point), month = entries.filter { $0.day >= model.today.adding(days: -28) }
        let rate = WeightTrend.weeklyLossRate(points)
        TilePair {
            if let first = month.first, let last = month.last, month.count > 1 {
                figure("Depuis 4 semaines", value: "\(Format.signed(last.weightKg - first.weightKg, digits: 1)) kg", note: nil)
            }
            if let rate {
                figure("Rythme moyen", value: "\(Format.signed(-rate, digits: 1)) %", note: "par semaine")
                    .accessibilityIdentifier("weeklyRate")
            }
        }
        if let goal = profiles.first?.goal, WeightTrend.isTooFast(points, goal: goal) {
            NoticeCard(palette: Theme.action, icon: "alert", title: String(localized: "Rythme rapide"), message: String(localized: """
                Plus de 1 % du poids par semaine. Risque de perte musculaire, pense à remonter un peu les calories.
                """))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("tooFast")
        }
    }

    private func figure(_ title: LocalizedStringKey, value: String, note: LocalizedStringKey?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
            Text(verbatim: value).font(Theme.display(27, .heavy, relativeTo: .title2)).tracking(-0.7).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
            if let note { NoteText(note) }
        }
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .marketCard(padding: 16)
        .accessibilityElement(children: .combine)
    }

    private var chart: some View {
        let calendar = model.clock.calendar
        return VStack(spacing: 12) {
            Chart(entries) { entry in
                let date = entry.day.startDate(calendar: calendar)
                LineMark(x: .value("Date", date), y: .value("Poids", entry.weightKg))
                    .foregroundStyle(Theme.leaf.bar)
                    .lineStyle(StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
                if entries.count <= 40 {
                    PointMark(x: .value("Date", date), y: .value("Poids", entry.weightKg))
                        .symbol { Circle().fill(Theme.card).overlay(Circle().strokeBorder(Theme.leaf.bar, lineWidth: 3)).frame(width: 11, height: 11) }
                }
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1.5)).foregroundStyle(Theme.line)
                    AxisValueLabel().font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.ink)
                }
            }
            .frame(height: 210)
            .accessibilityLabel("Courbe de poids, \(entries.count) pesées")
            HStack {
                Text(Format.shortDate(entries[0].day))
                Spacer()
                Text(Format.shortDate(entries[entries.count - 1].day))
            }
            .font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
        }
        .marketCard(padding: 16)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHead("Historique") {
                Button(isEditing ? "Terminé" : "Modifier") { withAnimation(Motion.snappy) { isEditing.toggle() } }
                    .font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.accent)
                    .frame(minHeight: 44)
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("editWeights")
            }
            LazyVStack(spacing: 0) {
                ForEach(Array(entries.enumerated().reversed()), id: \.element.persistentModelID) { index, entry in
                    if index != entries.count - 1 { Rectangle().fill(Theme.line).frame(height: 1) }
                    row(entry, previous: index > 0 ? entries[index - 1] : nil)
                }
            }
            .marketCard(padding: 0)
        }
        .padding(.top, 8)
    }

    /// Suppression derrière « Modifier » ou l'appui long (QA 2026-12) : pas de bouton rouge permanent collé au poids.
    private func row(_ entry: WeightEntry, previous: WeightEntry?) -> some View {
        HStack(spacing: 10) {
            Text(Format.day(entry.day, calendar: model.clock.calendar)).font(Theme.text(.body)).foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let previous {
                let delta = entry.weightKg - previous.weightKg
                Text(verbatim: Format.signed(delta, digits: 1)).font(Theme.text(.footnote, .semibold))
                    .foregroundStyle((profiles.first?.goal).tint(forChange: delta))
            }
            Text(verbatim: "\(Format.number(entry.weightKg)) kg").font(Theme.display(19, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                .monospacedDigit()
            if isEditing {
                RoundButton("Supprimer la pesée du \(Format.weekdayLong(entry.day))", icon: "trash", kind: .clear, tint: Theme.radishInk) {
                    delete(entry)
                }
                .padding(.trailing, -12)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 54)
        .contentShape(Rectangle())
        .contextMenu { Button("Supprimer", systemImage: "trash", role: .destructive) { delete(entry) } }
        .accessibilityElement(children: isEditing ? .contain : .combine)
    }

    private func delete(_ entry: WeightEntry) {
        if model.health.isEnabled { model.health.ignoreWeight(on: entry.day) }
        withAnimation(Motion.snappy) { context.delete(entry) }
        try? context.save()
    }
}
