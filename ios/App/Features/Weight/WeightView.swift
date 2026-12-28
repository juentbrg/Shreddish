import Charts
import ShreddishCore
import SwiftData
import SwiftUI

/// Suivi du poids, ouvert depuis le profil : pesée, rythme, courbe, historique (US6, FR-016, FR-017).
struct WeightView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.dayKey) var entries: [WeightEntry]
    @Query var profiles: [Profile]
    /// Ouvert par « Peser » ou le rappel de pesée : champ du poids prêt à la saisie.
    var focusEntry = false

    var body: some View {
        List {
            WeightEntrySection(focusOnAppear: focusEntry)
            WeightTrendSection(entries: entries, goal: profiles.first?.goal)
            if entries.count >= 2 { chartSection }
            historySection
        }
        .themedList()
        .navigationTitle("Suivi du poids")
        .toolbar {
            if !entries.isEmpty { ToolbarItem(placement: .topBarTrailing) { EditButton() } }
        }
        .keyboardDoneButton()
    }

    private var chartSection: some View {
        ThemedSection("Évolution") {
            Chart(entries) { entry in
                LineMark(
                    x: .value("Date", entry.day.startDate(calendar: model.clock.calendar)),
                    y: .value("Poids", entry.weightKg)
                )
                .interpolationMethod(.catmullRom)
                PointMark(
                    x: .value("Date", entry.day.startDate(calendar: model.clock.calendar)),
                    y: .value("Poids", entry.weightKg)
                )
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 200)
            .accessibilityLabel("Courbe de poids, \(entries.count) pesées")
        }
    }

    private var historySection: some View {
        ThemedSection("Historique") {
            ForEach(entries.reversed()) { entry in
                // Suppression par balayage ou « Modifier » (QA 2026-12) : plus de bouton rouge permanent collé au poids.
                LabeledContent(Format.day(entry.day, calendar: model.clock.calendar), value: "\(Format.number(entry.weightKg)) kg")
            }
            .onDelete { offsets in
                let reversed = Array(entries.reversed())
                for index in offsets { context.delete(reversed[index]) }
                try? context.save()
            }
        }
    }
}

