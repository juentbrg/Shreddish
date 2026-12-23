import ShreddishCore
import SwiftData
import SwiftUI

/// Carte de l'eau bue (spec 034, FR-3403) : progression du jour, plan, saisie rapide, 7 derniers jours.
struct HydrationCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    /// Saisies de l'app : la carte se recalcule à chaque ajout ou annulation.
    @Query(sort: \WaterEntry.drankAt) private var entries: [WaterEntry]
    let day: LocalDay
    @State private var askOther = false
    @State private var otherText = ""

    var body: some View {
        let hydration = model.hydration
        let today = model.today
        let isToday = day == today
        let first = today.adding(days: -6)
        let totals = hydration.drunk(from: min(first, day), to: max(today, day), in: context)
        let drunk = totals[day] ?? 0
        let goal = hydration.goalMl(in: context, includeTodayActivity: isToday)
        let window = hydration.settings.window
        let todayEntries = entries.filter { $0.dayKey == today.key }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Label(isToday ? "Eau bue aujourd'hui" : "Eau bue ce jour", systemImage: "drop.fill")
                    .font(Theme.text(.footnote, .medium))
                    .foregroundStyle(Theme.muted)
                Spacer()
                if drunk >= goal {
                    Text("Objectif atteint")
                        .font(Theme.text(.caption, .bold))
                        .foregroundStyle(Theme.success)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.successSoft, in: Capsule())
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.ml(drunk))
                    .font(Theme.display(30, .heavy, relativeTo: .title))
                    .lineLimit(1)
                    .layoutPriority(1)
                Text("/ \(Format.ml(goal))")
                    .font(Theme.text(.callout))
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("hydrationProgress")
            ProgressBar(value: Double(drunk) / Double(max(goal, 1)), fill: Theme.fat.bar, track: Theme.line, height: 8)
            if isToday {
                if drunk < goal {
                    let minutes = Calendar.current.component(.hour, from: model.clock.now) * 60
                        + Calendar.current.component(.minute, from: model.clock.now)
                    let expected = HydrationPlan.expectedMl(at: minutes, goalMl: goal, window: window)
                    Text("Prévu à cette heure : \(Format.ml(expected))")
                        .font(Theme.text(.footnote))
                        .foregroundStyle(drunk + hydration.settings.glassMl <= expected ? Theme.tomatoInk : Theme.muted)
                }
                actions(hasEntries: !todayEntries.isEmpty)
            }
            history(totals, goal: goal)
        }
        .foregroundStyle(Theme.ink)
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("hydrationCard")
        .alert("Autre quantité", isPresented: $askOther) {
            TextField("ml", text: $otherText)
                .keyboardType(.numberPad)
                .accessibilityIdentifier("hydrationOtherAmount")
            Button("Ajouter") {
                if let ml = Int(otherText.filter(\.isNumber)), (1...3000).contains(ml) {
                    Task { await model.hydration.add(ml: ml, context: context) }
                }
                otherText = ""
            }
            Button("Annuler", role: .cancel) { otherText = "" }
        } message: {
            Text("Quantité bue, en ml.")
        }
        .sensoryFeedback(.success, trigger: entries.count) { old, new in new > old }
    }

    /// « + 1 verre » en premier, seul sur sa ligne ; autre quantité et annulation dessous.
    private func actions(hasEntries: Bool) -> some View {
        let glass = model.hydration.settings.glassMl
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await model.hydration.add(ml: glass, context: context) }
            } label: {
                Text("+ 1 verre (\(Format.ml(glass)))")
            }
            .buttonStyle(PillButtonStyle())
            .accessibilityIdentifier("hydrationAddGlass")
            HStack(spacing: 8) {
                Button("Autre quantité") { askOther = true }
                    .buttonStyle(CompactButtonStyle(prominent: false))
                    .accessibilityIdentifier("hydrationOther")
                if hasEntries {
                    Button("Annuler") {
                        Task { await model.hydration.undoLast(context: context) }
                    }
                    .buttonStyle(CompactButtonStyle(prominent: false))
                    .accessibilityIdentifier("hydrationUndo")
                    .accessibilityLabel("Annuler la dernière saisie d'eau")
                }
            }
        }
    }

    /// Eau bue des 7 derniers jours (FR-3403).
    private func history(_ totals: [LocalDay: Int], goal: Int) -> some View {
        let today = model.today
        return VStack(alignment: .leading, spacing: 6) {
            Text("7 derniers jours")
                .font(Theme.text(.caption, .semibold))
                .foregroundStyle(Theme.muted)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach((-6...0).map { today.adding(days: $0) }, id: \.key) { day in
                    let ml = totals[day] ?? 0
                    VStack(spacing: 4) {
                        GeometryReader { proxy in
                            VStack {
                                Spacer(minLength: 0)
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(ml >= goal ? Theme.success : Theme.fat.bar)
                                    .frame(height: max(2, proxy.size.height * min(Double(ml) / Double(max(goal, 1)), 1)))
                            }
                        }
                        .frame(height: 36)
                        .background(Theme.line, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        Text(Format.weekdayShort(day))
                            .font(Theme.text(.caption2, day == self.day ? .bold : .regular))
                            .foregroundStyle(day == self.day ? Theme.ink : Theme.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(Format.weekdayLong(day)) : \(Format.ml(ml))")
                }
            }
        }
    }
}
