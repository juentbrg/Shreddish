import ShreddishCore
import SwiftUI

/// Cartes partageables au format story 9:16 (spec 017, FR-1718), sans donnée sensible par défaut. Toujours en clair :
/// même rendu quel que soit le mode de l'iPhone.
enum ShareCardSize {
    static let width: CGFloat = 360
    static let height: CGFloat = 640
    /// Échelle de l'aperçu dans la feuille de partage.
    static let preview: CGFloat = 0.62
}

/// Fond de couleur, titre sur deux lignes, contenu centré, signature et dates.
private struct StoryCard<Content: View>: View {
    let title: String
    let subtitle: String
    let palette: MacroPalette
    let dates: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: -4) {
                Text(verbatim: title).foregroundStyle(Theme.ink)
                Text(verbatim: subtitle).foregroundStyle(palette.ink)
            }
            .font(Theme.display(38, .heavy, relativeTo: .largeTitle)).tracking(-1)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            VStack(alignment: .leading, spacing: 16) { content }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: "Shreddish").font(Theme.display(19, .heavy, relativeTo: .headline))
                Spacer()
                Text(verbatim: dates).font(Theme.text(.footnote))
            }
            .foregroundStyle(palette.ink)
        }
        .padding(.horizontal, 24)
        .padding(.top, 30)
        .padding(.bottom, 24)
        .frame(width: ShareCardSize.width, height: ShareCardSize.height)
        .background(palette.soft)
        .dynamicTypeSize(.large)
    }
}

/// Montant ou quantité en gros, libellé dessous.
private struct StoryFigure: View {
    let value: String
    let label: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: value).font(Theme.display(32, .heavy, relativeTo: .title)).tracking(-0.8).foregroundStyle(Theme.ink)
            Text(verbatim: label).font(Theme.text(.subheadline, .semibold)).foregroundStyle(color)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
}

extension Goal {
    /// Suite de « Ma semaine » ou « 30 jours » : « sèche » en prise de masse était faux.
    fileprivate var storyLine: String {
        switch self {
        case .cut: String(localized: "de sèche")
        case .bulk: String(localized: "de prise de masse")
        case .recomp: String(localized: "de recomposition")
        }
    }
}

// MARK: Semaine

/// « Ma semaine », à poster telle quelle : menu, macros ou budget.
struct WeekShareCard: View {
    let plan: WeeklyPlan
    /// Ticket de la semaine, tous les repas (spec 019, FR-1904), en euros France (converti à l'affichage, spec 024).
    let summary: ShoppingSummary
    /// Budget de la période (spec 021, FR-2101), devise locale.
    let budget: Double
    var goal: Goal = .cut
    var style: Style = .menu

    /// Déclinaisons proposées au partage, chacune centrée sur une métrique.
    enum Style: CaseIterable, Identifiable {
        case menu, macros, budget
        var id: Self { self }
    }

    var body: some View {
        switch style {
        case .menu: menu
        case .macros: macros
        case .budget: budgetCard
        }
    }

    private var days: [DayPlan] { plan.sortedDays }
    private var mealCount: Int { plan.days.reduce(0) { $0 + $1.meals.count } }
    private var dates: String { Format.shortRange(plan) }

    private var menu: some View {
        StoryCard(title: String(localized: "Ma semaine"), subtitle: goal.storyLine, palette: Theme.leaf, dates: dates) {
            Text(verbatim: figures).font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.leaf.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
            VStack(spacing: 0) {
                ForEach(days) { day in
                    if day.id != days.first?.id { Rectangle().fill(Theme.line).frame(height: 1) }
                    dayRow(day)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .background { RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.card).marketShadow() }
        }
    }

    private var figures: String {
        var parts = [String(localized: "\(mealCount) repas")]
        if let targets = plan.targets {
            parts += [Format.kcal(Double(targets.targetKcal)), String(localized: "\(targets.proteinG) g de protéines")]
        }
        return parts.joined(separator: " · ")
    }

    /// Jour et son plat principal (déjeuner, sinon dîner).
    private func dayRow(_ day: DayPlan) -> some View {
        let meals = day.sortedMeals
        let main = meals.first { $0.type == .lunch } ?? meals.first { $0.type == .dinner } ?? meals.first
        return HStack(spacing: 12) {
            Text(verbatim: Format.weekdayShort(day.day).prefix(3).capitalized)
                .font(Theme.display(16, .heavy, relativeTo: .headline)).foregroundStyle(Theme.leaf.ink)
                .frame(width: 38, alignment: .leading)
            FoodImage(main?.arts(1).first ?? "plat", size: 34)
            Text(verbatim: main?.name ?? "—").font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.ink)
                .lineLimit(2).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 47)
    }