/// Pesée du jour, ou d'un jour passé oublié (2026-12-23, FR-016b), et proposition de recalcul des cibles (profil et suivi du poids).
struct WeightEntrySection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.dayKey) var entries: [WeightEntry]
    @Query var profiles: [Profile]
    var focusOnAppear = false
    @State private var input = ""
    /// Jour passé choisi ; nil : aujourd'hui.
    @State private var pastDay: LocalDay?
    @FocusState private var inputFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Pesée enregistrée : coche qui apparaît avec un anneau, retour haptique.
    @State private var savedTick = 0
    @State private var pendingRecalc: Double?
    /// Pesée (jour et poids) dont le recalcul a été remis à plus tard : pas reproposée.
    @AppStorage("weightRecalcDismissed") private var dismissedWeighIn = ""

    var body: some View {
        Group { content }
            .onAppear(perform: proposeLatestWeighIn)
            .task {
                guard focusOnAppear else { return }
                // Après la transition de navigation : clavier ouvert sur le champ du poids.
                try? await Task.sleep(for: .milliseconds(500))
                inputFocused = true
            }
            .onChange(of: entries.last?.weightKg) { proposeLatestWeighIn() }
    }

    /// Date de la pesée : aujourd'hui, ou un jour des 12 derniers mois.
    private var dayPicker: some View {
        let calendar = model.clock.calendar
        let today = model.today
        return DatePicker("Date", selection: Binding(
            get: { (pastDay ?? today).startDate(calendar: calendar) },
            set: {
                let day = LocalDay(date: $0, calendar: calendar)
                pastDay = day < today ? day : nil
            }
        ), in: today.adding(days: -WeightEntry.pastDays).startDate(calendar: calendar)...model.clock.now, displayedComponents: .date)
            .environment(\.locale, Format.locale)
            .accessibilityIdentifier("weightDate")
    }

    @ViewBuilder private var content: some View {
        Section {
            dayPicker
            // Très grandes tailles : bouton sous le champ plutôt que « Enregi/strer » coupé.
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout())
            layout {
                TextField(pastDay == nil ? "Poids du jour (kg)" : "Poids (kg)", text: $input)
                    .keyboardType(.decimalPad)
                    .focused($inputFocused)
                    .accessibilityIdentifier("weightInput")
                if savedTick > 0 && input.isEmpty {
                    SavedCheckmark(trigger: savedTick)
                        .transition(.scale.combined(with: .opacity))
                }
                Button("Enregistrer", action: save)
                    .buttonStyle(CompactButtonStyle())
                    .disabled(parsedInput == nil)
                    .accessibilityIdentifier("saveWeight")
            }
            .sensoryFeedback(.success, trigger: savedTick)
        } header: {
            ListHeader {
                Text("Pesée")
            }
        } footer: {
            ListFooter {
                if let pastDay, let existing = entries.first(where: { $0.dayKey == pastDay.key }) {
                    Text("Déjà \(Format.number(existing.weightKg)) kg ce jour-là : remplacé à l'enregistrement.")
                } else if let last = entries.last {
                    // Date en milieu de phrase, mois en toutes lettres : ni majuscule ni point d'abréviation avant le point.
                    let day = Format.weekdayLong(last.day)
                    Text("Dernière pesée : \(Format.number(last.weightKg)) kg, \(day). Une par jour, le matin à jeun.")
                } else {
                    Text("Une pesée par jour, le matin à jeun.")
                }
            }
        }
        if let weight = pendingRecalc, let profile = profiles.first {
            recalcSection(weight: weight, profile: profile)
        }
    }

    /// Dernière pesée, saisie ici, sur la montre ou importée d'Apple Santé (FR-017) : recalcul proposé si elle
    /// diffère du poids du profil.
    private func proposeLatestWeighIn() {
        guard pendingRecalc == nil, let last = entries.last, let profile = profiles.first,
              abs(profile.weightKg - last.weightKg) >= 0.1, weighInKey(last) != dismissedWeighIn else { return }
        pendingRecalc = last.weightKg
    }

    private func weighInKey(_ entry: WeightEntry) -> String { "\(entry.dayKey)=\(entry.weightKg)" }

    private func recalcSection(weight: Double, profile: Profile) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("Recalculer tes cibles avec \(Format.number(weight)) kg ?")
                    .font(Theme.text(.headline, .semibold))
                if let current = profile.targets(clock: model.clock) {
                    let kcal = Format.kcal(Double(current.targetKcal))
                    Text("Cible actuelle : \(kcal) (calculée sur \(Format.number(profile.weightKg)) kg).")
                        .font(Theme.text(.subheadline))
                        .foregroundStyle(Theme.muted)
                }
                HStack {
                    Button("Recalculer mes cibles") {
                        profile.weightKg = weight
                        try? context.save()
                        pendingRecalc = nil
                    }
                    .buttonStyle(CompactButtonStyle())
                    .accessibilityIdentifier("recalcTargets")
                    Button("Plus tard") {
                        if let last = entries.last { dismissedWeighIn = weighInKey(last) }
                        pendingRecalc = nil
                    }
                        .buttonStyle(CompactButtonStyle(prominent: false))
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var parsedInput: Double? {
        guard let value = Format.parse(input), NutritionCalculator.weightRange.contains(value) else { return nil }
        return value
    }

    private func save() {
        guard let weight = parsedInput else { return }
        let isLatest = WeightEntry.log(weight, on: pastDay ?? model.today, at: model.clock.now, in: context)
        try? context.save()
        withAnimation(.spring(duration: 0.4, bounce: 0.4)) {
            input = ""
            // Retour à aujourd'hui : pesée du jour à la suite, sans remplacer le jour passé.
            pastDay = nil
            savedTick += 1
        }
        // Pesée antérieure à la dernière : poids actuel inchangé, pas de recalcul.
        if isLatest, let profile = profiles.first, abs(profile.weightKg - weight) >= 0.1 {
            pendingRecalc = weight
        }
    }
}

/// Rythme de perte ou de prise et alerte si trop rapide.
struct WeightTrendSection: View {
    let entries: [WeightEntry]
    let goal: Goal?

    var body: some View {
        let points = entries.map(\.point)
        if let rate = WeightTrend.weeklyLossRate(points) {
            ThemedSection("Rythme") {
                LabeledContent(
                    rate >= 0 ? String(localized: "Perte moyenne") : String(localized: "Prise moyenne"),
                    value: String(localized: "\(Format.number(abs(rate), digits: 2)) % / semaine")
                )
                if let goal, WeightTrend.isTooFast(points, goal: goal) {
                    Label(
                        """
                            Rythme rapide : plus de 1 % du poids par semaine. Risque de perte musculaire, pense à \
                            remonter un peu les calories.
                            """,
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(Theme.tomato)
                    .accessibilityIdentifier("tooFast")
                }
            }
        }
    }
}

/// Coche « pesée enregistrée » : saute avec un anneau à l'apparition, puis à chaque nouvelle pesée.
private struct SavedCheckmark: View {
    let trigger: Int
    @State private var tick = 0

    var body: some View {
        Image(systemName: "checkmark.circle.fill")
            .font(.title3)
            .foregroundStyle(Theme.success)
            .actionPop(tick)
            .actionBurst(tick, color: Theme.success, radius: 12)
            .onAppear { tick += 1 }
            .onChange(of: trigger) { tick += 1 }
            .accessibilityLabel("Pesée enregistrée")
    }
}
