import ShreddishCore
import SwiftData
import SwiftUI

/// Sessions de batch cooking d'un planning (spec 025, FR-2506) : tout est tiré des repas tels qu'ils sont
/// (repas remplacés ou régénérés compris), pour le foyer entier.
struct PrepSessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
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
        let session = sessions.first { $0.index == index }
        SubPage("Batch cooking", subtitle: session.map(subtitle), palette: Theme.action, art: session == nil ? nil : "casserole", spacing: 28) {
            if sessions.count > 1, let index {
                SegmentBar(
                    options: sessions.map { .init($0.index, verbatim: tabTitle($0)) },
                    selection: Binding(get: { index }, set: { new in withAnimation(Motion.snappy) { selected = new } })
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("prepSessionPicker")
            }
            if let session {
                SessionContentView(plan: plan, content: BatchPlan.content(of: session, in: plan, portions: portions))
                    .id(session.index)
                    .transition(.opacity)
            } else {
                // Planning sans session (repas liés remplacés ou régénérés) : jamais de page vide.
                VStack(spacing: 10) {
                    FoodImage("casserole", size: 150).modifier(Sway())
                    Text("Plus de session de batch cooking").font(Theme.display(28, .heavy, relativeTo: .title)).foregroundStyle(Theme.ink)
                    Text("Les repas liés ont été remplacés ou régénérés.").font(Theme.text(.body)).foregroundStyle(Theme.muted)
                    Button("Retour à la semaine") { dismiss() }.buttonStyle(.market(.calm)).padding(.top, 14)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("noPrepSession")
            }
        }
        // Déroulé manquant ou périmé : écrit tout de suite.
        .task { model.recipes.fillMissing(in: context) }
    }

    private func mealCount(_ session: PrepSessionDTO) -> Int {
        plan.days.flatMap(\.meals).filter { $0.prepSessionRef == session.index }.count
    }

    /// « Dim 3 · 4 repas ».
    private func tabTitle(_ session: PrepSessionDTO) -> String {
        let day = plan.startDay.adding(days: session.dayOffset)
        return String(localized: "\(Format.weekdayShort(day)) \(day.day) · \(mealCount(session)) repas")
    }

    private func subtitle(_ session: PrepSessionDTO) -> String {
        Format.day(plan.startDay.adding(days: session.dayOffset), calendar: model.clock.calendar).capitalizedFirst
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
        VStack(alignment: .leading, spacing: 28) {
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
        let progress = steps.isEmpty ? 0 : Double(done.count) / Double(steps.count)
        return VStack(alignment: .leading, spacing: 18) {
            Text(content.session.title)
                .font(Theme.display(22, .heavy, relativeTo: .title2)).tracking(-0.4)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(alignment: .top, spacing: 8) {
                stat(Format.shortDuration(content.session.displayDuration), String(localized: "en cuisine"))
                stat("\(content.meals.count)", String(localized: "repas prêts"))
                if let last = content.lastDay {
                    stat(Format.weekdayName(last).capitalizedFirst, String(localized: "à manger d'ici"))
                }
            }
            LunchBoxes(count: content.meals.count, filled: progress)
            if !steps.isEmpty {
                VStack(spacing: 8) {
                    MarketBar(value: progress, fill: Theme.leaf.bar)
                    Text(finished ? "Session terminée, bon appétit !" : "\(done.count) sur \(steps.count) étapes faites")
                        .font(Theme.text(.footnote, .bold))
                        .foregroundStyle(finished ? Theme.leaf.ink : Theme.ink)
                        .contentTransition(.numericText())
                }
                .accessibilityElement(children: .combine)
            }
        }
        .marketCard()
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 1) {
            Text(value).font(Theme.display(24, .heavy, relativeTo: .title2)).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: À préparer

    private var ingredients: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("À préparer", note: String(localized: "\(content.ingredients.count) ingrédients"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 10, alignment: .top)], spacing: 10) {
                ForEach(content.ingredients, id: \.key) { line in
                    VStack(spacing: 3) {
                        FoodImage(FoodArt.art(for: line.name, aisle: line.aisle), size: 46).padding(.bottom, 4)
                        Text(Format.quantity(line.totalQuantity, unit: line.unit)).font(Theme.text(.subheadline, .bold))
                            .foregroundStyle(Theme.ink)
                        Text(line.name).font(Theme.text(.caption)).foregroundStyle(Theme.muted)
                            .lineLimit(2).multilineTextAlignment(.center)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity, minHeight: 118, maxHeight: .infinity)
                    .background(Self.tint(line.aisle).soft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("prepIngredients")
    }

    /// Teinte d'un rayon.
    private static func tint(_ aisle: Aisle) -> MacroPalette {
        switch aisle {
        case .fruitsLegumes: Theme.leaf
        case .viandePoisson: Theme.protein
        case .cremerie, .surgeles: Theme.fat
        case .boulangerie, .epicerie: Theme.budget
        case .autre: Theme.plum
        }
    }

    // MARK: Déroulé

    private var stepsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHead("Déroulé") {
                if !content.isWritten {
                    if model.recipes.sessionsInFlight.isEmpty { Tag("Esquisse") } else { RadishLoader(height: 40, slices: 3) }
                }
            }
            if !content.isWritten {
                NoteText("Le déroulé détaillé, avec les quantités de ta semaine, s'écrit en arrière-plan.").padding(.horizontal, 4)
            }
            VStack(spacing: 0) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    TimelineStep(
                        number: index + 1, text: step, isDone: done.contains(index), isCurrent: index == currentStep,
                        isLast: index == steps.count - 1
                    ) {
                        withAnimation(Motion.snappy) {
                            if done.contains(index) { done.remove(index) } else { done.insert(index) }
                        }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("prepSteps")
    }

    // MARK: Repas préparés

    private var mealsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Repas préparés")
            RowCard {
                ForEach(content.meals) { meal in
                    NavigationLink { MealDetailView(meal: meal) } label: {
                        MarketRow(
                            title: Text(meal.name),
                            detail: [meal.day.map { Format.weekdayName($0.day).capitalizedFirst }, meal.type.label, meal.time]
                                .compactMap(\.self).joined(separator: " · ")
                        ) {
                            MealArtTile(type: meal.type, arts: meal.arts(2), size: 50)
                        } trailing: { RowChevron() }
                    }
                    .buttonStyle(PressableStyle())
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("prepMeals")
    }

    // MARK: Conservation

    private var portions: Double { Household.portions(members) }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Conservation").font(Theme.display(20, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            tip("clock", String(localized: "Au frigo moins de 2 h après la cuisson"))
            tip("box", String(localized: "Petites boîtes peu épaisses, une par repas"))
            tip("snow", String(localized: "Zone la plus froide, entre 0 et 4 °C"))
            if let last = content.lastDay {
                tip("cal", String(localized: "À manger d'ici \(Format.weekdayName(last)), 3 jours au plus"))
            }
            // Riz : 24 h au plus une fois cuit (spec 033, FR-3313).
            let rice = RiceLeftoverText.session(content.session, plan: plan, portions: portions)
            if !rice.isEmpty {
                Rectangle().fill(Theme.fat.ink.opacity(0.15)).frame(height: 1)
                HStack(alignment: .top, spacing: 12) {
                    FoodImage("riz", size: 36)
                    VStack(alignment: .leading, spacing: 8) { ForEach(rice, id: \.self) { Text($0) } }
                        .font(Theme.text(.subheadline))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sessionRice")
            }
            Text("Repères Santé publique France (Manger Bouger).").font(Theme.text(.footnote)).foregroundStyle(Theme.fat.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .softCard(Theme.fat)
    }

    private func tip(_ icon: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Ico(icon, size: 21).foregroundStyle(Theme.fat.ink)
            Text(text).font(Theme.text(.subheadline)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Boîtes repas qui se remplissent avec les étapes faites.
private struct LunchBoxes: View {
    let count: Int
    let filled: Double

    var body: some View {
        let shown = min(count, 10)
        let full = Int((Double(shown) * filled).rounded(.down))
        HStack(spacing: 7) {
            ForEach(0..<shown, id: \.self) { index in
                let isFull = index < full
                VStack(spacing: 2) {
                    Capsule().fill(Theme.accent).frame(height: 6).offset(y: isFull ? 0 : -3)
                    UnevenRoundedRectangle(bottomLeadingRadius: 8, bottomTrailingRadius: 8, style: .continuous)
                        .fill(Theme.carbs.bar).frame(height: 16).padding(.horizontal, 2)
                }
                .opacity(isFull ? 1 : 0.28)
                .scaleEffect(isFull ? 1 : 0.94)
                .motion(.spring(duration: 0.45, bounce: 0.5).delay(Double(index) * 0.04), value: isFull)
            }
        }
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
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
            HStack(alignment: .top, spacing: 14) {
                VStack(spacing: 0) {
                    ZStack {
                        Circle().fill(isDone ? Theme.check : isCurrent ? Theme.accent : Theme.well)
                        if isDone {
                            Ico("check", size: 20).foregroundStyle(.white)
                        } else {
                            Text(verbatim: "\(number)")
                                .font(Theme.text(.subheadline, .bold))
                                .foregroundStyle(isCurrent ? Theme.onAccent : Theme.ink)
                        }
                    }
                    .frame(width: 36, height: 36)
                    .actionPop(tick)
                    .actionBurst(tick, color: Theme.check, radius: 18)
                    if !isLast {
                        Capsule()
                            .fill(isDone ? Theme.check.opacity(0.45) : Theme.line)
                            .frame(width: 3)
                            .frame(maxHeight: .infinity)
                            .padding(.vertical, 3)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
                Text(text)
                    .font(Theme.text(.body, isCurrent ? .bold : .regular))
                    .foregroundStyle(isDone ? Theme.muted : Theme.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 7)
                    .padding(.bottom, isLast ? 0 : 22)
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
