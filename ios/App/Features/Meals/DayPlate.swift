import ShreddishCore
import StoreKit
import SwiftData
import SwiftUI

/// Assiette d'un jour : une part par repas, reste à manger au centre (spec 035).
struct DayPlate: View {
    @Environment(AppModel.self) private var model
    let day: DayPlan
    let logger: DayLogger
    let targets: NutritionTargets?
    var side: CGFloat = 300

    var body: some View {
        let meals = day.sortedMeals
        PlateView(
            parts: meals.map(Self.part),
            selection: Binding(get: { logger.servedOrder(in: day, today: model.today) }, set: { logger.serve($0, in: day) }),
            side: side
        ) {
            center
        }
    }

    private static func part(_ meal: Meal) -> PlatePart {
        let state: PlatePart.State = switch meal.status {
        case .planned: .planned
        case .eaten: .eaten(meal.eatenFraction ?? 1)
        case .skipped: .skipped
        }
        let status: String? = switch meal.status {
        case .planned: nil
        case .eaten: meal.eatenFraction.map { Format.fraction($0) } ?? String(localized: "Mangé")
        case .skipped: String(localized: "Sauté")
        }
        return PlatePart(
            id: meal.order, weight: max(meal.kcal, 1), palette: meal.type.palette, arts: meal.arts(), state: state,
            label: ["\(meal.type.label) : \(meal.name)", Format.kcal(meal.kcal), status].compactMap(\.self).joined(separator: ", ")
        )
    }

    /// Jusqu'à aujourd'hui : reste à manger, ou mangé une fois dans la cible à 50 kcal près ; jour à venir : prévu.
    private var center: some View {
        let target = Double(targets?.targetKcal ?? 0)
        let isAhead = day.day > model.today
        let actual = day.actualTotals.kcal
        let left = target - actual
        let isOn = !isAhead && Totals.isOnTarget(eatenKcal: actual, targetKcal: target)
        let value = isAhead ? day.plannedTotals.kcal : target > 0 && !isOn ? abs(left) : actual
        let label: LocalizedStringKey = isAhead
            ? "Prévu" : target <= 0 ? "Mangé" : isOn ? "Dans la cible" : left < 0 ? "Au-dessus" : "Reste"
        let unit = side / 300
        return VStack(spacing: 0) {
            Text(label)
                .font(Theme.display(13.5 * unit, .bold, relativeTo: .footnote))
                .foregroundStyle(isOn ? Theme.success : !isAhead && target > 0 && left < 0 ? Theme.tomatoInk : Theme.muted)
            Text(Format.number(value, digits: 0))
                .font(Theme.display((value >= 1000 ? 38 : 44) * unit, .heavy, relativeTo: .title))
                .tracking(-1)
                .foregroundStyle(Theme.ink)
                .rollingNumber(value)
            Text(verbatim: target > 0 ? "/ \(Format.kcal(target))" : "kcal")
                .font(Theme.text(.caption))
                .foregroundStyle(Theme.muted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        // Rond de taille fixe : texte réduit plutôt que débordant sur les parts.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("actualKcal")
    }
}

/// Repas servi : heure, nom, chiffres, fiche ; « Mangé », « Moitié », « Sauté ».
struct ServedMealCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.requestReview) private var requestReview
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let meal: Meal
    let logger: DayLogger
    let access: DayAccess
    let allergies: [String]
    let zoom: Namespace.ID
    /// Pointe vers l'assiette, au-dessus.
    var points = true
    let replace: (Meal) -> Void
    /// Feuille « Quelle part ? ».
    let choosePart: (Meal) -> Void

    var body: some View {
        // Repas remplacé ou supprimé : redessiné une fois avant de disparaître, données plus lisibles.
        if meal.isDeleted || meal.modelContext == nil {
            Color.clear.frame(height: 0)
        } else {
            card
        }
    }

