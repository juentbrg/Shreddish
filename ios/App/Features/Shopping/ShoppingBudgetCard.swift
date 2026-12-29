import ShreddishCore
import SwiftUI

/// Ticket de tête des courses : total estimé, face au budget ; détail à dérouler (specs 013, 018, 035).
struct ShoppingBudgetCard: View {
    let summary: ShoppingSummary
    let preferences: Preferences?
    /// Jours du planning : budget au prorata (spec 021, FR-2101).
    var days = 7
    /// Portions du foyer : budget saisi par portion × portions (2026-12-15).
    var portions = 1.0
    /// Courses validées : tampon sur le ticket.
    var isStamped = false
    /// Au-dessus du plafond : repas à remplacer par des moins chers.
    var reduce: (() -> Void)?
    @Environment(AppModel.self) private var model
    @State private var isOpen = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(Motion.snappy) { isOpen.toggle() } } label: { head }
                .buttonStyle(PressableStyle())
                .accessibilityHint(isOpen ? "Replie le détail" : "Déroule le détail")
                .accessibilityIdentifier("openCostDetails")
            if let preferences { budget(preferences) }
            FrancePriceNote().padding(.top, 8)
            if let reduce {
                Button(action: reduce) { IconText("Réduire le coût", icon: "swap") }
                    .buttonStyle(.market(.tinted(Theme.action), small: true))
                    .disabled(model.isBusy)
                    .padding(.top, 12)
                    .accessibilityIdentifier("reduceCostShopping")
            }
            if isOpen { details.transition(.opacity) }
        }
        .foregroundStyle(Theme.ink)
        .receiptPaper()
        .overlay(alignment: .topTrailing) {
            if isStamped { ValidatedStamp().padding(.top, 44).padding(.trailing, 4) }
        }
    }

    private var head: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                caption
                Spacer(minLength: 8)
                Ico("down", size: 20).foregroundStyle(Theme.muted).rotationEffect(.degrees(isOpen ? 180 : 0)).opacity(isStamped ? 0 : 1)
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { cost.fixedSize(); Spacer(minLength: 0); badge.fixedSize() }
                VStack(alignment: .leading, spacing: 6) { cost; badge }
            }
        }
        .contentShape(Rectangle())
    }

    private var cost: some View {
        Text(Format.cost(summary.checkoutEur))
            .font(Theme.display(40, .heavy, relativeTo: .largeTitle))
            .tracking(-1.2)
            .rollingNumber(summary.checkoutEur)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityIdentifier("weekCost")
    }

    private var caption: some View {
        Text("Estimé en caisse").font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
    }

    @ViewBuilder private var badge: some View {
        if let preferences {
            let status = BudgetStatus(
                cost: summary.checkoutEur, preferences: preferences, days: days, portions: portions, stock: summary.keptEur
            )
            Tag(status.text, palette: status.palette)
        }
    }

    /// Repères de la barre : trait du budget, trait du plafond. Foyer de plusieurs portions : total du foyer, nombre de
    /// portions dit (2026-12-15).
    private func budget(_ preferences: Preferences) -> some View {
        let budget = Text(Format.money(preferences.budget(days: days, portions: portions), whole: true)).bold().foregroundStyle(Theme.ink)
        let ceiling = Text(Format.money(preferences.budgetCeiling(days: days, portions: portions), whole: true)).bold()
            .foregroundStyle(Theme.ink)
        let left = portions > 1 ? Text("Budget \(budget) pour \(Format.portion(portions))") : Text("Budget \(budget)")
        return VStack(spacing: 4) {
            BudgetBar(summary: summary, preferences: preferences, days: days, portions: portions)
                .frame(height: 10)
                .padding(.vertical, 7)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { left; Spacer(minLength: 0); Text("Plafond \(ceiling)") }
                VStack(alignment: .leading, spacing: 2) { left; Text("Plafond \(ceiling)") }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(Theme.text(.footnote))
            .foregroundStyle(Theme.muted)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("budgetLegend")
        }
        .padding(.top, 6)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 9) {
            DashedLine().padding(.vertical, 8)
            line("Repas de la semaine", summary.weekCostEur)
            // Barre claire : le stock pour la suite.
            if summary.keptEur >= 0.5 { line("En réserve pour la suite", summary.keptEur).accessibilityIdentifier("budgetLegendStock") }
            if summary.wastedEur >= 0.5 {
                line("Dont restes à finir vite (paquets entamés)", summary.wastedEur).foregroundStyle(Theme.tomatoInk)
            }
            NoteText("Prix moyens en France, paquets entiers. Coche ce que tu as déjà. Appui long sur un article pour le bannir.")
                .padding(.top, 2)
        }
    }

    private func line(_ title: LocalizedStringKey, _ amount: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Text(Format.cost(amount)).bold().monospacedDigit()
        }
        .font(Theme.text(.subheadline))
        .accessibilityElement(children: .combine)
    }
}

/// Tampon « Validé », qui tombe sur le ticket à la validation.
struct ValidatedStamp: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDown = false

    var body: some View {
        Text("Validé")
            .font(Theme.display(30, .heavy, relativeTo: .title))
            .foregroundStyle(Theme.leaf.bar)
            .padding(.horizontal, 15)
            .padding(.vertical, 5)
            .background(Theme.card.opacity(0.85), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Theme.leaf.bar, lineWidth: 4.5))
            .rotationEffect(.degrees(-11))
            .scaleEffect(isDown || reduceMotion ? 1 : 2.4)
            .opacity(isDown || reduceMotion ? 1 : 0)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .onAppear { withAnimation(.spring(duration: 0.45, bounce: 0.35)) { isDown = true } }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Articles cochés et prix de ce qui reste à acheter (specs 018 et 019).
struct ShoppingProgress: Equatable {
    let remaining: Double
    let checked: Int
    let total: Int

    var isFull: Bool { total > 0 && checked == total }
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

    /// Vert, ambre (tolérance, stock) ou rouge (au-delà du plafond).
    var palette: MacroPalette { inBudget ? Theme.leaf : overCeiling ? Theme.action : Theme.budget }
    var ink: Color { palette.ink }
    var soft: Color { palette.soft }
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
                    marker(at: width * ceiling / scale, height: proxy.size.height, color: Theme.carbs.bar)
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
            .frame(width: 3, height: height + 12)
            .clipShape(Capsule())
            .padding(.horizontal, 1)
            .background(Theme.card)
            .offset(x: x - 2)
    }
}
