import ShreddishCore
import SwiftUI

/// Cartes partageables au format story 9:16 (spec 017, FR-1718), sans donnée sensible par défaut.
enum ShareCardSize {
    static let width: CGFloat = 360
    static let height: CGFloat = 640

    /// Échelle de l'aperçu : 0,8, réduite pour laisser `reserved` (points de page, bouton) dans une feuille basse (iPad).
    static func previewScale(in available: CGFloat, reserved: CGFloat) -> CGFloat {
        available > 0 ? min(0.8, max(0.4, (available - reserved) / height)) : 0.8
    }
}

/// Couleurs fixes des cartes story (même rendu en mode clair ou sombre).
enum StoryPalette {
    static let night = Color(uiColor: UIColor(hex: 0x14201A))
    static let paper = Color(uiColor: UIColor(hex: 0xFFF8F0))
    static let tomato = Color(uiColor: UIColor(hex: 0xEE6A3C))
    static let wheat = Color(uiColor: UIColor(hex: 0xF3C76A))
    static let sage = Color(uiColor: UIColor(hex: 0x8ED1A8))
    static let sky = Color(uiColor: UIColor(hex: 0x8DB8E8))
    static let glass = Color.white.opacity(0.08)

    /// Nuit vert sapin, halo `glow` en haut, halo vert en bas.
    static func background(glow: Color = tomato) -> some View {
        ZStack {
            night
            RadialGradient(colors: [glow.opacity(0.55), .clear], center: .topTrailing, startRadius: 10, endRadius: 320)
            RadialGradient(colors: [sage.opacity(0.28), .clear], center: .bottomLeading, startRadius: 10, endRadius: 360)
        }
    }
}

/// « Ma semaine » : carte story 9:16 à poster telle quelle (spec 017, FR-1718). Fond sombre aux couleurs de
/// l'app, gros titre, chiffres clés, plats des 7 jours, courses face au budget. Couleurs fixes : même rendu
/// en mode clair ou sombre.
struct WeekShareCard: View {
    let plan: WeeklyPlan
    /// Coût de la semaine, tous les repas (spec 019, FR-1904), en euros France (converti à l'affichage, spec 024).
    let cost: Double
    /// Budget de la période (spec 021, FR-2101), devise locale.
    let budget: Double
    var goal: Goal = .cut
    var style: Style = .menu

    /// Déclinaisons proposées au partage, chacune centrée sur une métrique.
    enum Style: CaseIterable, Identifiable {
        case menu, macros, budget
        var id: Self { self }
    }

    private typealias Palette = StoryPalette