    private var card: some View {
        let palette = meal.type.palette
        return VStack(alignment: .leading, spacing: 14) {
            MealLink(meal: meal, zoom: zoom, source: "served") {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: [meal.time, meal.type.label].compactMap(\.self).joined(separator: " · "))
                            .font(Theme.text(.footnote, .bold))
                            .foregroundStyle(palette.ink)
                        Text(meal.name)
                            .font(Theme.display(22, .heavy, relativeTo: .title3))
                            .tracking(-0.4)
                            .foregroundStyle(Theme.ink)
                            .contentTransition(.opacity)
                        Text("\(Format.kcal(meal.kcal)) · \(meal.prepMinutes) min · \(Format.cost(meal.costEUR))")
                            .font(Theme.text(.footnote))
                            .foregroundStyle(Theme.muted)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    RoundLabel(icon: "right", kind: .well, iconSize: 20)
                }
            }
            .accessibilityIdentifier("servedMeal")
            if AllergyGuard.conflict(in: meal.dto, allergies: allergies) != nil {
                Tag("Allergène possible", icon: "alert", palette: Theme.action)
            }
            if access.logs { actions }
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Theme.card)
                .overlay(alignment: .top) {
                    // Pointe vers l'assiette.
                    if points {
                        RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.card)
                            .frame(width: 22, height: 22).rotationEffect(.degrees(45)).offset(y: -8)
                    }
                }
                .marketShadow()
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.2), value: meal.statusRaw)
        .contextMenu {
            if access.isEditable {
                Button("Remplacer ce repas", systemImage: "arrow.triangle.2.circlepath") { replace(meal) }
            }
        }
    }

    private var eaten: some View {
        Button { set(.eaten) } label: { IconText("Mangé", icon: "check") }
            .buttonStyle(.market)
            .accessibilityIdentifier("servedEaten")
    }

    @ViewBuilder private func others(hugging: Bool) -> some View {
        Button("Moitié") { set(.eaten, 0.5) }
            .buttonStyle(.market(.calm, hugging: hugging))
            .accessibilityIdentifier("servedHalf")
        Button("Sauté") { set(.skipped) }
            .buttonStyle(.market(.calm, hugging: hugging))
            .accessibilityIdentifier("servedSkipped")
    }

    @ViewBuilder private var actions: some View {
        switch meal.status {
        case .planned:
            // Une ligne si les trois tiennent, sinon « Mangé » au-dessus ; jamais tronqués (« Ausgelassen »).
            ViewThatFits(in: .horizontal) {
                if typeSize < .xLarge { HStack(spacing: 6) { eaten; others(hugging: true) } }
                VStack(spacing: 8) { eaten; HStack(spacing: 8) { others(hugging: false) } }
                VStack(spacing: 8) { eaten; others(hugging: false) }
            }
            .lineLimit(1)
        case .eaten:
            HStack(spacing: 8) {
                Button { choosePart(meal) } label: {
                    IconText(verbatim: Format.fraction(meal.eatenFraction ?? 1), icon: "check")
                }
                .buttonStyle(.market(.tinted(MacroPalette(soft: Theme.leaf.ink, ink: Theme.leaf.soft, bar: Theme.leaf.bar))))
                .accessibilityHint("Changer la part mangée")
                .accessibilityIdentifier("servedPart")
                undo
            }
        case .skipped:
            HStack(spacing: 8) {
                Text("Repas sauté")
                    .font(Theme.text(.body, .bold))
                    .foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Theme.well, in: Capsule())
                undo
            }
        }
    }

    private var undo: some View {
        Button("Annuler") { set(.planned) }
            .buttonStyle(.market(.calm, hugging: true))
            .lineLimit(1)
            .layoutPriority(1)
            .accessibilityIdentifier("servedUndo")
    }

    private func set(_ status: MealStatus, _ fraction: Double? = nil) {
        logger.set(meal, status, fraction: fraction, model: model, context: context)
        if status == .eaten { DayLogger.askForReviewIfDeserved(requestReview, model: model, context: context) }
    }
}

/// Ouvre la fiche d'un repas, avec le zoom depuis la carte touchée.
struct MealLink<Content: View>: View {
    let meal: Meal
    let zoom: Namespace.ID
    /// Origine du zoom : le même repas est montré à deux endroits (assiette, menu).
    let source: String
    @ViewBuilder let content: Content

    var body: some View {
        let id = "\(source)-\(meal.id)"
        NavigationLink {
            MealDetailView(meal: meal).navigationTransition(.zoom(sourceID: id, in: zoom))
        } label: {
            content
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .matchedTransitionSource(id: id, in: zoom)
        }
        .buttonStyle(PressableStyle())
    }
}

/// Macros du jour : mangées jusqu'à aujourd'hui, prévues ensuite.
struct DayMacros: View {
    @Environment(AppModel.self) private var model
    let day: DayPlan
    let targets: NutritionTargets?

