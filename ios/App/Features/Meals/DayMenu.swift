import ShreddishCore
import StoreKit
import SwiftData
import SwiftUI

/// « Au menu » : tous les repas du jour, à cocher d'un geste ; le nom ouvre la fiche.
struct DayMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.requestReview) private var requestReview
    let day: DayPlan
    let logger: DayLogger
    let access: DayAccess
    let allergies: [String]
    let zoom: Namespace.ID
    /// Coût de la journée pour le foyer.
    let cost: String
    let replace: (Meal) -> Void
    let choosePart: (Meal) -> Void
    let regenerate: () -> Void

    var body: some View {
        let meals = day.sortedMeals
        VStack(alignment: .leading, spacing: 8) {
            SectionHead("Au menu") {
                HStack(spacing: 2) {
                    if day.day <= model.today {
                        let done = meals.filter { $0.status != .planned }.count
                        // Une tranche par repas, vidée depuis la pointe.
                        RadishView(height: 38, slices: meals.count, gone: done, outlined: true).rotationEffect(.degrees(12)).padding(.vertical, -6).padding(.trailing, 5)
                        NoteText("\(done) sur \(meals.count) · \(cost)")
                            .accessibilityLabel("\(done) sur \(meals.count) cochés")
                            .accessibilityIdentifier("checkedMeals")
                    } else {
                        NoteText(cost)
                    }
                    if access.isEditable {
                        RoundButton("Régénérer la journée", icon: "refresh", kind: .clear, action: regenerate)
                            .disabled(model.isBusy || !meals.contains { $0.status == .planned })
                            .accessibilityIdentifier("regenerateDay")
                            .padding(.trailing, -10)
                    }
                }
            }
            RowCard {
                ForEach(meals) { meal in
                    MealRow(
                        meal: meal, logger: logger, access: access, allergies: allergies, zoom: zoom, replace: replace, choosePart: choosePart
                    )
                }
            }
            if access.logs { bulkActions(meals) }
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

    /// Jour passé (écart, cheat meal) : repas encore prévus sautés d'un coup, annulable (2026-12-20, FR-018d).
    @ViewBuilder private func bulkActions(_ meals: [Meal]) -> some View {
        let skipped = logger.undoableSkips(in: day)
        if !skipped.isEmpty {
            HStack(spacing: 12) {
                Text("\(skipped.count) repas marqués comme sautés.")
                    .font(Theme.text(.subheadline, .semibold))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Annuler") { logger.undoBulkSkip(in: day, model: model, context: context) }
                    .buttonStyle(.market(.calm, small: true, hugging: true))
                    .accessibilityIdentifier("undoSkipRemaining")
            }
            .padding(.leading, 10)
            .marketCard(padding: 8, radius: 30)
        } else if day.day < model.today, meals.contains(where: { $0.status == .planned }) {
            Button("Marquer les repas restants comme sautés") { logger.skipRemaining(in: day, model: model, context: context) }
                .buttonStyle(.market(.calm))
                .accessibilityIdentifier("skipRemaining")
            NoteText("Les ingrédients des repas sautés restent dans ton stock.").padding(.horizontal, 4)
        }
    }
}

/// Ligne d'un repas : ses aliments, son nom, son état, son rond à cocher ; appui long pour une part ou « sauté ».
private struct MealRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.requestReview) private var requestReview
    let meal: Meal
    let logger: DayLogger
    let access: DayAccess
    let allergies: [String]
    let zoom: Namespace.ID
    let replace: (Meal) -> Void
    let choosePart: (Meal) -> Void
    /// Animations d'action : coche (anneau, éclats) ou refus (secousse).
    @State private var eatenTick = 0
    @State private var skippedTick = 0

    var body: some View {
        // Repas remplacé ou supprimé : redessiné une fois avant de disparaître, données plus lisibles.
        if meal.isDeleted || meal.modelContext == nil {
            Color.clear.frame(height: 0)
        } else if access.logs {
            row.contextMenu { menu }
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: 4) {
            MealLink(meal: meal, zoom: zoom, source: "row") {
                HStack(spacing: 13) {
                    MealArtTile(type: meal.type, arts: meal.arts(2))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(meal.name)
                            .font(Theme.text(.body, .semibold))
                            .foregroundStyle(Theme.ink)
                            .strikethrough(meal.status == .skipped)
                        Text(verbatim: "\(status) · \(kcal)")
                            .font(Theme.text(.footnote))
                            .foregroundStyle(Theme.muted)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if AllergyGuard.conflict(in: meal.dto, allergies: allergies) != nil {
                        Ico("alert", size: 20).foregroundStyle(Theme.radishInk)
                            .accessibilityHidden(false)
                            .accessibilityLabel("Allergène possible")
                    }
                }
                .opacity(meal.status == .skipped ? 0.6 : 1)
            }
            .accessibilityIdentifier("openMeal")
            if access.logs { check }
        }
        .padding(.vertical, 9)
        .frame(minHeight: 74)
        .onChange(of: meal.statusRaw) { _, new in
            if new == MealStatus.eaten.rawValue { eatenTick += 1 }
            if new == MealStatus.skipped.rawValue { skippedTick += 1 }
        }
    }

    private var check: some View {
        Button {
            set(meal.status == .planned ? .eaten : .planned)
        } label: {
            ZStack {
                if meal.status == .skipped {
                    Ico("x", size: 16).foregroundStyle(Theme.muted).frame(width: 28, height: 28).background(Theme.well, in: Circle())
                } else {
                    CheckCircle(isOn: meal.status == .eaten)
                }
            }
            .actionShake(skippedTick)
            .actionBurst(eatenTick, color: Theme.check, radius: 16)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, -8)
        .accessibilityLabel(meal.status == .planned ? "Mangé : \(meal.name)" : "Remettre à prévu : \(meal.name)")
    }

    @ViewBuilder private var menu: some View {
        ForEach([1.0, 0.75, 0.5, 0.25], id: \.self) { fraction in
            Button(Format.fraction(fraction)) { set(.eaten, fraction) }
        }
        Button("Sauté", systemImage: "xmark") { set(.skipped) }
        if meal.status != .planned {
            Button("Remettre à prévu", systemImage: "arrow.uturn.backward") { set(.planned) }
        }
        // Mangé ou sauté : déjà dans le journal, remis à prévu d'abord.
        if access.isEditable, meal.status == .planned {
            Divider()
            Button("Remplacer ce repas", systemImage: "arrow.triangle.2.circlepath") { replace(meal) }
        }
    }

    private var kcal: String { Format.kcal(meal.status == .eaten ? meal.eatenMacros.kcal : meal.kcal) }

    /// « Mangé à moitié », « Sauté », sinon l'heure et le moment.
    private var status: String {
        switch meal.status {
        case .eaten: meal.eatenFraction.map { Format.fraction($0) } ?? String(localized: "Mangé")
        case .skipped: String(localized: "Sauté")
        case .planned: [meal.time, meal.type.label].compactMap(\.self).joined(separator: " · ")
        }
    }

    private func set(_ status: MealStatus, _ fraction: Double? = nil) {
        logger.set(meal, status, fraction: fraction, model: model, context: context)
        if status == .eaten { DayLogger.askForReviewIfDeserved(requestReview, model: model, context: context) }
    }
}

