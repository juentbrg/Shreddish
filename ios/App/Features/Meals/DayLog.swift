import ShreddishCore
import SwiftData
import StoreKit
import SwiftUI

/// Sélecteur des jours du journal : 7 cases visibles, défilement vers les jours passés au-delà ; identifiants
/// relatifs à aujourd'hui (`journal-day-0`, `journal-day--1`…).
struct JournalDayStrip: View {
    let days: [DayPlan]
    let selected: Int?
    let today: LocalDay
    let select: (Int) -> Void

    var body: some View {
        if days.count <= 7 {
            HStack(spacing: 6) { cells }
        } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 6) {
                        cells.containerRelativeFrame(.horizontal, count: 7, spacing: 6)
                    }
                    .scrollTargetLayout()
                }
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .onAppear { if let selected { proxy.scrollTo(selected, anchor: .center) } }
                .onChange(of: selected) { _, key in
                    if let key { withAnimation(.snappy) { proxy.scrollTo(key, anchor: .center) } }
                }
            }
        }
    }

    private var cells: some View {
        ForEach(days, id: \.dayKey) { day in
            let isSelected = day.dayKey == selected
            Button {
                select(day.dayKey)
            } label: {
                DayStripCell(day: day.day, isSelected: isSelected, today: today)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(DayStripCell.label(day.day, today: today))
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier("journal-day-\(day.day.days(since: today))")
            .id(day.dayKey)
        }
    }
}

