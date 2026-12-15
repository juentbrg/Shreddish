import ShreddishCore
import SwiftData
import SwiftUI

/// Période à planifier : premier jour (aujourd'hui ou jusqu'à 13 jours plus tard, spec 006) et dernier jour (1 à 7 jours).
/// Seuls les jours prévus de la période sont remplacés.
struct NewWeekSheet: View {
    @Environment(\.dismiss) private var dismiss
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

    private var replacesActivePlan: Bool { !replacedDays.isEmpty }

    /// Raccourcis : suite du planning en cours, aujourd'hui, demain, prochain lundi, prochain dimanche.
    private var shortcuts: [(String, LocalDay)] {
        var items: [(String, LocalDay)] = followingDay.map { [(String(localized: "Suite du planning"), $0)] } ?? []
        let others = [
            (String(localized: "Aujourd'hui"), today), (String(localized: "Demain"), today.adding(days: 1)),
            (String(localized: "Lundi prochain"), Format.next(weekday: 2, after: today)),
            (String(localized: "Dimanche prochain"), Format.next(weekday: 1, after: today)),
        ]
        for (label, day) in others where !items.contains(where: { $0.1 == day }) { items.append((label, day)) }
        return items.sorted { $0.1 < $1.1 }
    }

    /// Raccourcis de fin : 7 jours, jusqu'à dimanche, veille du planning suivant.
    private var endShortcuts: [(String, LocalDay)] {
        let candidates = [
            (String(localized: "7 jours"), chosen.adding(days: 6)),
            (String(localized: "Jusqu'à dimanche"), Format.next(weekday: 1, after: chosen)),
            (String(localized: "Avant le planning suivant"), activePlans.map(\.startDay).filter { $0 > chosen }.min()?.adding(days: -1)),
        ]
        var items: [(String, LocalDay)] = []
        for case let (label, day?) in candidates where day >= chosen && day <= chosen.adding(days: 6) {
            if !items.contains(where: { $0.1 == day }) { items.append((label, day)) }
        }
        return items.sorted { $0.1 < $1.1 }
    }

    private var effect: String {
        let replaced = replacedDays
        guard !replaced.isEmpty else { return String(localized: "Aucun jour prévu remplacé.") }
        var text = replaced.count == 1
            ? String(localized: "1 jour prévu remplacé, les autres restent.")
            : String(localized: "\(replaced.count) jours prévus remplacés, les autres restent.")
        if replaced.contains(today) { text += " " + String(localized: "Repas déjà cochés aujourd'hui gardés.") }
        return text
    }