/// Écarts d'un jour : ce qui n'était pas prévu. Carte carrée à côté de l'eau, ligne large un jour à venir.
struct ExtrasCard: View {
    @Environment(AppModel.self) private var model
    let day: DayPlan
    /// À côté de la carte de l'eau.
    var isSquare = true
    let add: () -> Void
    let open: () -> Void

    var body: some View {
        let extras = day.sortedExtras
        let kcal = extras.reduce(0) { $0 + $1.kcal }
        if isSquare {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: extras.isEmpty ? add : open) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Écarts").font(Theme.display(20, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                            .accessibilityAddTraits(.isHeader)
                        if extras.isEmpty {
                            Text(day.day == model.today ? "Hors planning : rien aujourd'hui" : "Hors planning : rien ce jour")
                                .font(Theme.text(.footnote)).foregroundStyle(Theme.budget.ink)
                        } else {
                            Text(Format.kcal(kcal))
                                .font(Theme.display(26, .heavy, relativeTo: .title2)).foregroundStyle(Theme.ink).rollingNumber(kcal)
                            Text(verbatim: extras.map(\.name).joined(separator: ", "))
                                .font(Theme.text(.footnote)).foregroundStyle(Theme.budget.ink).lineLimit(2)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("openExtras")
                Spacer(minLength: 0)
                FoodImage(FoodArt.match(extras.last?.name ?? "") ?? "chocolat", size: 54)
                    .modifier(Sway())
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, extras.isEmpty ? -8 : -4)
                Button(action: add) { IconText("Ajouter", icon: "plus", size: 18) }
                    .buttonStyle(.market(.tinted(Theme.budget), small: true))
                    .accessibilityIdentifier("addExtra")
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .softCard(Theme.budget, padding: 16)
        } else {
            Button(action: extras.isEmpty ? add : open) {
                HStack(spacing: 13) {
                    FoodImage("chocolat", size: 42)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(extras.isEmpty ? "Ajouter un écart" : "Écarts").font(Theme.text(.body, .bold)).foregroundStyle(Theme.ink)
                        Text(verbatim: extras.isEmpty
                            ? String(localized: "Prévu hors planning ce jour-là")
                            : "\(Format.kcal(kcal)) · \(extras.map(\.name).joined(separator: ", "))")
                            .font(Theme.text(.footnote)).foregroundStyle(Theme.budget.ink)
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Ico(extras.isEmpty ? "plus" : "right", size: 20).foregroundStyle(Theme.ink)
                }
                .softCard(Theme.budget, padding: 16)
            }
            .buttonStyle(PressableStyle())
            .accessibilityIdentifier(extras.isEmpty ? "addExtra" : "openExtras")
        }
    }
}