    private var macros: some View {
        let count = max(Double(days.count), 1)
        let sum = days.map(\.plannedTotals).sum()
        let target = Double(plan.targets?.targetKcal ?? 0)
        let onTarget = days.filter { target > 0 && abs($0.plannedTotals.kcal / target - 1) <= Totals.offTargetThreshold }.count
        let grams = [sum.proteinG / count, sum.carbsG / count, sum.fatG / count]
        return StoryCard(
            title: Format.kcal(sum.kcal / count), subtitle: String(localized: "par jour"), palette: Theme.budget, dates: dates
        ) {
            MacroDonut(energy: [grams[0] * 4, grams[1] * 4, grams[2] * 9]).frame(maxWidth: .infinity)
            HStack {
                macro("Protéines", grams[0], Theme.protein)
                Spacer()
                macro("Glucides", grams[1], Theme.carbs)
                Spacer()
                macro("Lipides", grams[2], Theme.fat)
            }
            .padding(.top, 14)
            if target > 0 {
                Text("\(onTarget) jours sur \(days.count) dans la cible").font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.ink)
            }
        }
    }

    private func macro(_ title: LocalizedStringKey, _ grams: Double, _ palette: MacroPalette) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Theme.text(.footnote, .bold)).foregroundStyle(palette.ink)
            Text(verbatim: Format.grams(grams)).font(Theme.display(27, .heavy, relativeTo: .title)).foregroundStyle(Theme.ink)
        }
    }

    private var budgetCard: some View {
        let level = Prices.shared.level
        let total = level.local(summary.checkoutEur)
        return StoryCard(
            title: Format.money(total, whole: true), subtitle: String(localized: "pour \(mealCount) repas"), palette: Theme.action, dates: dates
        ) {
            VStack(spacing: 0) {
                line("Repas de la semaine", art: "pates", level.local(summary.weekCostEur))
                DashedLine()
                line("En réserve", art: "bocal", level.local(min(summary.keptEur, summary.checkoutEur)))
                DashedLine()
                HStack {
                    Text("Total estimé").font(Theme.display(19, .bold, relativeTo: .headline))
                    Spacer()
                    Text(verbatim: Format.money(total)).font(Theme.display(28, .heavy, relativeTo: .title))
                }
                .foregroundStyle(Theme.ink)
                .padding(.vertical, 12)
            }
            .receiptPaper()
            HStack(alignment: .top) {
                StoryFigure(value: Format.money(total / Double(max(mealCount, 1))), label: String(localized: "par repas"), color: Theme.action.ink)
                Spacer()
                StoryFigure(value: Format.money(total / Double(max(days.count, 1))), label: String(localized: "par jour"), color: Theme.action.ink)
            }
            if budget > 0, total <= budget {
                Tag(String(localized: "Dans le budget de \(Format.money(budget, whole: true))"), icon: "check", palette: Theme.leaf)
            }
        }
    }

    private func line(_ title: LocalizedStringKey, art: String, _ amount: Double) -> some View {
        HStack(spacing: 12) {
            FoodImage(art, size: 34)
            Text(title).font(Theme.text(.subheadline, .semibold))
            Spacer(minLength: 4)
            Text(verbatim: Format.money(amount)).font(Theme.display(18, .heavy, relativeTo: .headline))
        }
        .foregroundStyle(Theme.ink)
        .frame(minHeight: 50)
    }
}

/// Assiette en anneau : part de chaque macro dans l'énergie, balance au centre.
private struct MacroDonut: View {
    let energy: [Double]