    private var period: String {
        dayCount == 1
            ? String(localized: "Le \(Format.weekdayLong(chosen)), 1 jour.")
            : String(localized: "Du \(Format.weekdayLong(chosen)) au \(Format.weekdayLong(lastDay)), \(dayCount) jours.")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SectionTitle(title: "Premier jour")
                    dayGrid(shortcuts, selected: chosen, id: "startDay") {
                        startDay = $0
                        endDay = nil
                    }
                    DatePicker(
                        String(localized: "Autre date"),
                        selection: Binding(
                            get: { chosen.startDate(calendar: .current) },
                            set: {
                                startDay = LocalDay(date: $0, calendar: .current)
                                endDay = nil
                            }
                        ),
                        in: today.startDate(calendar: .current)...today.adding(days: 13).startDate(calendar: .current),
                        displayedComponents: .date
                    )
                    .font(Theme.text(.body))
                    .card()
                    SectionTitle(title: "Dernier jour")
                    dayGrid(endShortcuts, selected: lastDay, id: "endDay") { endDay = $0 }
                    DatePicker(
                        String(localized: "Autre date"),
                        selection: Binding(
                            get: { lastDay.startDate(calendar: .current) },
                            set: { endDay = LocalDay(date: $0, calendar: .current) }
                        ),
                        in: chosen.startDate(calendar: .current)...chosen.adding(days: 6).startDate(calendar: .current),
                        displayedComponents: .date
                    )
                    .font(Theme.text(.body))
                    .card()
                    .accessibilityIdentifier("endDayPicker")
                    Text("\(period) \(effect)")
                        .font(Theme.text(.footnote, replacesActivePlan ? .semibold : .regular))
                        .foregroundStyle(replacesActivePlan ? Theme.tomato : Theme.muted)
                        .accessibilityIdentifier("periodSummary")
                    // Budget serré (FR-2718) : astuces proposées ; sous le minimum, minimum montré aussi.
                    if let preferences = allPreferences.first {
                        let tight = BudgetFloor.tight(
                            days: dayCount, profile: profiles.first, preferences: preferences, clock: model.clock, in: context
                        ) != nil
                        if tight, let eaten = BudgetFloor.minimum(
                            days: dayCount, profile: profiles.first, preferences: preferences, clock: model.clock, in: context,
                            basis: .eaten
                        ), preferences.budgetCeiling(days: dayCount, portions: Household.portions(in: context)) < eaten { BudgetFloorNote(minimum: eaten) }
                        // Liste figée : cocher une astuce ne fait pas disparaître les autres.
                        if tight || hackOffers?.isEmpty == false {
                            HackOffers(
                                days: dayCount, profile: profiles.first, preferences: preferences, offers: $hackOffers
                            ) { hackAnswers += 1 }
                        }
                    }
                    // Stock à la place des ingrédients à écouler (FR-2725) : utilisé en priorité, déduit des courses.
                    PlanStockCard(entries: PlanStore.stockEntries(
                        before: chosen, through: lastDay, declared: [], in: context
                    ))
                    if !savedRecipes.isEmpty {
                        RecipePicker(recipes: savedRecipes, picked: Binding(
                            get: { pickedRecipes ?? Set(savedRecipes.filter(\.isQueued).map(\.id)) },
                            set: { pickedRecipes = $0 }
                        ))
                    }
                }
                .padding(20)
            }
            .paperBackground()
            .navigationTitle("Planifier")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Comme Android : « Annuler », et « Générer » en couleur de l'app.
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        let picked = pickedRecipes ?? Set(savedRecipes.filter(\.isQueued).map(\.id))
                        start(chosen, dayCount, [], savedRecipes.filter { picked.contains($0.id) })
                    } label: {
                        Text("Générer").fontWeight(.bold).foregroundStyle(Theme.accent)
                    }
                    .accessibilityIdentifier("startGeneration")
                }
            }
        }
    }

    private func dayGrid(
        _ items: [(String, LocalDay)], selected: LocalDay, id: String, select: @escaping (LocalDay) -> Void
    ) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
            ForEach(items, id: \.1) { label, day in
                let isSelected = day == selected
                Button {
                    select(day)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(label).font(Theme.text(.subheadline, .semibold))
                        Text(Format.weekdayLong(day)).font(Theme.text(.caption))
                    }
                    .foregroundStyle(isSelected ? Theme.onAccent : Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    .padding(.horizontal, 12)
                    .background(isSelected ? Theme.accent : Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier(id)
            }
        }
    }
}

/// Plafond sous le coût minimum estimé (spec 027, FR-2709).
struct BudgetFloorNote: View {
    let minimum: Double

    var body: some View {
        Label {
            let amount = Format.money(minimum, whole: true)
            Text("""
            Budget sous le minimum estimé pour tes cibles (environ \(amount)) : les courses dépasseront probablement \
            le plafond. Les repas viseront les produits les moins chers.
            """)
                .foregroundStyle(Theme.ink)
                .font(Theme.text(.footnote))
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.tomato)
        }
        .card()
        .accessibilityIdentifier("budgetFloorNote")
    }
}

/// Stock proposé à l'IA avant de générer (spec 027, FR-2725) : nombre d'articles, valeur, lien vers « Ton stock ».
private struct PlanStockCard: View {
    let entries: [StockEntry]

    var body: some View {
        let value = Prices.shared.level.local(
            entries.enumerated().reduce(0) { $0 + StockRow(entry: $1.element, manual: nil, index: $1.offset).valueEur }
        )
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle(title: "Ton stock")
            Text(entries.isEmpty
                ? String(localized: "Ajoute ce que tu as déjà chez toi : l'IA s'en sert en priorité et tes courses baissent.")
                : String(localized: """
                    \(entries.count) articles déjà chez toi (environ \(Format.cost(value))) : l'IA s'en sert en priorité, \
                    ils sont déduits des courses.
                    """))
                .font(Theme.text(.footnote))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            NavigationLink {
                StockView(plan: nil)
            } label: {
                Label("Gérer ton stock", systemImage: "archivebox")
            }
            .buttonStyle(CompactButtonStyle(prominent: false))
            .accessibilityIdentifier("planManageStock")
        }
        .card()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("planStock")
    }
}