/// Repas d'aujourd'hui ou d'un jour passé, à cocher (US4) ; le nom ouvre la recette.
struct TrackedMeals: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.requestReview) private var requestReview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let day: DayPlan
    let allergies: [String]
    let zoom: Namespace.ID
    /// Remplacer un repas ; `nil` : jour passé.
    let replace: ((Meal) -> Void)?
    /// Coût de la journée, montré un jour à venir (déjà dans la carte du haut jusqu'à aujourd'hui).
    let cost: String
    /// Repas tout juste sautés d'un coup (« Marquer les repas restants comme sautés ») : remis à prévu par « Annuler ».
    @State private var bulkSkipped: [Meal] = []
    /// Courses du planning suivant recalculées une fois pour une série de coches.
    @State private var rebuild: Task<Void, Never>?

    /// Prochain repas à cocher, mis en avant le jour même.
    private var nextMeal: Meal? {
        guard day.day == model.today else { return nil }
        return day.sortedMeals.first { $0.status == .planned }
    }

    var body: some View {
        let meals = day.sortedMeals
        VStack(alignment: .leading, spacing: 18) {
            if !meals.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if day.day > model.today {
                        SectionTitle(title: "Au menu", trailing: cost)
                    } else {
                        SectionTitle(
                            title: "Repas du jour",
                            trailing: String(localized: "\(meals.filter { $0.status != .planned }.count) sur \(meals.count) cochés")
                        )
                    }
                    ForEach(Array(meals.enumerated()), id: \.element.id) { index, meal in
                        Group {
                            if meal === nextMeal {
                                NextMealCard(meal: meal, allergies: allergies, zoom: zoom, replace: replace.map { run in { run(meal) } }) { status, fraction in set(meal, status, fraction: fraction) }
                                    .transition(.scale(scale: 0.94).combined(with: .opacity))
                            } else {
                                MealStatusRow(meal: meal, allergies: allergies, zoom: zoom, replace: replace.map { run in { run(meal) } }) { status, fraction in set(meal, status, fraction: fraction) }
                                    .transition(.opacity)
                            }
                        }
                        .cascadeIn(index + 1)
                    }
                }
                // Repas coché : la carte « prochain repas » passe au suivant avec un ressort.
                .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.25), value: meals.map(\.statusRaw))
            }
            pastDayActions(meals)
        }
        // Retour haptique : repas mangé (succès), sauté (léger).
        .sensoryFeedback(trigger: meals.map(\.statusRaw)) { old, new in
            let eaten = MealStatus.eaten.rawValue
            let skipped = MealStatus.skipped.rawValue
            if new.filter({ $0 == eaten }).count > old.filter({ $0 == eaten }).count { return .success }
            if new.filter({ $0 == skipped }).count > old.filter({ $0 == skipped }).count { return .impact(weight: .light) }
            return nil
        }
    }

    private func set(_ meal: Meal, _ status: MealStatus, fraction: Double?) {
        meal.setStatus(status, at: model.clock.now)
        meal.eatenFraction = status == .eaten && fraction != 1 ? fraction : nil
        try? context.save()
        loggingChanged()
        if status == .eaten { askForReviewIfDeserved() }
    }

    /// Jour passé (écart, cheat meal) : repas encore prévus sautés d'un coup, annulable (2026-12-20, FR-018d).
    @ViewBuilder private func pastDayActions(_ meals: [Meal]) -> some View {
        if !bulkSkipped.isEmpty {
            HStack(alignment: .center, spacing: 12) {
                Text("\(bulkSkipped.count) repas marqués comme sautés.")
                    .font(Theme.text(.subheadline, .semibold))
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Annuler") { undoBulkSkip() }
                    .buttonStyle(CompactButtonStyle(prominent: false))
                    .accessibilityIdentifier("undoSkipRemaining")
            }
            .card()
        } else if day.day < model.today, meals.contains(where: { $0.status == .planned }) {
            VStack(alignment: .leading, spacing: 6) {
                Button("Marquer les repas restants comme sautés", systemImage: "xmark.circle") { skipRemaining() }
                    .buttonStyle(PillButtonStyle(prominent: false))
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("skipRemaining")
                Text("Les ingrédients des repas sautés restent dans ton stock.")
                    .font(Theme.text(.footnote))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private func skipRemaining() {
        bulkSkipped = PlanStore.skipRemaining(in: day, at: model.clock.now)
        try? context.save()
        loggingChanged()
    }

    private func undoBulkSkip() {
        for meal in bulkSkipped where meal.status == .skipped { meal.setStatus(.planned, at: model.clock.now) }
        bulkSkipped = []
        try? context.save()
        loggingChanged()
    }

    /// Statut changé : stock entrant et courses du planning suivant recalculés (FR-2725), après une série de coches.
    private func loggingChanged() {
        guard let plan = day.plan else { return }
        let context = context
        rebuild?.cancel()
        rebuild = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            PlanStore.loggingChanged(in: plan, in: context)
            try? context.save()
        }
    }

    /// Note App Store demandée après plusieurs jours suivis (ReviewPrompt).
    private func askForReviewIfDeserved() {
        guard !model.isUITest else { return }
        let defaults = UserDefaults.standard
        let last = defaults.object(forKey: ReviewPrompt.lastAskedKey) as? Date
        guard ReviewPrompt.shouldAsk(trackedDays: ReviewPrompt.trackedDays(in: context), lastAskedAt: last, now: model.clock.now)
        else { return }
        defaults.set(model.clock.now, forKey: ReviewPrompt.lastAskedKey)
        requestReview()
    }
}

/// Écarts d'un jour : ce qui n'était pas prévu.
struct ExtrasCard: View {
    @Environment(\.modelContext) private var context
    let day: DayPlan
    @State private var showAddExtra = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Écarts")
                    .font(Theme.text(.subheadline, .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Ajouter", systemImage: "plus") { showAddExtra = true }
                    .buttonStyle(CompactButtonStyle())
                    .accessibilityIdentifier("addExtra")
            }
            if day.sortedExtras.isEmpty {
                Text("Tout ce qui n'était pas prévu : recherche, code-barres, favoris.")
                    .font(Theme.text(.footnote))
                    .foregroundStyle(Theme.muted)
            }
            ForEach(day.sortedExtras) { extra in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(extra.name).font(Theme.text(.subheadline, .semibold))
                        if let quantity = extra.quantityLabel, !quantity.isEmpty {
                            Text(quantity).font(Theme.text(.caption)).foregroundStyle(Theme.muted)
                        }
                    }
                    Spacer()
                    Text(Format.kcal(extra.kcal)).font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
                    DeleteRowButton(label: extra.name) {
                        context.delete(extra)
                        try? context.save()
                    }
                }
            }
        }
        .card()
        .sheet(isPresented: $showAddExtra) {
            QuickAddView(day: day)
        }
    }
}

