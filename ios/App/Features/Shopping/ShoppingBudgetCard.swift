import ShreddishCore
import SwiftUI

/// Carte de tête des courses : ticket estimé, coût de la semaine face au budget (specs 013 et 018).
struct ShoppingBudgetCard: View {
    let summary: ShoppingSummary
    let preferences: Preferences?
    /// Jours du planning : budget au prorata (spec 021, FR-2101).
    var days = 7
    /// Avancement des courses ; `nil` une fois validées.
    var progress: ShoppingProgress?
    @AppStorage(BudgetBasis.storageKey) private var basis = BudgetBasis.checkout

    var body: some View {
        let cost = summary.weekCostEur
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Ticket estimé").font(Theme.text(.footnote, .medium)).foregroundStyle(Theme.muted)
                Spacer()
                if let preferences { badge(cost: summary.budgetCostEur(basis), preferences: preferences) }
            }
            Text(Format.cost(summary.checkoutEur))
                .font(Theme.display(38, .heavy, relativeTo: .largeTitle))
                .rollingNumber(summary.checkoutEur)
                .monospacedDigit()
                .accessibilityIdentifier("weekCost")
            // Ce que l'on mange cette semaine (comparé au budget) et ce qui reste pour la suite.
            if summary.keptEur >= 0.5 {
                Text("\(Format.cost(cost)) mangés cette semaine · \(Format.cost(summary.keptEur)) de stock pour la suite")
                    .font(Theme.text(.caption, .semibold))
                    .foregroundStyle(Theme.ink)
            }
            FrancePriceNote()
            if let preferences {
                BudgetBar(summary: summary, preferences: preferences, days: days, basis: basis)
                    .frame(height: 10)
                    .padding(.vertical, 4)
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    legend(Theme.line, String(localized: "Budget \(Format.money(preferences.budget(days: days), whole: true))"))
                    let ceiling = Format.money(preferences.budgetCeiling(days: days), whole: true)
                    legend(Theme.wheat, String(localized: "Tolérance jusqu'à \(ceiling)"))
                }
                .font(Theme.text(.caption))
                .foregroundStyle(Theme.muted)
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

    private func badge(cost: Double, preferences: Preferences) -> some View {
        let status = BudgetStatus(cost: cost, preferences: preferences, days: days)
        return Text(status.text)
            .font(Theme.text(.caption, .bold))
            .foregroundStyle(status.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(status.inBudget ? Theme.successSoft : Theme.tomatoSoft, in: Capsule())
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
    let inBudget: Bool
    let text: String

    init(cost franceCost: Double, preferences: Preferences, days: Int) {
        let cost = Prices.shared.level.local(franceCost)
        let gap = cost - preferences.budget(days: days)
        inBudget = gap <= 0.005
        text = if inBudget {
            String(localized: "Dans le budget")
        } else if cost > preferences.budgetCeiling(days: days) + 0.005 {
            String(localized: "\(Format.money(gap)) au-dessus du budget")
        } else {
            String(localized: "Dans la tolérance")
        }
    }

    var ink: Color { inBudget ? Theme.success : Theme.tomatoInk }
}

/// Coût de la semaine face au budget : zone du budget, zone de tolérance colorée jusqu'au plafond, repère entre
/// les deux. Plein : ce que l'on mange cette semaine ; en clair jusqu'au ticket : le stock pour la suite (paquets
/// entamés). Couleur selon le montant comparé au budget (spec 027, ticket ou mangé) : vert dans le budget, ambre
/// dans la tolérance, rouge au-delà. Montants en euros France.
struct BudgetBar: View {
    let summary: ShoppingSummary
    let preferences: Preferences
    let days: Int
    let basis: BudgetBasis

    var body: some View {
        let level = Prices.shared.level
        let cost = level.local(summary.weekCostEur)
        let checkout = max(level.local(summary.checkoutEur), cost)
        let compared = level.local(summary.budgetCostEur(basis))
        let budget = max(preferences.budget(days: days), 1)
        let ceiling = max(preferences.budgetCeiling(days: days), budget)
        let scale = max(ceiling, checkout) * 1.04
        let fill = compared <= budget + 0.005 ? Theme.success : compared <= ceiling + 0.005 ? Theme.wheatInk : Theme.tomato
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
                    FillingBar(fraction: min(checkout / scale, 1), fill: fill.opacity(basis == .checkout ? 0.45 : 0.3))
                }
                FillingBar(fraction: min(cost / scale, 1), fill: fill)
            }
            .clipShape(Capsule())
            .overlay(alignment: .leading) {
                Rectangle().fill(Theme.ink)
                    .frame(width: 2, height: proxy.size.height + 8)
                    .offset(x: width * budget / scale - 1)
            }
        }
        .accessibilityHidden(true)
    }
}