    var body: some View {
        let isAhead = day.day > model.today
        let totals = isAhead ? day.plannedTotals : day.actualTotals
        VStack(alignment: .leading, spacing: 14) {
            // Les trois sur une ligne, ou les trois sur deux.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { gauges(totals, isStacked: false) }
                EvenRow(spacing: 16) { gauges(totals, isStacked: true) }
            }
            flags(isAhead: isAhead)
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder private func gauges(_ totals: MacroTotals, isStacked: Bool) -> some View {
        MacroGauge(
            title: "Protéines", value: totals.proteinG, target: targets.map { Double($0.proteinG) }, palette: Theme.protein, isStacked: isStacked
        )
        MacroGauge(title: "Glucides", value: totals.carbsG, target: targets.map { Double($0.carbsG) }, palette: Theme.carbs, isStacked: isStacked)
        MacroGauge(title: "Lipides", value: totals.fatG, target: targets.map { Double($0.fatG) }, palette: Theme.fat, isStacked: isStacked)
    }

    /// Écart du jour prévu à la cible (FR-011, FR-018b) et glucides nettement au-dessus (spec 004).
    @ViewBuilder private func flags(isAhead: Bool) -> some View {
        if !day.meals.isEmpty, let targets {
            let planned = day.plannedTotals
            let deviation = Totals.deviation(planned, targetKcal: Double(targets.targetKcal))
            let isOff = Totals.isOffTarget(deviation)
            let carbs = targets.macros.carbsG > 0 ? planned.carbsG / targets.macros.carbsG - 1 : 0
            if isOff || isAhead || carbs > 0.15 {
                WrapLayout {
                    if isOff {
                        Tag(String(localized: "Hors cible \(Format.percent(deviation, signed: true))"), icon: "alert", palette: Theme.action)
                    } else if isAhead {
                        Tag("Dans la cible", icon: "check", palette: Theme.leaf)
                    }
                    if carbs > 0.15 {
                        Tag(String(localized: "Glucides \(Format.percent(carbs, signed: true))"), palette: Theme.carbs)
                    }
                }
            }
        }
    }
}

/// Colonnes égales, empilées en très grande taille de texte.
struct EvenRow<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing)) : AnyLayout(HStackLayout(alignment: .top, spacing: spacing))
        layout { content }
    }
}

/// « Quelle part ? » : assiette entamée, part mangée, sauté, remis à prévu, remplacé.
struct PartSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let meal: Meal
    let logger: DayLogger
    let canReplace: Bool
    let replace: () -> Void
    @State private var fraction = 1.0

    var body: some View {
        MarketSheet("Quelle part ?", subtitle: meal.name) {
            VStack(spacing: 4) {
                StillPlate(items: StillPlate.arrange(meal.arts()), side: 220)
                    .mask { PartMask(fraction: fraction).padding(-20) }
                    .background { StillPlate(items: [], side: 220) }
                    .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.2), value: fraction)
                    .padding(.bottom, 14)
                Text(Format.kcal(meal.kcal * fraction))
                    .font(Theme.display(34, .heavy, relativeTo: .largeTitle))
                    .tracking(-0.8)
                    .foregroundStyle(Theme.ink)
                    .rollingNumber(meal.kcal * fraction)
                Text(Format.fraction(fraction)).font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity)
            SegmentBar(options: [
                .init(0.25, verbatim: "¼"), .init(0.5, verbatim: "½"), .init(0.75, verbatim: "¾"), .init(1, "Tout"),
            ], selection: $fraction)
            Button { done { logger.set(meal, .eaten, fraction: fraction, model: model, context: context) } } label: {
                IconText("Enregistrer la part", icon: "check")
            }
            .buttonStyle(.market)
            .accessibilityIdentifier("savePart")
            RowCard {
                row("Sauté", detail: String(localized: "Reste dans ton stock"), icon: "x") {
                    done { logger.set(meal, .skipped, model: model, context: context) }
                }
                if meal.status != .planned {
                    row("Remettre à prévu", icon: "hist") { done { logger.set(meal, .planned, model: model, context: context) } }
                }
                if canReplace { row("Remplacer ce repas", icon: "swap", action: replace) }
            }
        }
        .onAppear { fraction = meal.status == .eaten ? meal.eatenFraction ?? 1 : 1 }
    }

    private func row(_ title: LocalizedStringKey, detail: String? = nil, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            MarketRow(title: Text(title), detail: detail) {
                ArtTile(glyph: .icon(icon), palette: Theme.neutral)
            } trailing: {
                RowChevron()
            }
        }
        .buttonStyle(PressableStyle())
    }

    private func done(_ action: () -> Void) {
        action()
        dismiss()
    }
}

/// Secteur visible de l'assiette entamée, depuis le haut.
private struct PartMask: Shape {
    var fraction: Double
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard fraction < 0.999 else { return Path(rect) }
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        path.move(to: center)
        path.addArc(
            center: center, radius: rect.width, startAngle: .degrees(-90 - 360 * fraction), endAngle: .degrees(-90), clockwise: false
        )
        path.closeSubpath()
        return path
    }
}