/// Carte du haut : mangé face à la cible, macros qui se remplissent.
struct JournalHeroCard: View {
    let day: DayPlan
    let isToday: Bool
    /// Cibles du planning ; du profil un jour sans planning.
    let targets: NutritionTargets?
    /// Coût prévu de la journée (« 8,50 € pour le foyer »).
    let cost: String

    var body: some View {
        let actual = day.actualTotals
        let target = Double(targets?.targetKcal ?? 0)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Text(isToday ? "Mangé aujourd'hui" : "Mangé ce jour")
                    .font(Theme.text(.footnote, .medium))
                    .foregroundStyle(Theme.muted)
                Spacer()
                if target > 0 { remainingBadge(actual: actual.kcal, target: target) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.number(actual.kcal, digits: 0))
                    .font(Theme.display(38, .heavy, relativeTo: .largeTitle))
                    .rollingNumber(actual.kcal)
                    .lineLimit(1)
                    .layoutPriority(1)
                if target > 0 {
                    // Une seule ligne en très grande taille (« 1 832 / 2 100 kcal », jamais « kcal » seul dessous).
                    Text("/ \(Format.kcal(target))")
                        .font(Theme.text(.callout))
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("actualKcal")
            if target > 0 {
                ProgressBar(value: actual.kcal / target, fill: actual.kcal > target * 1.1 ? Theme.tomato : Theme.ink,
                    track: Theme.line, height: 8)
            }
            MacroTileRow {
                MacroProgressTile(title: "Protéines", value: actual.proteinG, target: targets.map { Double($0.proteinG) },
                    palette: Theme.protein)
                MacroProgressTile(title: "Glucides", value: actual.carbsG, target: targets.map { Double($0.carbsG) },
                    palette: Theme.carbs)
                MacroProgressTile(title: "Lipides", value: actual.fatG, target: targets.map { Double($0.fatG) },
                    palette: Theme.fat)
            }
            if !day.meals.isEmpty { planned }
        }
        .foregroundStyle(Theme.ink)
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    /// Prévu ce jour, et ses écarts à la cible s'il y en a (FR-011, FR-018b).
    private var planned: some View {
        let totals = day.plannedTotals
        let deviation = Totals.deviation(totals, targetKcal: Double(targets?.targetKcal ?? 0))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Prévu ce jour").foregroundStyle(Theme.muted)
                Spacer()
                Text(verbatim: "\(Format.kcal(totals.kcal)) · \(cost)")
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.trailing)
            }
            .font(Theme.text(.footnote, .semibold))
            .accessibilityElement(children: .combine)
            if targets != nil, Totals.isOffTarget(deviation) {
                WarningBadge(
                    text: String(localized: "Hors cible \(Format.percent(deviation, signed: true))"), systemImage: "exclamationmark.triangle.fill"
                )
            }
            DayBadges(day: day, targets: targets)
        }
    }

    private func remainingBadge(actual: Double, target: Double) -> some View {
        let left = target - actual
        let over = left < 0
        return Text(over ? String(localized: "\(Format.kcal(-left)) en trop") : String(localized: "Reste \(Format.kcal(left))"))
            .font(Theme.text(.caption, .bold))
            .foregroundStyle(over ? Theme.tomatoInk : Theme.success)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(over ? Theme.tomatoSoft : Theme.successSoft, in: Capsule())
    }
}

