import ShreddishCore
import SwiftData
import SwiftUI

/// Sessions de batch cooking d'un planning (spec 025, FR-2506) : tout est tiré des repas tels qu'ils sont
/// (repas remplacés ou régénérés compris), pour le foyer entier.
struct PrepSessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var members: [HouseholdMember]
    let plan: WeeklyPlan
    /// Session affichée ; `nil` : la prochaine (aujourd'hui ou plus tard), sinon la dernière.
    @State private var selected: Int?

    init(plan: WeeklyPlan, session: Int? = nil) {
        self.plan = plan
        _selected = State(initialValue: session)
    }

    var body: some View {
        let sessions = plan.prepSessions
        let portions = Household.portions(members)
        let today = model.clock.today
        let defaultIndex = sessions.first { plan.startDay.adding(days: $0.dayOffset) >= today }?.index ?? sessions.last?.index
        let index = selected ?? defaultIndex
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if sessions.count > 1 {
                    Picker("Session", selection: Binding(get: { index ?? 0 }, set: { selected = $0 })) {
                        ForEach(sessions, id: \.index) { session in
                            Text(Format.day(
                                plan.startDay.adding(days: session.dayOffset), calendar: model.clock.calendar,
                                style: Date.FormatStyle(date: .omitted, time: .omitted).weekday(.abbreviated).day()
                            ))
                            .tag(session.index)
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("prepSessionPicker")
                }
                if let session = sessions.first(where: { $0.index == index }) {
                    SessionContentView(plan: plan, content: BatchPlan.content(of: session, in: plan, portions: portions))
                        .id(session.index)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: Theme.readableWidth)
            .frame(maxWidth: .infinity)
        }
        .paperBackground()
        .navigationTitle("Batch cooking")
        .navigationBarTitleDisplayMode(.inline)
        // Déroulé manquant ou périmé : écrit tout de suite.
        .task { model.recipes.fillMissing(in: context) }
    }
}

/// Une session : en-tête, à préparer, déroulé à cocher, repas préparés, conservation.
private struct SessionContentView: View {
    @Environment(AppModel.self) private var model
    let plan: WeeklyPlan
    let content: BatchPlan.Content
    @State private var done: Set<Int> = []

