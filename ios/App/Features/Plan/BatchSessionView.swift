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
        let today = model.today
        let defaultIndex = sessions.first { plan.startDay.adding(days: $0.dayOffset) >= today }?.index ?? sessions.last?.index
        let index = selected ?? defaultIndex
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if sessions.count > 1 {
                    SessionTabs(plan: plan, sessions: sessions, selected: index) { selected = $0 }
                }
                if let session = sessions.first(where: { $0.index == index }) {
                    SessionContentView(plan: plan, content: BatchPlan.content(of: session, in: plan, portions: portions))
                        .id(session.index)
                        .transition(.opacity)
                }
            }
            .animation(Motion.snappy, value: index)
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: Theme.readableWidth)
            .frame(maxWidth: .infinity)
        }
        .overlay {
            // Planning sans session (repas liés remplacés ou régénérés) : jamais de page vide.
            if !sessions.contains(where: { $0.index == index }) {
                EmptyState(
                    title: "Plus de session de batch cooking", systemImage: "frying.pan",
                    message: "Les repas liés ont été remplacés ou régénérés."
                )
                .accessibilityIdentifier("noPrepSession")
            }
        }
        .paperBackground()
        .navigationTitle("Batch cooking")
        .navigationBarTitleDisplayMode(.inline)
        // Déroulé manquant ou périmé : écrit tout de suite.
        .task { model.recipes.fillMissing(in: context) }
    }
}