    var body: some View {
        let sum = max(energy.reduce(0, +), 1), colors = [Theme.protein.bar, Theme.carbs.bar, Theme.fat.bar]
        ZStack {
            Circle().fill(Theme.card).floatingShadow()
            ForEach(0..<3, id: \.self) { index in
                let start = energy[..<index].reduce(0, +) / sum, end = start + energy[index] / sum
                Circle().trim(from: start + 0.004, to: max(end - 0.004, start + 0.004))
                    .stroke(colors[index], style: StrokeStyle(lineWidth: 38)).rotationEffect(.degrees(-90)).padding(37)
            }
            FoodImage("balance", size: 82)
        }
        .frame(width: 262, height: 262)
    }
}

// MARK: Progrès

/// Photo de progrès et son jour, choisis par l'utilisateur.
struct ShareShot {
    let image: UIImage
    let day: LocalDay
}

/// Progrès des 30 derniers jours, photos avant / après seulement si l'utilisateur les ajoute.
/// Sans donnée sensible par défaut (FR-1718) : courbe sans kilos ; chiffres seulement si l'utilisateur le choisit.
struct ProgressShareCard: View {
    let report: MonthlyReport
    var goal: Goal?
    let today: LocalDay
    var before: ShareShot?
    var after: ShareShot?
    var showNumbers = false

    var body: some View {
        StoryCard(
            title: String(localized: "30 jours"), subtitle: (goal ?? .cut).storyLine, palette: Theme.leaf,
            dates: Format.shortRange(today.adding(days: -29), today)
        ) {
            if let before, let after {
                HStack(spacing: 10) {
                    photo(before, tilt: -1.5)
                    photo(after, tilt: 1.5)
                }
                curve(height: 66)
            } else {
                curve(height: showNumbers ? 150 : 220)
                if showNumbers { numbers } else if report.curve.count >= 2 {
                    Text("Courbe de poids, 30 jours").font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.leaf.ink)
                }
            }
        }
    }

    private var numbers: some View {
        HStack(spacing: 12) {
            if let change = report.weightChange {
                number("\(Format.signed(change, digits: 1)) kg", "sur la balance")
            }
            if let waist = report.waistChange {
                number("\(Format.signed(waist, digits: 1)) cm", "de tour de taille")
            }
        }
    }

    private func number(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(verbatim: value).font(Theme.display(28, .heavy, relativeTo: .title)).tracking(-0.7).foregroundStyle(Theme.ink)
            Text(label).font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .marketCard(padding: 16)
    }

    /// Courbe du poids sur 30 jours, sans axe ni valeur.
    @ViewBuilder private func curve(height: CGFloat) -> some View {
        if report.curve.count >= 2 {
            GeometryReader { proxy in
                let points = report.curve.map { CGPoint(x: $0.x * proxy.size.width, y: (1 - $0.y) * proxy.size.height) }
                Path { path in path.addLines(points) }
                    .stroke(Theme.leaf.bar, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
                if let last = points.last {
                    Circle().fill(Theme.card).frame(width: 18, height: 18)
                        .overlay { Circle().stroke(Theme.accent, lineWidth: 6) }
                        .position(last)
                }
            }
            .frame(height: height)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .marketCard()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Courbe de poids sur 30 jours")
        }
    }

    private func photo(_ shot: ShareShot, tilt: Double) -> some View {
        Color.clear
            .overlay { Image(uiImage: shot.image).resizable().scaledToFill() }
            .frame(height: 250)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(alignment: .topLeading) { Tag(Format.shortDate(shot.day), palette: Theme.leaf).padding(10) }
            .rotationEffect(.degrees(tilt))
    }
}

// MARK: Ticket

/// Ticket de courses réel contre estimé, coût par repas : l'argument budget (FR-1718).
struct ReceiptShareCard: View {
    let comparison: ReceiptComparison
    /// Repas du planning ; `portions` : personnes du foyer en portions.
    let meals: Int
    let portions: Double
    let dates: String