    var body: some View {
        let days = plan.sortedDays
        let meals = days.flatMap(\.meals)
        let targets = plan.targets
        VStack(alignment: .leading, spacing: 14) {
            header(days)
            VStack(alignment: .leading, spacing: 0) {
                Text("Ma semaine")
                    .font(Theme.display(40, .heavy, relativeTo: .largeTitle))
                    .foregroundStyle(Palette.paper)
                Text(goalLine)
                    .font(Theme.display(40, .heavy, relativeTo: .largeTitle))
                    .foregroundStyle(LinearGradient(colors: [Palette.wheat, Palette.tomato], startPoint: .leading, endPoint: .trailing))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            switch style {
            case .menu:
                HStack(spacing: 8) {
                    stat("\(meals.count)", String(localized: "repas"))
                    if let targets {
                        stat(Format.number(Double(targets.targetKcal), digits: 0), String(localized: "kcal / jour"))
                        stat("\(targets.proteinG) g", String(localized: "protéines / jour"))
                    }
                }
                VStack(spacing: 5) {
                    ForEach(days) { day in dayRow(day) }
                }
                Spacer(minLength: 0)
                VStack(spacing: 8) {
                    footer
                    signature
                }
            case .macros:
                macrosContent(days, targets: targets)
                Spacer(minLength: 0)
                signature
            case .budget:
                budgetContent(days, meals: meals)
                Spacer(minLength: 0)
                signature
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 22)
        .frame(width: ShareCardSize.width, height: ShareCardSize.height, alignment: .topLeading)
        .background(background)
    }

    private var goalLine: String {
        switch goal {
        case .cut: String(localized: "de sèche")
        case .bulk: String(localized: "de prise de masse")
        case .recomp: String(localized: "de recomposition")
        }
    }

    private func header(_ days: [DayPlan]) -> some View {
        HStack {
            HStack(spacing: 6) {
                Image(systemName: "fork.knife")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.night)
                    .frame(width: 22, height: 22)
                    .background(Palette.tomato, in: Circle())
                Text("SHREDDISH")
                    .font(Theme.text(.caption, .heavy))
                    .tracking(2)
                    .foregroundStyle(Palette.paper)
            }
            Spacer()
            if let first = days.first?.day, let last = days.last?.day {
                Text("\(Format.weekdayShort(first)) \(first.day) → \(Format.weekdayShort(last)) \(last.day)".uppercased())
                    .font(Theme.text(.caption2, .bold))
                    .tracking(1)
                    .foregroundStyle(Palette.paper.opacity(0.7))
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(Theme.display(24, .heavy, relativeTo: .title2))
                .foregroundStyle(Palette.paper)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(Theme.text(.caption2, .semibold))
                .foregroundStyle(Palette.paper.opacity(0.65))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.glass, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// Jour : pastille (jour, date) et plats principaux (déjeuner, dîner), collations à part.
    private func dayRow(_ day: DayPlan) -> some View {
        let mains = day.sortedMeals.filter { $0.type == .lunch || $0.type == .dinner }
        let names = (mains.isEmpty ? day.sortedMeals : mains).map(\.name)
        return HStack(spacing: 10) {
            VStack(spacing: 0) {
                Text(Format.weekdayShort(day.day).prefix(3).uppercased())
                    .font(Theme.text(.caption2, .heavy))
                    .foregroundStyle(Palette.tomato)
                Text("\(day.day.day)")
                    .font(Theme.display(15, .heavy, relativeTo: .headline))
                    .foregroundStyle(Palette.paper)
            }
            .frame(width: 36, height: 36)
            .background(Palette.glass, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(names.first ?? "")
                    .font(Theme.text(.footnote, .bold))
                    .foregroundStyle(Palette.paper)
                if names.count > 1 {
                    Text(names.dropFirst().joined(separator: " · "))
                        .font(Theme.text(.caption2))
                        .foregroundStyle(Palette.paper.opacity(0.65))
                }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    private var footer: some View {
        let local = Prices.shared.level.local(cost)
        let inBudget = budget > 0 && local <= budget
        return HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Format.cost(cost))
                    .font(Theme.display(22, .heavy, relativeTo: .title2))
                    .foregroundStyle(Palette.paper)
                Text("de courses pour la semaine")
                    .font(Theme.text(.caption2, .semibold))
                    .foregroundStyle(Palette.paper.opacity(0.65))
            }
            Spacer()
            if inBudget {
                Label("Dans le budget", systemImage: "checkmark")
                    .font(Theme.text(.caption, .bold))
                    .foregroundStyle(Palette.night)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Palette.sage, in: Capsule())
            }
        }
        .padding(14)
        .background(Palette.glass, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var signature: some View {
        Text("Planifié avec Shreddish")
            .font(Theme.text(.caption2, .semibold))
            .foregroundStyle(Palette.paper.opacity(0.5))
            .frame(maxWidth: .infinity, alignment: .center)
    }

    private var background: some View {
        Palette.background(glow: style == .macros ? Palette.sky : style == .budget ? Palette.wheat : Palette.tomato)
    }

    // MARK: Macros

    private func macrosContent(_ days: [DayPlan], targets: NutritionTargets?) -> some View {
        let count = max(Double(days.count), 1)
        let average = days.map(\.plannedTotals).sum()
        let kcal = average.kcal / count
        let protein = average.proteinG / count
        let carbs = average.carbsG / count
        let fat = average.fatG / count
        let energy = max(protein * 4 + carbs * 4 + fat * 9, 1)
        let target = Double(targets?.targetKcal ?? 0)
        let onTarget = days.filter { target > 0 && abs($0.plannedTotals.kcal / target - 1) <= Totals.offTargetThreshold }.count
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Format.number(kcal, digits: 0))
                    .font(Theme.display(64, .heavy, relativeTo: .largeTitle))
                    .foregroundStyle(Palette.paper)
                Text("kcal par jour en moyenne")
                    .font(Theme.text(.footnote, .semibold))
                    .foregroundStyle(Palette.paper.opacity(0.65))
            }
            GeometryReader { proxy in
                HStack(spacing: 3) {
                    Capsule().fill(Palette.tomato).frame(width: (proxy.size.width - 6) * protein * 4 / energy)
                    Capsule().fill(Palette.wheat).frame(width: (proxy.size.width - 6) * carbs * 4 / energy)
                    Capsule().fill(Palette.sky).frame(width: (proxy.size.width - 6) * fat * 9 / energy)
                }
            }
            .frame(height: 10)
            HStack(spacing: 8) {
                macroStat(Format.grams(protein), String(localized: "protéines"), Palette.tomato)
                macroStat(Format.grams(carbs), String(localized: "glucides"), Palette.wheat)
                macroStat(Format.grams(fat), String(localized: "lipides"), Palette.sky)
            }
            dayBars(days.map { $0.plannedTotals.kcal }, reference: target, labels: days.map(\.day), color: Palette.sky)
            if target > 0 {
                pill(String(localized: "\(onTarget) jours sur \(days.count) dans la cible"), color: Palette.sage)
            }
        }
    }

    private func macroStat(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(value).font(Theme.display(22, .heavy, relativeTo: .title2)).foregroundStyle(Palette.paper)
            Text(label).font(Theme.text(.caption2, .semibold)).foregroundStyle(Palette.paper.opacity(0.65))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.glass, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: Budget

    private func budgetContent(_ days: [DayPlan], meals: [Meal]) -> some View {
        let level = Prices.shared.level
        let total = level.local(cost)
        let perMeal = meals.isEmpty ? 0 : total / Double(meals.count)
        let perDay = days.isEmpty ? 0 : total / Double(days.count)
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text(Format.money(total, whole: total >= 100))
                    .font(Theme.display(64, .heavy, relativeTo: .largeTitle))
                    .foregroundStyle(Palette.paper)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text("de courses pour \(meals.count) repas")
                    .font(Theme.text(.footnote, .semibold))
                    .foregroundStyle(Palette.paper.opacity(0.65))
            }
            HStack(spacing: 8) {
                stat(Format.money(perMeal), String(localized: "par repas"))
                stat(Format.money(perDay), String(localized: "par jour"))
            }
            dayBars(days.map { level.local($0.plannedCostEUR) }, reference: 0, labels: days.map(\.day), color: Palette.wheat)
            if budget > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    GeometryReader { proxy in
                        let ceiling = max(budget, total) * 1.05
                        ZStack(alignment: .leading) {
                            Capsule().fill(Palette.glass)
                            Capsule().fill(total <= budget ? Palette.sage : Palette.tomato)
                                .frame(width: proxy.size.width * total / ceiling)
                            Rectangle().fill(Palette.paper).frame(width: 2, height: 18)
                                .offset(x: proxy.size.width * budget / ceiling - 1)
                        }
                    }
                    .frame(height: 10)
                    HStack {
                        Text("Budget \(Format.money(budget, whole: true))")
                            .font(Theme.text(.caption, .semibold))
                            .foregroundStyle(Palette.paper.opacity(0.7))
                        Spacer()
                        if total <= budget { pill(String(localized: "Dans le budget"), color: Palette.sage) }
                    }
                }
            }
        }
    }

    // MARK: Commun

    /// Une barre par jour, ligne de référence (cible) si fournie.
    private func dayBars(_ values: [Double], reference: Double, labels: [LocalDay], color: Color) -> some View {
        let top = max((values + [reference]).max() ?? 1, 1) * 1.1
        return HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                VStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(color.opacity(0.9))
                        .frame(height: max(6, 96 * value / top))
                    Text(Format.weekdayShort(labels[index]).prefix(1).uppercased())
                        .font(Theme.text(.caption2, .heavy))
                        .foregroundStyle(Palette.paper.opacity(0.6))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 118, alignment: .bottom)
        .overlay(alignment: .bottom) {
            if reference > 0 {
                Rectangle()
                    .fill(Palette.paper.opacity(0.5))
                    .frame(height: 1)
                    .offset(y: -(20 + 96 * reference / top))
            }
        }
        .padding(12)
        .background(Palette.glass, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func pill(_ text: String, color: Color) -> some View {
        Label(text, systemImage: "checkmark")
            .font(Theme.text(.caption, .bold))
            .foregroundStyle(Palette.night)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(color, in: Capsule())
    }
}

