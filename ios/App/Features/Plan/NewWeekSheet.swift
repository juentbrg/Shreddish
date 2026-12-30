import ShreddishCore
import SwiftData
import SwiftUI

/// Période à planifier : premier jour (aujourd'hui ou jusqu'à 13 jours plus tard, spec 006) et dernier jour (1 à 7 jours).
/// Seuls les jours prévus de la période sont remplacés.
struct NewWeekSheet: View {
    let today: LocalDay
    let activePlans: [WeeklyPlan]
    /// Premier jour, nombre de jours, ingrédients à écouler, recettes à replacer.
    let start: (LocalDay, Int, [IngredientDTO], [SavedRecipe]) -> Void
    @Query(sort: \SavedRecipe.savedAt, order: .reverse) var savedRecipes: [SavedRecipe]
    @Query var profiles: [Profile]
    @Query var allPreferences: [Preferences]
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @State private var startDay: LocalDay?
    @State private var endDay: LocalDay?
    /// Recettes sauvegardées à replacer (spec 014) ; par défaut celles mises en attente.
    @State private var pickedRecipes: Set<UUID>?
    /// Questionnaire facultatif : ingrédients à écouler (spec 013).
    /// Réponses aux astuces proposées (FR-2715) : minimum et propositions recalculés.
    @State private var hackAnswers = 0
    /// Astuces proposées à l'ouverture, gardées affichées tant que la feuille est ouverte (cochées ou non).
    @State private var hackOffers: [HackOffers.Offer]?

    private var chosen: LocalDay { startDay ?? defaultStart }

    /// Lendemain du dernier planning en cours, pour ne pas archiver la semaine en cours par erreur.
    private var followingDay: LocalDay? {
        guard let next = activePlans.map(\.endDay).max()?.adding(days: 1), next > today,
              next <= today.adding(days: 13) else { return nil }
        return next
    }

    private var defaultStart: LocalDay { followingDay ?? today }

    /// Dernier jour : 7 jours par défaut, au plus 7.
    private var lastDay: LocalDay {
        guard let endDay, chosen <= endDay, endDay <= chosen.adding(days: 6) else { return chosen.adding(days: 6) }
        return endDay
    }

    private var dayCount: Int { lastDay.days(since: chosen) + 1 }

    /// Jours déjà prévus dans la période, remplacés à la génération.
    private var replacedDays: [LocalDay] {
        activePlans.flatMap(\.days).map(\.day).filter { chosen <= $0 && $0 <= lastDay }
    }

    /// Planning entièrement remplacé alors que ses courses sont faites : son stock ne passe pas au nouveau.
    private var losesPurchases: Bool {
        activePlans.contains { plan in
            plan.shoppingItems.contains(where: \.isChecked) && plan.days.allSatisfy { chosen <= $0.day && $0.day <= lastDay }
        }
    }

    private var replacesActivePlan: Bool { !replacedDays.isEmpty }

    /// Raccourcis : suite du planning en cours, aujourd'hui, prochain lundi, puis fin le dimanche ou la veille du planning suivant.
    private var shortcuts: [Shortcut] {
        var items: [Shortcut] = followingDay.map { [Shortcut(title: String(localized: "Suite du planning"), start: $0, end: nil)] } ?? []
        for (title, day) in [
            (String(localized: "Aujourd'hui"), today), (String(localized: "Demain"), today.adding(days: 1)),
            (String(localized: "Lundi prochain"), Format.next(weekday: 2, after: today)),
        ] where !items.contains(where: { $0.start == day }) { items.append(Shortcut(title: title, start: day, end: nil)) }
        let ends = [
            (String(localized: "Jusqu'à dimanche"), Format.next(weekday: 1, after: chosen)),
            (String(localized: "Avant le planning suivant"), activePlans.map(\.startDay).filter { $0 > chosen }.min()?.adding(days: -1)),
        ]
        for case let (title, day?) in ends where day > chosen && day < chosen.adding(days: 6) {
            if !items.contains(where: { $0.end == day }) { items.append(Shortcut(title: title, start: chosen, end: day)) }
        }
        return items
    }

    private var effect: String {
        let replaced = replacedDays
        guard !replaced.isEmpty else { return String(localized: "Aucun jour prévu remplacé.") }
        var text = replaced.count == 1
            ? String(localized: "1 jour prévu remplacé, les autres restent.")
            : String(localized: "\(replaced.count) jours prévus remplacés, les autres restent.")
        if replaced.contains(today) { text += " " + String(localized: "Repas déjà cochés aujourd'hui gardés.") }
        if losesPurchases {
            text += " " + String(localized: "Courses déjà faites : ajoute ce qu'il te reste à ton stock, sinon la nouvelle liste le rachète.")
        }
        return text
    }

