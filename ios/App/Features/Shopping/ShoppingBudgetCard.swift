import ShreddishCore
import SwiftUI

/// Carte de tête des courses : ticket estimé, coût de la semaine face au budget (specs 013 et 018).
struct ShoppingBudgetCard: View {
    let summary: ShoppingSummary
    let preferences: Preferences?
    /// Jours du planning : budget au prorata (spec 021, FR-2101).
    var days = 7
    /// Portions du foyer : budget saisi par portion × portions (2026-12-15).
    var portions = 1.0
    /// Avancement des courses ; `nil` une fois validées.
    var progress: ShoppingProgress?

    var body: some View {
        let cost = summary.weekCostEur
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Courses estimées").font(Theme.text(.footnote, .medium)).foregroundStyle(Theme.muted)
                Spacer()
                if let preferences { badge(cost: summary.checkoutEur, stock: summary.keptEur, preferences: preferences) }
            }
            Text(Format.cost(summary.checkoutEur))
                .font(Theme.display(38, .heavy, relativeTo: .largeTitle))
                .rollingNumber(summary.checkoutEur)
                .monospacedDigit()
                .accessibilityIdentifier("weekCost")
            FrancePriceNote()
            if let preferences {
                BudgetBar(summary: summary, preferences: preferences, days: days, portions: portions)
                    .frame(height: 10)
                    .padding(.vertical, 4)
                // Légende de la barre : plein, ce que l'on mange cette semaine ; clair, le stock pour la suite.
                if summary.keptEur >= 0.5 {
                    let fill = BudgetBar.fill(summary: summary, preferences: preferences, days: days, portions: portions)
                    let eaten = legend(fill, String(localized: "\(Format.cost(cost)) pour les repas de la semaine"))
                    let stock = legend(fill.opacity(0.45), String(localized: "\(Format.cost(summary.keptEur)) en réserve pour la suite"))
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) { eaten; stock }
                        VStack(alignment: .leading, spacing: 4) { eaten; stock }
                    }
                    .font(Theme.text(.caption))
                    .foregroundStyle(Theme.muted)
                    .accessibilityIdentifier("budgetLegendStock")
                }
                // Repères de la barre : trait du budget, zone de tolérance close par le trait du plafond (au moins 3:1).
                // Foyer de plusieurs portions : total du foyer, avec le nombre de portions (2026-12-15).
                let budget = Format.money(preferences.budget(days: days, portions: portions), whole: true)
                let budgetText = portions > 1
                    ? String(localized: "Budget \(budget) pour \(Format.portion(portions))")
                    : String(localized: "Budget \(budget)")
                let ceiling = Format.money(preferences.budgetCeiling(days: days, portions: portions), whole: true)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        markerLegend(zone: nil, tick: Theme.ink, budgetText)
                        markerLegend(zone: Theme.wheat, tick: Theme.wheatInk, String(localized: "Plafond \(ceiling)"))
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        markerLegend(zone: nil, tick: Theme.ink, budgetText)
                        markerLegend(zone: Theme.wheat, tick: Theme.wheatInk, String(localized: "Plafond \(ceiling)"))
                    }
                }
                .font(Theme.text(.caption))
                .foregroundStyle(Theme.muted)
                .accessibilityIdentifier("budgetLegend")
            }
            if summary.wastedEur >= 0.5 {
                Text("Dont \(Format.cost(summary.wastedEur)) de restes à finir vite (paquets entamés)")
                    .font(Theme.text(.caption))
                    .foregroundStyle(Theme.tomatoInk)
            }
            if let progress {
                Rectangle().fill(Theme.line).frame(height: 1).padding(.vertical, 4)
                ProgressSection(progress: progress)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func legend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 12, height: 8)
            Text(text)
        }
    }

    /// Légende d'un repère : trait vertical comme sur la barre, précédé de sa zone s'il y en a une.
    private func markerLegend(zone: Color?, tick: Color, _ text: String) -> some View {
        HStack(spacing: 5) {
            HStack(spacing: 0) {
                if let zone { Rectangle().fill(zone).frame(width: 10, height: 8) }
                RoundedRectangle(cornerRadius: 1).fill(tick).frame(width: 2.5, height: 12)
            }
            Text(text)
        }
    }

    private func badge(cost: Double, stock: Double, preferences: Preferences) -> some View {
        let status = BudgetStatus(cost: cost, preferences: preferences, days: days, portions: portions, stock: stock)
        return Text(status.text)
            .font(Theme.text(.caption, .bold))
            .foregroundStyle(status.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(status.soft, in: Capsule())
    }
}

/// Articles cochés et prix de ce qui reste à acheter (specs 018 et 019).
struct ShoppingProgress {
    let remaining: Double
    let checked: Int
    let total: Int
}

/// Reste à acheter, mis à jour à chaque coche, et barre des articles cochés.
private struct ProgressSection: View {
    let progress: ShoppingProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(progress.checked == progress.total ? "Tout est coché" : "Reste à acheter")
                        .font(Theme.text(.subheadline, .bold))
                    Text("\(progress.checked) sur \(progress.total) articles cochés")
                        .font(Theme.text(.caption))
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                Text(Format.cost(progress.remaining))
                    .font(Theme.display(24, .heavy, relativeTo: .title2))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .motion(value: progress.remaining)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("remainingCost")
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line)
                    Capsule().fill(Theme.ink)
                        .frame(width: proxy.size.width * CGFloat(progress.checked) / CGFloat(max(progress.total, 1)))
                        .motion(value: progress.checked)
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
        }
    }
}

