import ShreddishCore
import SwiftData
import SwiftUI

/// Bascule entre semaine en cours et semaine à venir.
struct WeekNavigator: View {
    let weeks: [WeeklyPlan]
    let selected: WeeklyPlan
    let today: LocalDay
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
            arrow("chevron.left", label: "Semaine précédente", id: "previousWeek", target: index - 1)
            VStack(spacing: 1) {
                Text(status)
                    .font(Theme.text(.caption, .bold))
                    .foregroundStyle(selected.contains(today) ? Theme.accent : Theme.muted)
                    .accessibilityIdentifier("weekStatus")
                Text(Format.shortRange(selected.startDay, selected.endDay))
                    .font(Theme.text(.subheadline, .semibold))
                    .foregroundStyle(Theme.ink)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            if index == weeks.count - 1, let planNext {
                Button(action: planNext) {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .foregroundStyle(Theme.onAccent)
                        .background(Theme.accent, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Planifier la semaine suivante")
                .accessibilityIdentifier("navPlanNext")
            } else {
                arrow("chevron.right", label: "Semaine suivante", id: "nextWeek", target: index + 1)
            }
        }
        .padding(6)
        .background(Theme.card, in: Capsule())
    }

    private func arrow(_ symbol: String, label: LocalizedStringKey, id: String, target: Int) -> some View {
        let enabled = weeks.indices.contains(target)
        return Button {
            if enabled { select(weeks[target].id) }
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .foregroundStyle(enabled ? Theme.ink : Theme.muted.opacity(0.4))
                .background(Theme.paper, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

/// Bandeaux au-dessus des repas : avertissement de la dernière action, budget, cibles ajustées, aliments bannis. `plan` :
/// planning affiché, `nil` un jour sans planning (alertes générales seulement).
struct PlanBanners: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query var profiles: [Profile]
    @Query var allPreferences: [Preferences]
    /// Foyer : budget saisi par portion × portions (2026-12-15).
    @Query var members: [HouseholdMember]
    let plan: WeeklyPlan?
    /// Astuce d'économie du jour : vue semaine et historique, pas au-dessus des repas à cocher.
    var showsTip = true
    /// Bandeau du budget effacé : vue recalculée (réglage de l'appareil, non observé).
    @State private var noticeRevision = 0

    var body: some View {
        if plan?.isCurrent != false, let warning = model.warningMessage, model.warningPlanID == nil || model.warningPlanID == plan?.id {
            WarningBanner(text: warning)
        }
        // Budget : d'après les courses du foyer, jamais dans l'avertissement de la dernière action.
        if let plan, let notice = budgetNotice(plan) {
            if notice.standing.isAlert {
                WarningBanner(
                    text: notice.text, actionTitle: "Réduire le coût", action: { reduceCost(plan) },
                    dismiss: { dismissNotice(notice.standing, plan: plan) }
                )
            } else {
                InfoBanner(text: notice.text) { dismissNotice(notice.standing, plan: plan) }
            }
        }
        if plan?.isCurrent != false {
            // Ajustement auto des cibles (spec 002, US2) : vu à l'ouverture, pas seulement dans Profil.
            if let message = model.calibrationMessage {
                HStack(alignment: .top) {
                    Label(message, systemImage: "scalemass.fill")
                        .font(Theme.text(.subheadline))
                        .foregroundStyle(Theme.success)
                    Spacer(minLength: 8)
                    Button("Fermer", systemImage: "xmark") { model.calibrationMessage = nil }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Theme.muted)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .card()
            }
            BannedMealsBanner()
            if showsTip { SavingTipCard(today: model.today) }
        }
    }

    /// Repas les plus chers remplacés par moins cher (spec 027), sur proposition après une génération trop chère.
    private func reduceCost(_ plan: WeeklyPlan) {
        guard let profile = profiles.first, let preferences = allPreferences.first else { return }
        let generator = model.generator
        let context = context
        Task {
            let message = String(localized: "Courses allégées en préparation…")
            await model.run(message, recipesIn: context, queued: .reduceCost(planID: plan.id)) { () async throws(AIError) -> [ValidationIssue] in
                try await generator.reduceCost(of: plan, profile: profile, preferences: preferences, in: context)
            }
        }
    }

    /// Bandeau du budget, tant que les courses ne sont pas validées (planning en cours ou à venir), vu à chaque
    /// ouverture et pas seulement après une action (spec 027) : au-dessus du plafond, alerte avec « Réduire le coût » ;
    /// au-dessus du budget mais sous le plafond (ou au-delà par le seul stock), information neutre (2026-12-15).
    /// Montants du foyer, comme la carte des courses. Effaçable, par planning, jusqu'au changement de position.
    private func budgetNotice(_ plan: WeeklyPlan) -> (standing: BudgetStanding, text: String)? {
        _ = noticeRevision
        guard plan.endDay >= model.today, let preferences = allPreferences.first,
              !PlanStore.isShoppingValidated(plan, in: context) else { return nil }
        let summary = PlanStore.fullShoppingSummary(for: plan, in: context)
        let status = BudgetStatus(
            cost: summary.checkoutEur, preferences: preferences, days: plan.days.count,
            portions: Household.portions(members), stock: summary.keptEur
        )
        guard BudgetNotice.isShown(status.standing, planId: plan.id) else { return nil }
        let cost = Format.cost(summary.checkoutEur)
        let budget = Format.money(status.budget), ceiling = Format.money(status.ceiling)
        let text = switch status.standing {
        case .inBudget: ""
        case .overBudget:
            String(localized: "Courses estimées à \(cost), un peu au-dessus de ton budget de \(budget) (plafond \(ceiling)).")
        case .stockOverCeiling:
            String(localized: """
                Courses estimées à \(cost), dont \(Format.cost(summary.keptEur)) de réserve pour les semaines suivantes : \
                ce qui est mangé reste sous le plafond de \(ceiling).
                """)
        case .overCeiling:
            String(localized: "Courses estimées à \(cost), au-dessus du plafond de \(ceiling).")
        }
        return (status.standing, text)
    }

    private func dismissNotice(_ standing: BudgetStanding, plan: WeeklyPlan) {
        BudgetNotice.dismiss(standing, planId: plan.id)
        withAnimation(Motion.snappy) { noticeRevision += 1 }
    }
}

/// Ancien planning, ouvert depuis l'historique : sélecteur de jour, carte du jour et repas (design « Marché »).
struct WeekPlanList: View {
    @Environment(AppModel.self) private var model
    let plan: WeeklyPlan
    @State private var selectedOffset: Int?

    private var days: [DayPlan] { plan.sortedDays }

    private var selectedDay: DayPlan? {
        let offset = selectedOffset ?? days.first { $0.day == model.today }?.offset ?? 0
        return days.first { $0.offset == offset } ?? days.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PlanBanners(plan: plan)
                DayStrip(days: days, selected: selectedDay?.offset, today: model.today) { offset in
                    withAnimation(Motion.snappy) { selectedOffset = offset }
                }
                // Grande fenêtre : jour et semaine à gauche, repas à droite.
                SideColumns(spacing: 18) {
                    if let day = selectedDay {
                        // Changement de jour : fondu croisé, le nouveau jour glisse à peine.
                        DayContent(day: day)
                            .id(day.offset)
                            .transition(.opacity.combined(with: .offset(y: 8)))
                    }
                    WeekCard(plan: plan)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .paperBackground(columns: true)
    }
}

/// Vue semaine de l'onglet Repas (2026-12-27, FR-018f) : un jour par ligne, chiffres de la semaine, planifier la suite.
struct WeekOverview: View {
    @Environment(AppModel.self) private var model
    let plan: WeeklyPlan
    /// Planifier la semaine qui suit ce planning ; `nil` hors dernier planning actif.
    var planNext: (() -> Void)?
    let open: (DayPlan) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PlanBanners(plan: plan)
                SideColumns(spacing: 18) {
                    VStack(spacing: 8) {
                        ForEach(Array(plan.sortedDays.enumerated()), id: \.element.id) { index, day in
                            Button { open(day) } label: { WeekDayRow(day: day, today: model.today) }
                                .buttonStyle(PressableStyle())
                                .accessibilityIdentifier("weekDay-\(day.offset)")
                                .cascadeIn(index)
                        }
                    }
                    WeekCard(plan: plan)
                        .sideColumn(.trailing)
                    if let planNext {
                        Button(action: planNext) {
                            VStack(spacing: 1) {
                                Label("Planifier la suite", systemImage: "calendar.badge.plus")
                                Text("dès le \(Format.weekdayLong(plan.endDay.adding(days: 1)))")
                                    .font(Theme.text(.caption))
                            }
                            .padding(.vertical, 6)
                        }
                        .buttonStyle(PillButtonStyle())
                        .accessibilityIdentifier("planNextWeek")
                        .sideColumn(.trailing)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .paperBackground(columns: true)
    }
}

/// Un jour de la vue semaine : date, plats, kcal prévues, repas cochés.
private struct WeekDayRow: View {
    let day: DayPlan
    let today: LocalDay

    var body: some View {
        // Planning supprimé : la ligne peut être redessinée une fois avant de disparaître (SwiftData).
        if day.isDeleted || day.modelContext == nil {
            Color.clear.frame(height: 0)
        } else {
            row
        }
    }

    private var row: some View {
        let meals = day.sortedMeals
        let logged = meals.filter { $0.status != .planned }.count
        let isToday = day.day == today
        return HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 1) {
                Text(Format.weekdayShort(day.day)).font(Theme.text(.caption2, .semibold))
                Text("\(day.day.day)").font(Theme.display(19, .bold, relativeTo: .headline))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .foregroundStyle(isToday ? Theme.onAccent : Theme.ink)
            .frame(width: 44)
            .frame(minHeight: 50)
            .background(isToday ? Theme.accent : Theme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                ForEach(meals) { meal in
                    Text(meal.name)
                        .font(Theme.text(.footnote))
                        .foregroundStyle(meal.status == .skipped ? Theme.muted : Theme.ink)
                        .strikethrough(meal.status == .skipped)
                        // Nom long ou grande police : à la ligne, jamais coupé.
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    Text(Format.kcal(day.plannedTotals.kcal))
                    if logged > 0 {
                        Text(verbatim: "·")
                        Text("\(logged) sur \(meals.count) cochés").foregroundStyle(Theme.success)
                    }
                }
                .font(Theme.text(.caption, .semibold))
                .foregroundStyle(Theme.muted)
                .padding(.top, 2)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right")
                .font(Theme.text(.footnote, .semibold))
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
                .frame(maxHeight: .infinity)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: ([DayStripCell.label(day.day, today: today)] + meals.map(\.name)
            + [Format.kcal(day.plannedTotals.kcal)]).joined(separator: ", ")))
    }
}

/// Chiffres de la semaine : cible par jour, courses estimées, sessions de batch cooking.
struct WeekCard: View {
    @Environment(\.modelContext) private var context
    @Query var allPreferences: [Preferences]
    /// Foyer : budget saisi par portion × portions (2026-12-15).
    @Query var members: [HouseholdMember]
    let plan: WeeklyPlan

    var body: some View {
        // Décodés une fois (JSON stocké) : cibles et sessions de batch cooking.
        let targets = plan.targets
        let prepSessions = plan.prepSessions
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "La semaine", trailing: Format.shortRange(plan))
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 0) {
                    if let targets {
                        WeekStat(title: "Cible par jour", value: Format.kcal(Double(targets.targetKcal))) {
                            Text("P \(targets.proteinG) · G \(targets.carbsG) · L \(targets.fatG)")
                                .font(Theme.text(.caption))
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    if let preferences = allPreferences.first {
                        // Même ticket que l'onglet Courses : tous les repas, mangés compris (spec 019, FR-1904).
                        let summary = PlanStore.fullShoppingSummary(for: plan, in: context)
                        let days = plan.days.count
                        let status = BudgetStatus(
                            cost: summary.checkoutEur, preferences: preferences, days: days,
                            portions: Household.portions(members),
                            stock: summary.keptEur
                        )
                        WeekStat(title: "Courses estimées", value: Format.cost(summary.checkoutEur)) {
                            BudgetBar(summary: summary, preferences: preferences, days: days, portions: Household.portions(members))
                                .frame(height: 6)
                                .padding(.vertical, 6)
                            Text(status.text).font(Theme.text(.caption, .bold)).foregroundStyle(status.ink)
                        }
                        .padding(.leading, targets == nil ? 0 : 14)
                        .overlay(alignment: .leading) {
                            if targets != nil { Rectangle().fill(Theme.line).frame(width: 1) }
                        }
                    }
                }
                if !prepSessions.isEmpty {
                    Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 12)
                    NavigationLink {
                        PrepSessionView(plan: plan)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "frying.pan")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Theme.wheatInk)
                                .frame(width: 32, height: 32)
                                .background(Theme.wheat, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Batch cooking")
                                    .font(Theme.text(.subheadline, .semibold))
                                // Jour et repas préparés de chaque session (spec 025).
                                Text(prepSessions.map { session in
                                    let meals = plan.days.flatMap(\.meals).filter { $0.prepSessionRef == session.index }.count
                                    let day = Format.weekdayShort(plan.startDay.adding(days: session.dayOffset)).capitalizedFirst
                                    return String(localized: "\(day) : \(meals) repas")
                                }.joined(separator: " · "))
                                    .font(Theme.text(.caption))
                                    .foregroundStyle(Theme.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(Theme.text(.footnote, .semibold))
                                .foregroundStyle(Theme.muted)
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(Theme.ink)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .card(padding: 16, radius: 22)
        }
    }
}

/// Chiffre clé de la carte semaine : libellé, valeur, détail.
private struct WeekStat<Detail: View>: View {
    let title: LocalizedStringKey
    let value: String
    @ViewBuilder let detail: Detail

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(Theme.text(.footnote, .medium)).foregroundStyle(Theme.muted)
            Text(value)
                .font(Theme.display(22, .heavy, relativeTo: .title3))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            detail
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Sélecteur des 7 jours.
struct DayStrip: View {
    let days: [DayPlan]
    let selected: Int?
    let today: LocalDay
    /// Préfixe des identifiants d'accessibilité (semaine ou journal).
    var idPrefix = "day-"
    let select: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(days) { day in
                let isSelected = day.offset == selected
                Button {
                    select(day.offset)
                } label: {
                    DayStripCell(day: day.day, isSelected: isSelected, today: today)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(DayStripCell.label(day.day, today: today))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("\(idPrefix)\(day.offset)")
            }
        }
    }
}

/// Case d'un jour du sélecteur (semaine, journal).
struct DayStripCell: View {
    let day: LocalDay
    let isSelected: Bool
    let today: LocalDay

    static func label(_ day: LocalDay, today: LocalDay) -> String {
        Format.weekdayLong(day) + (day == today ? String(localized: ", aujourd'hui") : "")
    }

    var body: some View {
        VStack(spacing: 2) {
            // Très grandes tailles : réduits plutôt que coupés lettre par lettre (« LU/N »).
            Text(Format.weekdayShort(day))
                .font(Theme.text(.caption2, .semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            Text("\(day.day)")
                .font(Theme.display(19, .bold, relativeTo: .headline))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            Circle()
                .fill(day == today ? (isSelected ? Theme.onAccent : Theme.accent) : .clear)
                .frame(width: 5, height: 5)
        }
        .foregroundStyle(isSelected ? Theme.onAccent : Theme.ink)
        .frame(maxWidth: .infinity, minHeight: 60)
        .background(isSelected ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Badges d'un jour : glucides au-dessus de la cible (spec 004) ; hors cible (FR-011) dans la carte du jour.
struct DayBadges: View {
    let day: DayPlan
    let targets: NutritionTargets?

    var body: some View {
        let totals = day.plannedTotals
        let carbsTarget = targets?.macros.carbsG ?? 0
        let carbsDeviation = carbsTarget > 0 ? totals.carbsG / carbsTarget - 1 : 0
        // « Hors cible » déjà dans la pastille de la carte du jour : pas répété ici (comme Android).
        // Spec 004 : glucides nettement au-dessus de la cible.
        if carbsDeviation > 0.15 {
            WarningBadge(
                text: String(localized: "Glucides \(Format.percent(carbsDeviation, signed: true))"), systemImage: "leaf.fill"
            )
        }
    }
}
