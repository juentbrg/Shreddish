import ShreddishCore
import SwiftData
import SwiftUI

/// Semaine affichée : précédente, dates, suivante ou « + » au bout de la dernière.
struct WeekNavigator: View {
    let weeks: [WeeklyPlan]
    let selected: WeeklyPlan
    let today: LocalDay
    let palette: MacroPalette
    /// Planifier la semaine suivante, proposé au bout de la dernière semaine.
    var planNext: (() -> Void)?
    let select: (UUID) -> Void

    private var index: Int { weeks.firstIndex { $0.id == selected.id } ?? 0 }

    private var status: String {
        selected.contains(today)
            ? String(localized: "Semaine en cours")
            : selected.startDay > today ? String(localized: "Semaine à venir") : String(localized: "Semaine passée")
    }

    var body: some View {
        HStack(spacing: 8) {
            arrow("left", label: "Semaine précédente", id: "previousWeek", target: index - 1)
            VStack(spacing: 0) {
                Text(status)
                    .font(Theme.text(.subheadline, .bold))
                    .foregroundStyle(Theme.ink)
                    .accessibilityIdentifier("weekStatus")
                Text(Format.shortRange(selected.startDay, selected.endDay))
                    .font(Theme.text(.footnote))
                    .foregroundStyle(palette.ink)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            if index == weeks.count - 1, let planNext {
                Button(action: planNext) {
                    Ico("plus", size: 20)
                        .foregroundStyle(palette.soft)
                        .frame(width: 36, height: 36)
                        .background(palette.ink, in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SpringPressStyle())
                .accessibilityLabel("Planifier la semaine suivante")
                .accessibilityIdentifier("navPlanNext")
            } else {
                arrow("right", label: "Semaine suivante", id: "nextWeek", target: index + 1)
            }
        }
        .frame(minHeight: 44)
    }

    private func arrow(_ icon: String, label: LocalizedStringKey, id: String, target: Int) -> some View {
        let enabled = weeks.indices.contains(target)
        return RoundButton(label, icon: icon, kind: .clear, tint: enabled ? Theme.ink : Theme.muted.opacity(0.35)) {
            if enabled { select(weeks[target].id) }
        }
        .disabled(!enabled)
        .accessibilityIdentifier(id)
    }
}

/// Jours de la semaine : anneau vert rempli par les repas mangés ; 7 cases visibles, défilement au-delà ; identifiants
/// relatifs à aujourd'hui (`journal-day-0`, `journal-day--1`…).
struct JournalDayStrip: View {
    let days: [DayPlan]
    let selected: Int?
    let today: LocalDay
    let select: (Int) -> Void

    var body: some View {
        Group {
            if days.count <= 7 {
                HStack(spacing: 4) { cells }
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 4) {
                            cells.containerRelativeFrame(.horizontal, count: 7, spacing: 4)
                        }
                        .scrollTargetLayout()
                    }
                    .frame(height: 68)
                    .scrollIndicators(.hidden)
                    .scrollTargetBehavior(.viewAligned)
                    .onAppear { if let selected { proxy.scrollTo(selected, anchor: .center) } }
                    .onChange(of: selected) { _, key in
                        if let key { withAnimation(Motion.snappy) { proxy.scrollTo(key, anchor: .center) } }
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var cells: some View {
        ForEach(days, id: \.dayKey) { day in
            let isSelected = day.dayKey == selected
            Button {
                select(day.dayKey)
            } label: {
                DayCell(day: day.day, progress: Self.progress(day), isSelected: isSelected, isToday: day.day == today)
            }
            .buttonStyle(SpringPressStyle())
            .accessibilityLabel(DayCell.label(day.day, today: today))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier("journal-day-\(day.day.days(since: today))")
            .id(day.dayKey)
        }
    }

    /// Part des repas du jour mangés, 0 à 1.
    static func progress(_ day: DayPlan) -> Double {
        let meals = day.meals
        guard !meals.isEmpty else { return 0 }
        return meals.reduce(0) { $0 + ($1.status == .eaten ? $1.eatenFraction ?? 1 : 0) } / Double(meals.count)
    }
}

/// Case d'un jour : jour court, numéro dans son anneau ; encre foncée une fois choisie.
struct DayCell: View {
    let day: LocalDay
    var progress = 0.0
    let isSelected: Bool
    var isToday = false

    static func label(_ day: LocalDay, today: LocalDay) -> String {
        Format.weekdayLong(day) + (day == today ? String(localized: ", aujourd'hui") : "")
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(Format.weekdayShort(day))
                .font(Theme.text(.footnote, isToday || isSelected ? .bold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            Text(verbatim: "\(day.day)")
                .font(Theme.display(16, .bold, relativeTo: .callout))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .frame(width: 34, height: 34)
                .background {
                    Circle().inset(by: 3).stroke(isSelected ? Theme.paper.opacity(0.22) : Theme.ink.opacity(0.16), lineWidth: 2.5)
                    Circle().inset(by: 3).trim(from: 0, to: progress)
                        .stroke(Theme.leaf.bar, style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .motion(.spring(duration: 0.6), value: progress)
                }
        }
        .foregroundStyle(isSelected ? Theme.paper : Theme.ink)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 66)
        .background(isSelected ? Theme.ink : .clear, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .bottom) {
            if isToday, !isSelected { Circle().fill(Theme.accent).frame(width: 5, height: 5).offset(y: 1) }
        }
        .contentShape(Rectangle())
    }
}

/// « La semaine » : cible par jour, courses estimées, sessions de batch cooking.
struct WeekCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var allPreferences: [Preferences]
    /// Foyer : budget saisi par portion × portions (2026-12-15).
    @Query private var members: [HouseholdMember]
    let plan: WeeklyPlan
    /// Courses ouvrables depuis la carte (planning actif).
    var opensShopping = true

    var body: some View {
        // Décodés une fois (JSON stocké) : cibles et sessions de batch cooking.
        let targets = plan.targets
        VStack(alignment: .leading, spacing: 8) {
            SectionHead("La semaine", note: String(localized: "\(plan.days.reduce(0) { $0 + $1.meals.count }) repas"))
            EvenRow(spacing: 12) {
                if let targets {
                    stat("Cible par jour", value: Format.number(Double(targets.targetKcal), digits: 0)) {
                        Text("P \(targets.proteinG) · G \(targets.carbsG) · L \(targets.fatG)")
                            .font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                    }
                }
                if let preferences = allPreferences.first {
                    if opensShopping, plan.isCurrent {
                        Button { model.selectedTab = .shopping } label: { shopping(preferences) }.buttonStyle(PressableStyle())
                    } else {
                        shopping(preferences)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            if !plan.prepSessions.isEmpty { PrepRow(plan: plan) }
        }
    }

    private func shopping(_ preferences: Preferences) -> some View {
        // Même ticket que l'onglet Courses : tous les repas, mangés compris (spec 019, FR-1904).
        let summary = PlanStore.fullShoppingSummary(for: plan, in: context)
        let days = plan.days.count, portions = Household.portions(members)
        let status = BudgetStatus(
            cost: summary.checkoutEur, preferences: preferences, days: days, portions: portions, stock: summary.keptEur
        )
        return stat("Courses estimées", value: Format.cost(summary.checkoutEur)) {
            BudgetBar(summary: summary, preferences: preferences, days: days, portions: portions).frame(height: 6).padding(.vertical, 4)
            Text(status.text).font(Theme.text(.footnote, .semibold)).foregroundStyle(status.ink)
        }
    }

    private func stat(_ title: LocalizedStringKey, value: String, @ViewBuilder detail: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
            Text(value)
                .font(Theme.display(28, .heavy, relativeTo: .title2))
                .tracking(-0.6)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            detail()
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .marketCard(padding: 16)
        .accessibilityElement(children: .combine)
    }
}

/// Batch cooking de la semaine, ou du jour (spec 025) : ouvre la session.
struct PrepRow: View {
    let plan: WeeklyPlan
    /// Session d'un jour précis ; `nil` : toutes.
    var session: PrepSessionDTO?
    var isToday = false

    var body: some View {
        let sessions = session.map { [$0] } ?? plan.prepSessions
        NavigationLink {
            if let session { PrepSessionView(plan: plan, session: session.index) } else { PrepSessionView(plan: plan) }
        } label: {
            HStack(spacing: 13) {
                FoodImage("casserole", size: 42)
                VStack(alignment: .leading, spacing: 1) {
                    title(sessions).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                    Text(verbatim: sessions.map(detail).joined(separator: " · "))
                        .font(Theme.text(.footnote)).foregroundStyle(Theme.leaf.ink)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Ico("right", size: 18).foregroundStyle(Theme.ink)
            }
            .softCard(Theme.leaf, padding: 14, radius: 22)
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier(session == nil ? "weekPrep" : "prepSessionBanner")
    }

    private func title(_ sessions: [PrepSessionDTO]) -> Text {
        if session != nil { return Text(isToday ? "Batch cooking aujourd'hui" : "Batch cooking ce jour") }
        guard sessions.count == 1 else { return Text("Batch cooking") }
        return Text("Batch cooking \(Format.weekdayName(plan.startDay.adding(days: sessions[0].dayOffset)))")
    }

    private func detail(_ session: PrepSessionDTO) -> String {
        let meals = plan.days.flatMap(\.meals).filter { $0.prepSessionRef == session.index }.count
        if self.session != nil || plan.prepSessions.count == 1 {
            return String(localized: "\(meals) repas préparés · \(Format.shortDuration(session.displayDuration))")
        }
        let day = Format.weekdayShort(plan.startDay.adding(days: session.dayOffset)).capitalizedFirst
        return String(localized: "\(day) : \(meals) repas")
    }
}

/// Bouton « Planifier la suite », dès le lendemain du planning.
struct PlanNextButton: View {
    let start: LocalDay
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Ico("cal", size: 22)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Planifier la suite")
                    Text("dès le \(Format.weekdayLong(start))").font(Theme.text(.footnote, .medium))
                }
                .multilineTextAlignment(.leading)
            }
            .frame(minHeight: 44)
        }
        .buttonStyle(.market)
        .accessibilityIdentifier("planNextWeek")
    }
}