    var body: some View {
        StoryCard(title: String(localized: "Mes courses"), subtitle: String(localized: "de la semaine"), palette: Theme.budget, dates: dates) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Estimé par l'app").foregroundStyle(Theme.muted)
                    Spacer()
                    Text(verbatim: Format.money(comparison.estimatedEUR)).fontWeight(.bold).foregroundStyle(Theme.ink)
                }
                .font(Theme.text(.subheadline))
                DashedLine().padding(.vertical, 14)
                Text("Payé en caisse").font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
                Text(verbatim: Format.money(comparison.paidEUR)).font(Theme.display(54, .heavy, relativeTo: .largeTitle)).tracking(-1.6)
                    .foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                Text(verbatim: comparison.verdict).font(Theme.text(.body, .bold))
                    .foregroundStyle(comparison.difference <= 0 ? Theme.leaf.ink : Theme.tomatoInk)
                    .padding(.top, 6)
                if comparison.budgetEUR > 0 {
                    Text(comparison.withinBudget
                        ? String(localized: "Dans le budget de \(Format.money(comparison.budgetEUR)).")
                        : String(localized: "Budget prévu : \(Format.money(comparison.budgetEUR))."))
                        .font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                        .padding(.top, 2)
                }
            }
            .receiptPaper()
            if meals > 0 {
                HStack(spacing: 14) {
                    FoodImage("panier", size: 76)
                    StoryFigure(
                        value: Format.money(comparison.paidEUR / (Double(meals) * max(portions, 1))),
                        label: String(localized: "par repas, \(meals) repas planifiés"), color: Theme.budget.ink
                    )
                }
                .padding(.top, 8)
            }
        }
    }
}

// MARK: Feuilles

extension View {
    /// Aperçu réduit d'une carte, en clair.
    fileprivate func storyPreview() -> some View {
        clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
            .environment(\.colorScheme, .light)
            .scaleEffect(ShareCardSize.preview)
            .frame(width: ShareCardSize.width * ShareCardSize.preview, height: ShareCardSize.height * ShareCardSize.preview)
            .floatingShadow()
            .accessibilityElement(children: .combine)
    }

    @MainActor fileprivate func storyImage() -> Image? {
        let renderer = ImageRenderer(content: environment(\.colorScheme, .light).environment(\.displayScale, 3))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

private struct ShareCardButton: View {
    let title: String
    let image: Image?

    var body: some View {
        if let image {
            ShareLink(item: image, preview: SharePreview(title, image: image)) { IconText("Partager", icon: "share") }
                .buttonStyle(.market)
                .accessibilityIdentifier("shareCard")
        }
    }
}

/// Aperçu d'une carte et partage de son image.
struct ShareCardSheet<Card: View>: View {
    let title: String
    let card: Card

    var body: some View {
        MarketSheet(verbatim: title) {
            card.storyPreview().frame(maxWidth: .infinity).padding(.vertical, 8)
        } footer: {
            ShareCardButton(title: title, image: card.storyImage())
        }
    }
}

/// Partage de la semaine : déclinaisons à faire défiler (menu, macros, budget), partage de celle affichée.
struct WeekShareSheet: View {
    let plan: WeeklyPlan
    let summary: ShoppingSummary
    let budget: Double
    let goal: Goal
    @State private var style: WeekShareCard.Style? = .menu

    var body: some View {
        MarketSheet("Ma semaine") {
            ScrollView(.horizontal) {
                HStack(spacing: 14) {
                    ForEach(WeekShareCard.Style.allCases) { style in
                        card(style).storyPreview()
                            .scrollTransition(.interactive, axis: .horizontal) { view, phase in
                                view.scaleEffect(phase.isIdentity ? 1 : 0.88)
                            }
                    }
                }
                .scrollTargetLayout()
                .padding(.vertical, 8)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $style, anchor: .center)
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .modifier(CenteredMargins(width: ShareCardSize.width * ShareCardSize.preview))
            .sensoryFeedback(.selection, trigger: style)
            HStack(spacing: 8) {
                ForEach(WeekShareCard.Style.allCases) { item in
                    Capsule().fill(item == style ? Theme.accent : Theme.muted.opacity(0.4)).frame(width: item == style ? 24 : 8, height: 8)
                }
            }
            .frame(maxWidth: .infinity)
            .animation(.snappy, value: style)
            .accessibilityHidden(true)
        } footer: {
            ShareCardButton(title: String(localized: "Ma semaine"), image: card(style ?? .menu).storyImage())
        }
    }

    private func card(_ style: WeekShareCard.Style) -> WeekShareCard {
        WeekShareCard(plan: plan, summary: summary, budget: budget, goal: goal, style: style)
    }
}

/// Marges d'un carrousel : première et dernière carte centrées, quelle que soit la largeur.
private struct CenteredMargins: ViewModifier {
    let width: CGFloat
    @State private var available: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, max(0, (available - width) / 2), for: .scrollContent)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
    }
}