    private var steps: [String] { content.session.displaySteps }
    private var progressKey: String { "prepProgress-\(plan.id)-\(content.session.index)-\(content.signature)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            if !content.ingredients.isEmpty { ingredients }
            stepsCard
            mealsCard
            storageCard
        }
        .onAppear { done = Set(UserDefaults.standard.array(forKey: progressKey) as? [Int] ?? []) }
        .onChange(of: done) { _, new in UserDefaults.standard.set(Array(new).sorted(), forKey: progressKey) }
        .sensoryFeedback(.success, trigger: done.count == steps.count && !steps.isEmpty) { _, finished in finished }
    }

    // MARK: En-tête

    private var header: some View {
        let calendar = model.clock.calendar
        return VStack(alignment: .leading, spacing: 10) {
            Text(Format.day(content.day, calendar: calendar))
                .font(Theme.text(.footnote, .bold))
                .foregroundStyle(Theme.wheatInk)
            Text(content.session.title)
                .font(Theme.display(26, .heavy, relativeTo: .title))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            FlowPills(items: pills)
            if !steps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.line)
                        FillingBar(fraction: Double(done.count) / Double(steps.count), fill: Theme.success)
                    }
                    .frame(height: 8)
                    Text(done.count == steps.count ? "Session terminée" : "\(done.count) sur \(steps.count) étapes faites")
                        .font(Theme.text(.caption, .semibold))
                        .foregroundStyle(done.count == steps.count ? Theme.success : Theme.muted)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card(padding: 18, radius: 24)
    }

    private var pills: [String] {
        var items = [Format.shortDuration(content.session.displayDuration)]
        items.append(String(localized: "\(content.meals.count) repas"))
        if let last = content.lastDay {
            items.append(String(localized: "À manger d'ici \(Format.weekdayName(last))"))
        }
        return items
    }

    // MARK: À préparer

    private var ingredients: some View {
        VStack(alignment: .leading, spacing: 8) {
            ListHeader { Text("À préparer") }
            ForEach(content.ingredients, id: \.key) { line in
                HStack(alignment: .firstTextBaseline) {
                    Text(line.name).font(Theme.text(.subheadline))
                    Spacer(minLength: 8)
                    Text(Format.quantity(line.totalQuantity, unit: line.unit))
                        .font(Theme.text(.subheadline, .semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(Theme.ink)
            }
        }
        .card()
        .accessibilityIdentifier("prepIngredients")
    }

    // MARK: Déroulé

    private var stepsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ListHeader { Text("Déroulé") }
                Spacer()
                if !content.isWritten {
                    if model.recipes.sessionsInFlight.isEmpty {
                        Text("Esquisse").font(Theme.text(.caption, .bold)).foregroundStyle(Theme.muted)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
            }
            if !content.isWritten {
                Text("Le déroulé détaillé, avec les quantités de ta semaine, s'écrit en arrière-plan.")
                    .font(Theme.text(.caption))
                    .foregroundStyle(Theme.muted)
            }
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                StepRow(number: index + 1, text: step, isDone: done.contains(index)) {
                    if done.contains(index) { done.remove(index) } else { done.insert(index) }
                }
            }
        }
        .card()
        .accessibilityIdentifier("prepSteps")
    }

    // MARK: Repas préparés

    private var mealsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            ListHeader { Text("Repas préparés") }
            ForEach(content.mealDays, id: \.key) { day in
                Text(Format.weekdayLong(day).capitalizedFirst)
                    .font(Theme.text(.caption, .bold))
                    .foregroundStyle(Theme.muted)
                ForEach(content.meals.filter { $0.day?.day == day }) { meal in
                    NavigationLink {
                        MealDetailView(meal: meal)
                    } label: {
                        MealCard(meal: meal)
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
        .accessibilityIdentifier("prepMeals")
    }

    // MARK: Conservation

    private var storageCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            ListHeader { Text("Conservation") }
            tip("timer", String(localized: "Au réfrigérateur moins de 2 h après la cuisson."))
            tip("square.stack.3d.up", String(localized: "Petites boîtes peu épaisses, une par repas, avec son jour."))
            tip("thermometer.snowflake", String(localized: "Dans la zone la plus froide, entre 0 et 4 °C."))
            if let last = content.lastDay {
                tip("calendar", String(localized: "À manger d'ici \(Format.weekdayLong(last)) : 3 jours au plus."))
            }
            Text("Repères Santé publique France (Manger Bouger).")
                .font(Theme.text(.caption2))
                .foregroundStyle(Theme.muted)
        }
        .card()
    }

    private func tip(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).font(Theme.text(.subheadline)).foregroundStyle(Theme.ink)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Theme.wheatInk)
        }
    }
}

/// Étape à cocher : rond qui se remplit avec un anneau, texte estompé une fois faite.
private struct StepRow: View {
    let number: Int
    let text: String
    let isDone: Bool
    let toggle: () -> Void
    @State private var tick = 0

    var body: some View {
        Button {
            toggle()
            if !isDone { tick += 1 }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle()
                        .strokeBorder(isDone ? Theme.success : Theme.muted.opacity(0.45), lineWidth: 2)
                        .background(Circle().fill(isDone ? Theme.success : .clear))
                    if isDone {
                        Image(systemName: "checkmark").font(Theme.text(.caption, .heavy)).foregroundStyle(.white)
                    } else {
                        Text("\(number)").font(Theme.text(.caption, .bold)).foregroundStyle(Theme.muted)
                    }
                }
                .frame(width: 28, height: 28)
                .actionPop(tick)
                .actionBurst(tick, color: Theme.success, radius: 14)
                Text(text)
                    .font(Theme.text(.subheadline))
                    .foregroundStyle(isDone ? Theme.muted : Theme.ink)
                    .strikethrough(isDone)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
            .frame(minHeight: 44)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isDone ? .isSelected : [])
        .accessibilityHint(isDone ? "Fait" : "")
    }
}