/// Barre de progression arrondie, plafonnée à 100 %.
struct ProgressBar: View {
    let value: Double
    var fill: Color = Theme.ink
    var track: Color = Theme.line
    var height: CGFloat = 6

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(track)
            FillingBar(fraction: min(max(value, 0), 1), fill: fill)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Tuile de macro : mangé face à la cible, avec sa jauge.
struct MacroProgressTile: View {
    let title: LocalizedStringKey
    let value: Double
    let target: Double?
    let palette: MacroPalette
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Texte jamais coupé : la rangée (`MacroTileRow`) empile les tuiles trop larges ; titre un peu réduit
            // seulement en taille de texte normale (`MacroTileScale`).
            Text(title).font(Theme.text(.caption, .bold)).foregroundStyle(palette.ink)
                .lineLimit(1).minimumScaleFactor(MacroTileScale.title(typeSize))
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(Format.number(value, digits: 0)).font(Theme.text(.headline, .bold)).foregroundStyle(Theme.ink)
                    .rollingNumber(value)
                if let target {
                    Text("/ \(Format.grams(target))").font(Theme.text(.caption2)).foregroundStyle(Theme.muted)
                }
            }
            if let target, target > 0 {
                ProgressBar(value: value / target, fill: palette.bar, track: palette.ink.opacity(0.15), height: 5)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(10)
        .background(palette.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Nom et chiffres d'un repas à cocher : ouvre sa recette ; allergène possible signalé.
private struct MealLink<Content: View>: View {
    let meal: Meal
    let allergies: [String]
    let zoom: Namespace.ID
    @ViewBuilder let content: Content

    var body: some View {
        NavigationLink {
            MealDetailView(meal: meal)
                .navigationTransition(.zoom(sourceID: meal.id, in: zoom))
        } label: {
            HStack(spacing: 12) {
                content
                if AllergyGuard.conflict(in: meal.dto, allergies: allergies) != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Theme.tomato)
                        .accessibilityLabel("Allergène possible")
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .matchedTransitionSource(id: meal.id, in: zoom)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("openMeal")
    }
}

/// Prochain repas du jour : mis en avant, trois actions directes.
struct NextMealCard: View {
    let meal: Meal
    let allergies: [String]
    let zoom: Namespace.ID
    let replace: (() -> Void)?
    let onSelect: (MealStatus, Double?) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Repas remplacé ou supprimé : redessiné une fois avant de disparaître, données plus lisibles (`MealCard`).
        if meal.isDeleted || meal.modelContext == nil {
            Color.clear.frame(height: 0)
        } else {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            MealLink(meal: meal, allergies: allergies, zoom: zoom) {
                MealTile(type: meal.type, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\([meal.time, meal.type.label].compactMap(\.self).joined(separator: " · ")) · À venir")
                        .font(Theme.text(.caption, .bold))
                        .foregroundStyle(meal.type.tileColors.ink)
                    Text(meal.name).font(Theme.text(.headline, .bold)).foregroundStyle(Theme.ink)
                    let macros = Format.macros(
                        protein: Format.grams(meal.proteinG), carbs: Format.grams(meal.carbsG), fat: Format.grams(meal.fatG)
                    )
                    Text("\(Format.kcal(meal.kcal)) · \(meal.prepMinutes) min · \(Format.cost(meal.costEUR))")
                        .font(Theme.text(.caption))
                        .foregroundStyle(Theme.muted)
                    Text(macros)
                        .font(Theme.text(.caption))
                        .foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Grande police : « Mangé » sur sa ligne, « Moitié » et « Sauté » dessous, jamais tronqués (« Ausgelassen »).
            if typeSize >= .xLarge {
                VStack(spacing: 8) {
                    action("Mangé", prominent: true) { onSelect(.eaten, nil) }
                    HStack(spacing: 8) {
                        action("Moitié") { onSelect(.eaten, 0.5) }
                        action("Sauté") { onSelect(.skipped, nil) }
                    }
                }
            } else {
                Grid(horizontalSpacing: 8) {
                    GridRow {
                        action("Mangé", prominent: true) { onSelect(.eaten, nil) }
                            .gridCellColumns(2)
                        action("Moitié") { onSelect(.eaten, 0.5) }
                        action("Sauté") { onSelect(.skipped, nil) }
                    }
                }
            }
        }
        .padding(12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2))
        .contextMenu {
            if let replace {
                Button("Remplacer ce repas", systemImage: "arrow.triangle.2.circlepath", action: replace)
            }
        }
    }

    private func action(_ title: LocalizedStringKey, prominent: Bool = false, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(title)
                .font(Theme.text(.subheadline, .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(prominent ? Theme.onAccent : Theme.ink)
                .background(prominent ? Theme.accent : Theme.line, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("\(Text(title)) : \(meal.name)"))
    }
}

/// Ligne d'un repas : rond à cocher (mangé), statut, appui long pour une part ou « sauté ».
struct MealStatusRow: View {
    let meal: Meal
    let allergies: [String]
    let zoom: Namespace.ID
    let replace: (() -> Void)?
    let onSelect: (MealStatus, Double?) -> Void
    /// Animations d'action : coche (anneau, saut) ou refus (secousse).
    @State private var eatenTick = 0
    @State private var skippedTick = 0

    var body: some View {
        // Repas remplacé ou supprimé : redessiné une fois avant de disparaître, données plus lisibles (`MealCard`).
        if meal.isDeleted || meal.modelContext == nil {
            Color.clear.frame(height: 0)
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: 12) {
            Button {
                onSelect(meal.status == .planned ? .eaten : .planned, nil)
            } label: {
                statusCircle
                    .actionPop(eatenTick)
                    .actionShake(skippedTick)
                    .actionBurst(eatenTick, color: Theme.success, radius: 17)
                    .frame(width: 44, height: 44)
                    // Rond vide : sans forme, seul son trait réagit au toucher.
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(meal.status == .planned ? "Mangé : \(meal.name)" : "Remettre à prévu : \(meal.name)")
            MealLink(meal: meal, allergies: allergies, zoom: zoom) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(meal.name)
                        .font(Theme.text(.subheadline, .semibold))
                        .foregroundStyle(meal.status == .planned ? Theme.ink : Theme.muted)
                        .strikethrough(meal.status == .skipped)
                    Text([meal.time, meal.type.label].compactMap(\.self).joined(separator: " · "))
                        .font(Theme.text(.caption))
                        .foregroundStyle(Theme.muted)
                    Text("\(eatenKcal) · \(meal.prepMinutes) min · \(Format.cost(meal.costEUR))")
                        .font(Theme.text(.caption))
                        .foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let label = statusLabel {
                    Text(label).font(Theme.text(.caption, .bold)).foregroundStyle(meal.status == .eaten ? Theme.success : Theme.muted)
                }
            }
        }
        .onChange(of: meal.statusRaw) { _, new in
            if new == MealStatus.eaten.rawValue { eatenTick += 1 }
            if new == MealStatus.skipped.rawValue { skippedTick += 1 }
        }
        .task {
            // Coché depuis la carte « prochain repas » : la ligne apparaît déjà cochée, animation rejouée.
            guard let changed = meal.statusChangedAt, Date().timeIntervalSince(changed) < 1.5 else { return }
            try? await Task.sleep(for: .milliseconds(250))
            if meal.status == .eaten { eatenTick += 1 } else if meal.status == .skipped { skippedTick += 1 }
        }
        .padding(.vertical, 4)
        .padding(.leading, 2)
        .padding(.trailing, 12)
        .background(meal.status == .planned ? Theme.card : Theme.card.opacity(0.6),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .contextMenu {
            ForEach([1.0, 0.75, 0.5, 0.25], id: \.self) { fraction in
                Button(Format.fraction(fraction)) { onSelect(.eaten, fraction) }
            }
            Button("Sauté", systemImage: "xmark") { onSelect(.skipped, nil) }
            if meal.status != .planned {
                Button("Remettre à prévu", systemImage: "arrow.uturn.backward") { onSelect(.planned, nil) }
            }
            if let replace {
                Divider()
                Button("Remplacer ce repas", systemImage: "arrow.triangle.2.circlepath", action: replace)
            }
        }
    }

    private var eatenKcal: String {
        meal.eatenFraction.map { _ in Format.kcal(meal.eatenMacros.kcal) } ?? Format.kcal(meal.kcal)
    }

    private var statusLabel: String? {
        switch meal.status {
        case .eaten: meal.eatenFraction.map { Format.fraction($0) } ?? String(localized: "Mangé")
        case .skipped: String(localized: "Sauté")
        case .planned: nil
        }
    }

    @ViewBuilder private var statusCircle: some View {
        switch meal.status {
        case .eaten:
            Image(systemName: "checkmark")
                .font(.system(size: 14, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Theme.success, in: Circle())
        case .skipped:
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .heavy))
                .foregroundStyle(Theme.muted)
                .frame(width: 30, height: 30)
                .background(Theme.line, in: Circle())
        case .planned:
            Circle().strokeBorder(Theme.muted.opacity(0.45), lineWidth: 2).frame(width: 30, height: 30)
        }
    }
}