/// « Écarts de mardi » : total, liste à supprimer, ajout.
struct ExtrasSheet: View {
    @Environment(\.modelContext) private var context
    let day: DayPlan
    let add: () -> Void

    var body: some View {
        let extras = day.sortedExtras
        let kcal = extras.reduce(0) { $0 + $1.kcal }
        MarketSheet("Écarts de \(Format.weekdayName(day.day))") {
            HStack {
                (Text(Format.number(kcal, digits: 0)).font(Theme.display(46, .heavy, relativeTo: .largeTitle)).foregroundStyle(Theme.ink)
                    + Text(verbatim: " ") + Text("kcal hors planning").font(Theme.text(.body)).foregroundStyle(Theme.budget.ink))
                    .rollingNumber(kcal)
                    .frame(maxWidth: .infinity, alignment: .leading)
                FoodImage("chocolat", size: 64).modifier(Sway())
            }
            .softCard(Theme.budget)
            if !extras.isEmpty {
                RowCard {
                    ForEach(extras) { extra in
                        MarketRow(title: Text(verbatim: extra.name), detail: extra.quantityLabel) {
                            FoodImage(FoodArt.match(extra.name) ?? "plat", size: 40)
                        } trailing: {
                            Text(Format.kcal(extra.kcal)).font(Theme.text(.subheadline, .bold)).foregroundStyle(Theme.ink)
                            Button {
                                withAnimation(Motion.snappy) { context.delete(extra) }
                                try? context.save()
                            } label: {
                                RoundLabel(icon: "trash", kind: .clear, tint: Theme.radishInk, iconSize: 20)
                            }
                            .buttonStyle(SpringPressStyle())
                            .padding(.trailing, -10)
                            .accessibilityLabel("Supprimer \(extra.name)")
                        }
                    }
                }
            }
        } footer: {
            Button(action: add) { IconText("Ajouter un écart", icon: "plus") }
                .buttonStyle(.market)
                .accessibilityIdentifier("addExtraFromList")
        }
    }
}