/// Onglets des sessions : jour et nombre de repas.
private struct SessionTabs: View {
    @Environment(AppModel.self) private var model
    let plan: WeeklyPlan
    let sessions: [PrepSessionDTO]
    let selected: Int?
    let select: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(sessions, id: \.index) { session in
                let isSelected = session.index == selected
                let meals = plan.days.flatMap(\.meals).filter { $0.prepSessionRef == session.index }.count
                Button {
                    select(session.index)
                } label: {
                    VStack(spacing: 2) {
                        Text(Format.day(
                            plan.startDay.adding(days: session.dayOffset), calendar: model.clock.calendar,
                            style: Date.FormatStyle(date: .omitted, time: .omitted).weekday(.abbreviated).day()
                        ))
                        .font(Theme.text(.subheadline, .bold))
                        Text("\(meals) repas")
                            .font(Theme.text(.caption))
                            .opacity(0.8)
                    }
                    .foregroundStyle(isSelected ? Theme.onAccent : Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(isSelected ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(PressableStyle())
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("prepSessionPicker")
    }
}

/// Une session : en-tête, à préparer, déroulé à cocher, repas préparés, conservation.
private struct SessionContentView: View {
    @Environment(AppModel.self) private var model
    @Query private var members: [HouseholdMember]
    let plan: WeeklyPlan
    let content: BatchPlan.Content
    @State private var done: Set<Int> = []

    private var steps: [String] { content.session.displaySteps }
    private var progressKey: String { "prepProgress-\(plan.id)-\(content.session.index)-\(content.signature)" }
    /// Première étape pas encore faite.
    private var currentStep: Int? { steps.indices.first { !done.contains($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            hero
            if !content.ingredients.isEmpty { ingredients }
            stepsCard
            mealsSection
            storageSection
        }
        .onAppear { done = Set(UserDefaults.standard.array(forKey: progressKey) as? [Int] ?? []) }
        .onChange(of: done) { _, new in UserDefaults.standard.set(Array(new).sorted(), forKey: progressKey) }
        .sensoryFeedback(.success, trigger: done.count == steps.count && !steps.isEmpty) { _, finished in finished }
    }

    // MARK: En-tête

    private var hero: some View {
        let finished = !steps.isEmpty && done.count == steps.count
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: finished ? "checkmark" : "frying.pan.fill")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(Theme.onAccent)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 58, height: 58)
                    .background(finished ? Theme.success : Theme.wheatInk, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(Format.day(content.day, calendar: model.clock.calendar))
                        .font(Theme.text(.footnote, .bold))
                        .foregroundStyle(Theme.wheatInk)
                    Text(content.session.title)
                        .font(Theme.display(24, .heavy, relativeTo: .title))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack(spacing: 8) {
                heroStat(Format.shortDuration(content.session.displayDuration), String(localized: "en cuisine"), "timer")
                heroStat("\(content.meals.count)", String(localized: "repas prêts"), "takeoutbag.and.cup.and.straw.fill")
                if let last = content.lastDay {
                    heroStat(Format.weekdayName(last).capitalizedFirst, String(localized: "à manger d'ici"), "calendar")
                }
            }
            if !steps.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.card.opacity(0.7))
                        FillingBar(fraction: Double(done.count) / Double(steps.count), fill: Theme.success)
                    }
                    .frame(height: 8)
                    Text(finished ? "Session terminée, bon appétit !" : "\(done.count) sur \(steps.count) étapes faites")
                        .font(Theme.text(.caption, .semibold))
                        .foregroundStyle(finished ? Theme.success : Theme.wheatInk)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.wheat, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func heroStat(_ value: String, _ label: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Image(systemName: symbol)
                .font(Theme.text(.caption, .semibold))
                .foregroundStyle(Theme.wheatInk)
                .accessibilityHidden(true)
            Text(value)
                .font(Theme.display(17, .heavy, relativeTo: .headline))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(Theme.text(.caption2, .semibold))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card.opacity(0.75), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: À préparer

    private var ingredients: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "À préparer", trailing: String(localized: "\(content.ingredients.count) ingrédients"))
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(content.ingredients, id: \.key) { line in
                    HStack(alignment: .top, spacing: 8) {
                        Circle().fill(line.aisle.dotColor).frame(width: 8, height: 8).padding(.top, 5)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(line.name)
                                .font(Theme.text(.footnote, .semibold))
                                .foregroundStyle(Theme.ink)
                                .lineLimit(2)
                            Text(Format.quantity(line.totalQuantity, unit: line.unit))
                                .font(Theme.text(.caption).monospacedDigit())
                                .foregroundStyle(Theme.muted)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .topLeading)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("prepIngredients")
    }

    // MARK: Déroulé

    private var stepsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionTitle(title: "Déroulé")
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
            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    TimelineStep(
                        number: index + 1, text: step, isDone: done.contains(index), isCurrent: index == currentStep,
                        isLast: index == steps.count - 1
                    ) {
                        if done.contains(index) { done.remove(index) } else { done.insert(index) }
                    }
                }
            }
        }
        .card(padding: 16, radius: 24)
        .accessibilityIdentifier("prepSteps")
    }

    // MARK: Repas préparés

    private var mealsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Repas préparés")
            ForEach(content.mealDays, id: \.key) { day in
                VStack(alignment: .leading, spacing: 6) {
                    Text(Format.weekdayLong(day).capitalizedFirst)
                        .font(Theme.text(.caption, .bold))
                        .foregroundStyle(Theme.muted)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(content.meals.filter { $0.day?.day == day }) { meal in
                                NavigationLink {
                                    MealDetailView(meal: meal)
                                } label: {
                                    MealChip(meal: meal)
                                }
                                .buttonStyle(PressableStyle())
                            }
                        }
                    }
                    .scrollClipDisabled()
                }
            }
        }
        .accessibilityIdentifier("prepMeals")
    }

    // MARK: Conservation

    private var portions: Double { Household.portions(members) }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Conservation")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                tip("timer", String(localized: "Au frigo moins de 2 h après la cuisson"))
                tip("square.stack.3d.up.fill", String(localized: "Petites boîtes peu épaisses, une par repas"))
                tip("thermometer.snowflake", String(localized: "Zone la plus froide, entre 0 et 4 °C"))
                if let last = content.lastDay {
                    tip("calendar.badge.clock", String(localized: "À manger d'ici \(Format.weekdayName(last)), 3 jours au plus"))
                }
            }
            // Riz : 24 h au plus une fois cuit (spec 033, FR-3313).
            let rice = RiceLeftoverText.session(content.session, plan: plan, portions: portions)
            if !rice.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(rice, id: \.self) { line in
                        Label(line, systemImage: "takeoutbag.and.cup.and.straw")
                            .font(Theme.text(.footnote))
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sessionRice")
            }
            Text("Repères Santé publique France (Manger Bouger).")
                .font(Theme.text(.caption2))
                .foregroundStyle(Theme.muted)
        }
    }

    private func tip(_ symbol: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.success)
                .frame(width: 32, height: 32)
                .background(Theme.successSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
            Text(text)
                .font(Theme.text(.footnote, .semibold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Repas préparé : vignette compacte (moment, heure, nom), ouvre le repas.
private struct MealChip: View {
    let meal: Meal

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            MealTile(type: meal.type, size: 36)
            Text([meal.time, meal.type.label].compactMap(\.self).joined(separator: " · "))
                .font(Theme.text(.caption2, .bold))
                .foregroundStyle(meal.type.tileColors.ink)
            Text(meal.name)
                .font(Theme.text(.footnote, .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(width: 150, height: 128, alignment: .topLeading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Étape de la frise : rond relié au suivant, étape en cours mise en avant, coche animée.
struct TimelineStep: View {
    let number: Int
    let text: String
    let isDone: Bool
    let isCurrent: Bool
    let isLast: Bool
    let toggle: () -> Void
    @State private var tick = 0

    var body: some View {
        Button {
            toggle()
            if !isDone { tick += 1 }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 0) {
                    ZStack {
                        Circle()
                            .fill(isDone ? Theme.success : isCurrent ? Theme.accent : Theme.card)
                        Circle()
                            .strokeBorder(isDone ? Theme.success : isCurrent ? Theme.accent : Theme.line, lineWidth: 2)
                        if isDone {
                            Image(systemName: "checkmark").font(Theme.text(.caption, .heavy)).foregroundStyle(.white)
                        } else {
                            Text("\(number)")
                                .font(Theme.text(.caption, .bold))
                                .foregroundStyle(isCurrent ? Theme.onAccent : Theme.muted)
                        }
                    }
                    .frame(width: 30, height: 30)
                    .actionPop(tick)
                    .actionBurst(tick, color: Theme.success, radius: 15)
                    if !isLast {
                        Rectangle()
                            .fill(isDone ? Theme.success.opacity(0.5) : Theme.line)
                            .frame(width: 2)
                            .frame(maxHeight: .infinity)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                Text(text)
                    .font(Theme.text(.subheadline, isCurrent ? .semibold : .regular))
                    .foregroundStyle(isDone ? Theme.muted : Theme.ink)
                    .strikethrough(isDone)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 5)
                    .padding(.horizontal, isCurrent ? 10 : 0)
                    .background(isCurrent ? Theme.accent.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(.bottom, isLast ? 0 : 12)
            }
            // Hauteur du texte : le trait vers l'étape suivante s'étire jusqu'en bas.
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isDone ? .isSelected : [])
        .accessibilityHint(isDone ? Text("Fait") : Text(""))
    }
}