/// Progrès des 30 derniers jours, photos avant / après seulement si l'utilisateur les ajoute.
/// Sans donnée sensible par défaut (FR-1718) : courbe sans kilos ; chiffres seulement si l'utilisateur le choisit.
struct ProgressShareCard: View {
    let report: MonthlyReport
    var goal: Goal?
    var before: UIImage?
    var after: UIImage?
    var showNumbers = false

    /// Titre selon l'objectif : « sèche » en prise de masse était faux.
    private var title: LocalizedStringKey {
        switch goal {
        case .bulk: "30 jours de prise de masse"
        case .recomp: "30 jours de recomposition"
        case .cut, nil: "30 jours de sèche"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(Theme.display(30, .heavy, relativeTo: .largeTitle))
                .foregroundStyle(Theme.onAccent)
            if let before, let after {
                HStack(spacing: 8) {
                    photo(before, label: "Avant")
                    photo(after, label: "Maintenant")
                }
            }
            if report.curve.count >= 2 { curve }
            VStack(alignment: .leading, spacing: 10) {
                if showNumbers, let change = report.weightChange {
                    stat("\(Format.signed(change, digits: 1)) kg", "sur la balance")
                }
                if showNumbers, let waist = report.waistChange {
                    stat("\(Format.signed(waist, digits: 1)) cm", "de tour de taille")
                }
                if let adherence = report.adherence {
                    stat("\(Int((adherence * 100).rounded())) %", "des repas suivis")
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            Spacer(minLength: 0)
            ShareWatermark()
        }
        .padding(22)
        .frame(width: ShareCardSize.width, height: ShareCardSize.height, alignment: .topLeading)
        .background(Theme.accent)
    }

    /// Courbe du poids sur 30 jours, sans axe ni valeur.
    private var curve: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Courbe de poids · 30 jours")
                .font(Theme.text(.caption, .bold))
                .foregroundStyle(Theme.muted)
            GeometryReader { proxy in
                let points = report.curve.map {
                    CGPoint(x: $0.x * proxy.size.width, y: (1 - $0.y) * proxy.size.height)
                }
                Path { path in
                    guard let first = points.first else { return }
                    path.move(to: first)
                    for point in points.dropFirst() { path.addLine(to: point) }
                }
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                if let last = points.last {
                    Circle().fill(Theme.accent).frame(width: 10, height: 10).position(last)
                }
            }
            .frame(height: 110)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Courbe de poids sur 30 jours")
    }

    private func stat(_ value: String, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(value).font(Theme.display(28, .heavy, relativeTo: .title)).foregroundStyle(Theme.ink)
            Text(LocalizedStringKey(label)).font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
        }
    }