/// Position du coût face au budget et à la tolérance. `cost` : euros France (catalogue), budget : devise locale.
@MainActor
struct BudgetStatus {
    let standing: BudgetStanding
    let inBudget: Bool
    /// Au-dessus du plafond seulement à cause du stock gardé pour la suite (spec 027, FR-2723).
    let stockOverCeiling: Bool
    /// Au-dessus du plafond (hors cas du stock) : rouge ; entre budget et plafond : ambre (FR-2704).
    let overCeiling: Bool
    let text: String
    /// Budget et plafond du foyer pour la période, devise locale.
    let budget: Double
    let ceiling: Double

    /// `stock` : restes gardés pour la suite compris dans `cost` (euros France), 0 si le budget porte sur le mangé.
    /// `portions` : foyer, budget saisi par portion × portions (2026-12-15).
    init(cost franceCost: Double, preferences: Preferences, days: Int, portions: Double, stock: Double = 0) {
        let level = Prices.shared.level
        let cost = level.local(franceCost)
        budget = preferences.budget(days: days, portions: portions)
        let ceiling = preferences.budgetCeiling(days: days, portions: portions)
        self.ceiling = ceiling
        standing = BudgetStanding.of(
            checkout: cost, eaten: level.local(franceCost - stock), budget: budget, ceiling: ceiling
        )
        inBudget = standing == .inBudget
        stockOverCeiling = standing == .stockOverCeiling
        overCeiling = standing == .overCeiling
        // Dépassement compté depuis le plafond, comme l'avertissement de la semaine : une seule référence.
        text = if inBudget {
            String(localized: "Dans le budget")
        } else if stockOverCeiling {
            String(localized: "Hors réserve, dans le plafond")
        } else if overCeiling {
            String(localized: "\(Format.money(cost - ceiling)) au-dessus du plafond")
        } else {
            String(localized: "Sous le plafond")
        }
    }

    var ink: Color { inBudget ? Theme.success : overCeiling ? Theme.tomatoInk : Theme.wheatInk }
    /// Fond de la pastille : vert, ambre (tolérance, stock) ou rouge (au-delà du plafond).
    var soft: Color { inBudget ? Theme.successSoft : overCeiling ? Theme.tomatoSoft : Theme.wheat.opacity(0.35) }
}

/// Coût de la semaine face au budget : zone du budget, zone de tolérance colorée jusqu'au plafond, deux repères :
/// le budget et la fin de la tolérance ; au-delà, la barre les dépasse. Plein : ce que l'on mange cette semaine ; en clair jusqu'au ticket : le stock pour la suite (paquets
/// entamés). Couleur selon le ticket (spec 027) : vert dans le budget, ambre dans la tolérance ou quand seul le stock
/// le fait dépasser (FR-2723), rouge au-delà. Montants en euros France.
struct BudgetBar: View {
    let summary: ShoppingSummary
    let preferences: Preferences
    let days: Int
    /// Portions du foyer (2026-12-15).
    let portions: Double

    var body: some View {
        let level = Prices.shared.level
        let cost = level.local(summary.weekCostEur)
        let checkout = max(level.local(summary.checkoutEur), cost)
        let budget = max(preferences.budget(days: days, portions: portions), 1)
        let ceiling = max(preferences.budgetCeiling(days: days, portions: portions), budget)
        let scale = max(ceiling, checkout) * 1.04
        let fill = Self.fill(summary: summary, preferences: preferences, days: days, portions: portions)
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.line)
                // Zone de tolérance : du budget au plafond.
                Rectangle()
                    .fill(Theme.wheat)
                    .frame(width: width * (ceiling - budget) / scale)
                    .offset(x: width * budget / scale)
                // Restes gardés pour la suite : jusqu'au ticket, en clair.
                if checkout > cost + 0.5 {
                    FillingBar(fraction: min(checkout / scale, 1), fill: fill.opacity(0.45))
                }
                FillingBar(fraction: min(cost / scale, 1), fill: fill)
            }
            .clipShape(Capsule())
            .overlay(alignment: .leading) {
                marker(at: width * budget / scale, height: proxy.size.height, color: Theme.ink)
                    .accessibilityIdentifier("budgetMarker")
            }
            .overlay(alignment: .leading) {
                if ceiling > budget + 0.5 {
                    marker(at: width * ceiling / scale, height: proxy.size.height, color: Theme.wheatInk)
                }
            }
        }
        .accessibilityHidden(true)
    }

    /// Couleur de la barre : vert si le ticket tient dans le budget, ambre si le mangé tient sous le plafond, rouge sinon.
    static func fill(summary: ShoppingSummary, preferences: Preferences, days: Int, portions: Double) -> Color {
        let level = Prices.shared.level
        let budget = max(preferences.budget(days: days, portions: portions), 1)
        let ceiling = max(preferences.budgetCeiling(days: days, portions: portions), budget)
        if level.local(summary.checkoutEur) <= budget + 0.005 { return Theme.success }
        return level.local(summary.weekCostEur) <= ceiling + 0.005 ? Theme.wheatInk : Theme.tomato
    }

    /// Repère détaché de la barre par un liseré de la couleur de la carte.
    private func marker(at x: CGFloat, height: CGFloat, color: Color) -> some View {
        Rectangle().fill(color)
            .frame(width: 2, height: height + 8)
            .padding(.horizontal, 1)
            .background(Theme.card)
            .offset(x: x - 2)
    }
}