    /// « Du mar. 5 janv. au lun. 11 janv. ».
    private var period: String {
        dayCount == 1
            ? String(localized: "Le \(Format.weekdayLong(chosen))")
            : String(localized: "Du \(Format.weekdayLong(chosen)) au \(Format.weekdayLong(lastDay))")
    }

    @State private var showStock = false

    var body: some View {
        MarketSheet("Planifier", subtitle: String(localized: "Glisse sur les jours à remplir."), closeLabel: "Annuler") {
            VStack(alignment: .leading, spacing: 2) {
                Text(dayCount == 1 ? String(localized: "1 jour") : String(localized: "\(dayCount) jours"))
                    .font(Theme.display(44, .heavy, relativeTo: .largeTitle)).tracking(-1.2).foregroundStyle(Theme.ink)
                    .rollingNumber(Double(dayCount))
                Text(period).font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("periodSummary")
            }
            .padding(.horizontal, 4)
            RangeCalendar(today: today, planned: Set(activePlans.flatMap(\.days).map(\.dayKey)), start: chosen, end: lastDay) { start, end in
                startDay = start
                endDay = end
            }
            WrapLayout {
                ForEach(shortcuts) { item in
                    ChipButton(verbatim: item.title, isOn: item.start == chosen && item.end ?? chosen.adding(days: 6) == lastDay) {
                        withAnimation(Motion.snappy) {
                            startDay = item.start
                            endDay = item.end
                        }
                    }
                    .accessibilityIdentifier(item.end == nil ? "startDay" : "endDay")
                }
            }
            HStack(alignment: .top, spacing: 8) {
                Ico(replacesActivePlan ? "alert" : "check", size: 18)
                Text(effect).font(Theme.text(.subheadline, .semibold)).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(replacesActivePlan ? Theme.radishInk : Theme.leaf.ink)
            .padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("periodEffect")
            budgetNotes
            PlanStockCard(entries: PlanStore.stockEntries(before: chosen, through: lastDay, declared: [], in: context)) { showStock = true }
            if !savedRecipes.isEmpty {
                RecipePicker(recipes: savedRecipes, picked: Binding(
                    get: { pickedRecipes ?? Set(savedRecipes.filter(\.isQueued).map(\.id)) },
                    set: { pickedRecipes = $0 }
                ))
            }
        } footer: {
            Button {
                let picked = pickedRecipes ?? Set(savedRecipes.filter(\.isQueued).map(\.id))
                start(chosen, dayCount, [], savedRecipes.filter { picked.contains($0.id) })
            } label: {
                HStack(spacing: 10) {
                    FoodImage("toque", size: 34)
                    Text("Générer")
                }
            }
            .buttonStyle(.market)
            .accessibilityIdentifier("startGeneration")
        }
        // Stock ouvert par-dessus, la période choisie reste en place.
        .sheet(isPresented: $showStock) { NavigationStack { StockView(plan: nil) } }
    }

    /// Budget serré (FR-2718) : astuces proposées ; sous le minimum, minimum montré aussi.
    @ViewBuilder private var budgetNotes: some View {
        if let preferences = allPreferences.first {
            let tight = BudgetFloor.tight(
                days: dayCount, profile: profiles.first, preferences: preferences, clock: model.clock, in: context
            ) != nil
            if tight, let eaten = BudgetFloor.minimum(
                days: dayCount, profile: profiles.first, preferences: preferences, clock: model.clock, in: context, basis: .eaten
            ), preferences.budgetCeiling(days: dayCount, portions: Household.portions(in: context)) < eaten { BudgetFloorNote(minimum: eaten) }
            // Liste figée : cocher une astuce ne fait pas disparaître les autres.
            if tight || hackOffers?.isEmpty == false {
                HackOffers(days: dayCount, profile: profiles.first, preferences: preferences, offers: $hackOffers) { hackAnswers += 1 }
            }
        }
    }
}

/// Raccourci de période.
private struct Shortcut: Identifiable {
    let title: String
    let start: LocalDay
    /// `nil` : 7 jours.
    let end: LocalDay?
    var id: String { title }
}

/// Calendrier de 14 jours : un glissement choisit la période (7 jours au plus), un toucher son premier ou son dernier jour ;
/// point vert sur les jours déjà planifiés.
struct RangeCalendar: View {
    let today: LocalDay
    /// Jours déjà planifiés (`dayKey`).
    let planned: Set<Int>
    let start: LocalDay
    let end: LocalDay
    let choose: (LocalDay, LocalDay?) -> Void
    @State private var anchor: LocalDay?
    @State private var width: CGFloat = 320

    private static let lastStart = 13
    private let rowHeight: CGFloat = 50