    private func photo(_ image: UIImage, label: String) -> some View {
        VStack(spacing: 4) {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: 150, height: 200)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            Text(LocalizedStringKey(label)).font(Theme.text(.caption, .bold)).foregroundStyle(Theme.onAccent)
        }
    }
}

/// Ticket de courses réel contre estimé, coût par repas : l'argument budget d'une sèche (FR-1718).
struct ReceiptShareCard: View {
    let comparison: ReceiptComparison
    /// Repas du planning ; `portions` : personnes du foyer en portions.
    let meals: Int
    let portions: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Mes courses de sèche")
                .font(Theme.display(30, .heavy, relativeTo: .largeTitle))
                .foregroundStyle(Theme.onAccent)
            VStack(alignment: .leading, spacing: 12) {
                row("Estimé par l'app", Format.money(comparison.estimatedEUR), muted: true)
                row("Payé en caisse", Format.money(comparison.paidEUR), muted: false)
                Divider().overlay(Theme.line)
                Text(ReceiptSection.verdict(comparison))
                    .font(Theme.text(.headline, .bold))
                    .foregroundStyle(comparison.difference <= 0 ? Theme.accent : Theme.tomatoInk)
                if comparison.budgetEUR > 0 {
                    Text(comparison.withinBudget
                        ? String(localized: "Dans le budget de \(Format.money(comparison.budgetEUR)).")
                        : String(localized: "Budget prévu : \(Format.money(comparison.budgetEUR))."))
                        .font(Theme.text(.subheadline))
                        .foregroundStyle(Theme.muted)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            if meals > 0 {
                let perMeal = comparison.paidEUR / (Double(meals) * max(portions, 1))
                VStack(alignment: .leading, spacing: 2) {
                    Text(Format.money(perMeal))
                        .font(Theme.display(56, .heavy, relativeTo: .largeTitle))
                        .foregroundStyle(Theme.onAccent)
                    Text("par repas, \(meals) repas planifiés")
                        .font(Theme.text(.subheadline, .semibold))
                        .foregroundStyle(Theme.onAccent.opacity(0.9))
                }
            }
            Spacer(minLength: 0)
            ShareWatermark()
        }
        .padding(22)
        .frame(width: ShareCardSize.width, height: ShareCardSize.height, alignment: .topLeading)
        .background(Theme.accent)
    }