    var body: some View {
        let last = max(end.days(since: today), Self.lastStart)
        let rows = last / 7 + 1
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { column in
                    Text(Format.weekdayShort(today.adding(days: column)))
                        .font(Theme.text(.footnote)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.5)
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            VStack(spacing: 4) {
                ForEach(0..<rows, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in cell(today.adding(days: row * 7 + column), column: column) }
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            // Un geste vertical fait défiler la feuille.
            .gesture(HorizontalPan { drag in
                let from = anchor ?? day(at: drag.start, rows: rows)
                anchor = from
                select(from: from, to: day(at: drag.location, rows: rows))
            } ended: { _ in anchor = nil })
        }
        .marketCard(padding: 14)
        .sensoryFeedback(.selection, trigger: [start.key, end.key])
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rangeCalendar")
    }

    private func cell(_ day: LocalDay, column: Int) -> some View {
        let isOn = start <= day && day <= end
        let isEdge = (left: day == start || column == 0, right: day == end || column == 6)
        let isReachable = day.days(since: today) <= Self.lastStart || (day > start && day <= start.adding(days: 6))
        return Button { tap(day) } label: {
            VStack(spacing: 3) {
                Text(verbatim: "\(day.day)").font(Theme.display(19, .bold, relativeTo: .headline))
                Circle().fill(isOn ? Theme.onAccent : Theme.leaf.bar).frame(width: 5, height: 5)
                    .opacity(planned.contains(day.key) ? 1 : 0)
            }
            .foregroundStyle(isOn ? Theme.onAccent : isReachable ? Theme.ink : Theme.muted.opacity(0.4))
            .frame(maxWidth: .infinity, minHeight: rowHeight)
            .background {
                if isOn {
                    UnevenRoundedRectangle(
                        topLeadingRadius: isEdge.left ? 24 : 0, bottomLeadingRadius: isEdge.left ? 24 : 0,
                        bottomTrailingRadius: isEdge.right ? 24 : 0, topTrailingRadius: isEdge.right ? 24 : 0, style: .continuous
                    )
                    .fill(Theme.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isReachable)
        .accessibilityLabel(Format.weekdayLong(day))
        .accessibilityValue(planned.contains(day.key) ? Text("Déjà planifié") : Text(verbatim: ""))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("day-\(day.days(since: today))")
    }

    /// Jour touché : dernier jour s'il suit le premier de moins de 7 jours, sinon nouveau départ de 7 jours.
    private func tap(_ day: LocalDay) {
        withAnimation(Motion.snappy) {
            if day > start, day <= start.adding(days: 6), day != end { choose(start, day) } else { choose(day, day == start ? day : nil) }
        }
    }

    private func select(from: LocalDay, to: LocalDay) {
        let limit = today.adding(days: Self.lastStart)
        let first = min(from, to, limit)
        let final = min(max(from, to), first.adding(days: 6))
        // Glissé vers l'arrière : la période finit là où le doigt est parti.
        let start = to < from ? max(first, min(from, limit).adding(days: -6)) : first
        withAnimation(Motion.snappy) { choose(start, max(final, start)) }
    }

    private func day(at point: CGPoint, rows: Int) -> LocalDay {
        let column = min(max(Int(point.x / max(width / 7, 1)), 0), 6)
        let row = min(max(Int(point.y / (rowHeight + 4)), 0), rows - 1)
        return today.adding(days: row * 7 + column)
    }
}

/// Plafond sous le coût minimum estimé (spec 027, FR-2709).
struct BudgetFloorNote: View {
    let minimum: Double

    var body: some View {
        let amount = Format.money(minimum, whole: true)
        NoticeCard(palette: Theme.action, art: "ticket", message: String(localized: """
            Budget sous le minimum estimé pour tes cibles (environ \(amount)) : les courses dépasseront probablement \
            le plafond. Les repas viseront les produits les moins chers.
            """))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("budgetFloorNote")
    }
}

/// Stock proposé à l'IA avant de générer (spec 027, FR-2725) : nombre d'articles, valeur, ouvre « Ton stock ».
private struct PlanStockCard: View {
    let entries: [StockEntry]
    let open: () -> Void

    var body: some View {
        let value = Prices.shared.level.local(
            entries.enumerated().reduce(0) { $0 + StockRow(entry: $1.element, manual: nil, index: $1.offset).valueEur }
        )
        Button(action: open) {
            MarketRow(title: Text("Ton stock"), detail: entries.isEmpty
                ? String(localized: "Ajoute ce que tu as déjà chez toi : l'IA s'en sert en priorité et tes courses baissent.")
                : String(localized: """
                    \(entries.count) articles déjà chez toi (environ \(Format.cost(value))) : l'IA s'en sert en priorité, \
                    ils sont déduits des courses.
                    """)) {
                FoodImage("bocal", size: 46)
            } trailing: {
                RowChevron()
            }
            .marketCard(padding: 6, radius: 26)
            .padding(.horizontal, 0)
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("planManageStock")
    }
}