    private func row(_ label: LocalizedStringKey, _ value: String, muted: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
            Spacer()
            Text(value)
                .font(Theme.display(muted ? 22 : 28, .heavy, relativeTo: .title))
                .foregroundStyle(muted ? Theme.muted : Theme.ink)
        }
    }
}

private struct ShareWatermark: View {
    var body: some View {
        Text("Shreddish")
            .font(Theme.display(16, .bold, relativeTo: .headline))
            .foregroundStyle(Theme.onAccent.opacity(0.8))
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// Aperçu d'une carte et partage de son image.
struct ShareCardSheet<Card: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var scale
    let title: String
    let card: Card
    @State private var available: CGFloat = 0

    var body: some View {
        NavigationStack {
            let preview = ShareCardSize.previewScale(in: available, reserved: 100)
            VStack(spacing: 16) {
                card
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .scaleEffect(preview)
                    .frame(width: ShareCardSize.width * preview, height: ShareCardSize.height * preview)
                if let image = rendered {
                    ShareLink(item: image, preview: SharePreview(title, image: image)) {
                        Label("Partager", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PillButtonStyle())
                    .padding(.horizontal, 20)
                    .accessibilityIdentifier("shareCard")
                }
            }
            .frame(minHeight: 0, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { available = $0 }
            .paperBackground()
            .sheetTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCancelButton(title: "Fermer") { dismiss() } }
            }
        }
    }

    @MainActor private var rendered: Image? {
        let renderer = ImageRenderer(content: card.environment(\.colorScheme, .light))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}

/// Partage de la semaine : déclinaisons à faire défiler (menu, macros, budget), partage de celle affichée.
struct WeekShareSheet: View {
    @Environment(\.dismiss) private var dismiss
    let plan: WeeklyPlan
    let cost: Double
    let budget: Double
    let goal: Goal
    @State private var style: WeekShareCard.Style = .menu
    @State private var available: CGFloat = 0

    var body: some View {
        NavigationStack {
            let preview = ShareCardSize.previewScale(in: available, reserved: 130)
            VStack(spacing: 14) {
                TabView(selection: $style) {
                    ForEach(WeekShareCard.Style.allCases) { style in
                        card(style)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .scaleEffect(preview)
                            .frame(width: ShareCardSize.width * preview, height: ShareCardSize.height * preview)
                            .tag(style)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: ShareCardSize.height * preview + 8)
                HStack(spacing: 8) {
                    ForEach(WeekShareCard.Style.allCases) { item in
                        Capsule()
                            .fill(item == style ? Theme.accent : Theme.line)
                            .frame(width: item == style ? 22 : 8, height: 8)
                    }
                }
                .animation(.snappy, value: style)
                .accessibilityHidden(true)
                if let image = rendered {
                    ShareLink(item: image, preview: SharePreview(String(localized: "Ma semaine"), image: image)) {
                        Label("Partager", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(PillButtonStyle())
                    .padding(.horizontal, 20)
                    .accessibilityIdentifier("shareCard")
                }
            }
            .frame(minHeight: 0, maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { available = $0 }
            .paperBackground()
            .sheetTitle("Ma semaine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCancelButton(title: "Fermer") { dismiss() } }
            }
        }
    }

    private func card(_ style: WeekShareCard.Style) -> WeekShareCard {
        WeekShareCard(plan: plan, cost: cost, budget: budget, goal: goal, style: style)
    }

    @MainActor private var rendered: Image? {
        let renderer = ImageRenderer(content: card(style).environment(\.colorScheme, .light))
        renderer.scale = 3
        return renderer.uiImage.map { Image(uiImage: $0) }
    }
}
