import ShreddishCore
import SwiftData
import SwiftUI

/// Poids actuel, évolution sur 3 semaines, petite courbe et accès à la pesée (design « Écrans clairs »).
struct WeightSummaryCard: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \WeightEntry.dayKey) private var entries: [WeightEntry]
    let profile: Profile
    let weighIn: () -> Void

    var body: some View {
        let today = model.today
        let recent = entries.filter { $0.day >= today.adding(days: -21) }
        let current = entries.last?.weightKg ?? profile.weightKg
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Poids").font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                Text("\(Format.number(current)) kg").font(Theme.display(26, .heavy, relativeTo: .title2))
                if let first = recent.first, recent.count > 1 {
                    let delta = current - first.weightKg
                    Text("\(Format.signed(delta, digits: 1)) kg en \(Self.span(first.day, today))")
                        .font(Theme.text(.caption, .bold))
                        .foregroundStyle(delta <= 0 ? Theme.success : Theme.tomatoInk)
                } else if entries.last?.day != today {
                    Text("Pas de pesée aujourd'hui").font(Theme.text(.caption)).foregroundStyle(Theme.muted)
                }
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
            Sparkline(values: recent.map(\.weightKg))
                .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 52)
            Button("Peser", action: weighIn)
                .buttonStyle(CompactButtonStyle())
                .lineLimit(1)
                .fixedSize()
                .accessibilityIdentifier("weighIn")
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 14)
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private static func span(_ from: LocalDay, _ to: LocalDay) -> String {
        let days = to.key == from.key ? 0 : max(1, to.days(since: from))
        return days >= 7 ? String(localized: "\(days / 7) sem.") : String(localized: "\(days) j")
    }
}

/// Courbe simple, sans axes ; rien sous 2 points.
struct Sparkline: View {
    let values: [Double]

    var body: some View {
        GeometryReader { proxy in
            if values.count > 1, let low = values.min(), let high = values.max() {
                let range = max(high - low, 0.5)
                let points = values.enumerated().map { index, value in
                    CGPoint(
                        x: proxy.size.width * CGFloat(index) / CGFloat(values.count - 1),
                        y: 4 + (proxy.size.height - 8) * CGFloat((high - value) / range)
                    )
                }
                let color = values.last! <= values.first! ? Theme.success : Theme.tomato
                Path { path in path.addLines(points) }
                    .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                Circle().fill(color).frame(width: 8, height: 8).position(points.last!)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Carte de l'objectif : kcal par jour et macros (même style que la carte du jour).
struct TargetsHeroCard: View {
    let goal: Goal
    let targets: NutritionTargets
    /// Ajustement de l'objectif (−20 % en sèche) ; `nil` : pas de badge.
    var adjustment: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("\(goal.label) · cible par jour")
                        .font(Theme.text(.footnote, .medium))
                        .foregroundStyle(Theme.muted)
                    Spacer()
                    if let adjustment, abs(adjustment) > 0.001 {
                        Text(Format.percent(adjustment, signed: true))
                            .font(Theme.text(.caption, .bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Theme.line, in: Capsule())
                    }
                }
                Text(Format.kcal(Double(targets.targetKcal)))
                    .font(Theme.display(38, .heavy, relativeTo: .largeTitle))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("targetKcal")
            }
            MacroSplitBar(
                proteinG: Double(targets.proteinG), carbsG: Double(targets.carbsG), fatG: Double(targets.fatG)
            )
            MacroTileRow {
                MacroTile(title: "Protéines", value: Double(targets.proteinG), target: nil, palette: Theme.protein)
                MacroTile(title: "Glucides", value: Double(targets.carbsG), target: nil, palette: Theme.carbs)
                MacroTile(title: "Lipides", value: Double(targets.fatG), target: nil, palette: Theme.fat)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }
}

/// D'où vient la cible, ligne par ligne comme un ticket : base, activité, sport, pesées, dépense, objectif, cible.
struct CalculationLadder: View {
    let breakdown: CalculationBreakdown
    let targets: NutritionTargets
    let profile: Profile

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("D'où vient ta cible")
                .font(Theme.text(.subheadline, .bold))
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 6)
            // Lignes arrondies dont la somme tombe juste sur chaque total affiché (QA 2026-12-14).
            let ladder = breakdown.ladder(targetKcal: targets.targetKcal, floorApplied: targets.floorApplied)
            row(Text("Métabolisme de base"), detail: "Mifflin-St Jeor", value: Format.number(Double(ladder.bmr), digits: 0))
            if let daily = breakdown.dailyActivityFactor {
                row(Text("Activité au quotidien"), detail: "× \(Format.number(daily, digits: 2))", value: Self.signed(ladder.activity))
                row(Text("Sport"), detail: String(localized: "moyenne par jour"), value: Self.signed(ladder.exercise ?? 0))
            } else {
                row(
                    Text("Activité"), detail: "× \(Format.number(breakdown.activityFactor, digits: 3))",
                    value: Self.signed(ladder.activity)
                )
            }
            if let calibration = ladder.calibration {
                row(Text("Ajusté par tes pesées"), detail: nil, value: Self.signed(calibration))
            }
            row(Text("Dépense estimée"), detail: nil, value: Format.number(Double(ladder.tdee), digits: 0), strong: true)
            row(
                Text(profile.goal.label), detail: Format.percent(breakdown.calorieAdjustment, signed: true),
                value: Self.signed(ladder.goal)
            )
            if let floor = ladder.floor {
                row(Text("Plancher de sécurité"), detail: nil, value: Self.signed(floor))
            }
            HStack {
                Text("Ta cible").font(Theme.text(.subheadline, .bold))
                Spacer()
                Text(Format.kcal(Double(targets.targetKcal)))
                    .font(Theme.display(20, .heavy, relativeTo: .title3))
                    .monospacedDigit()
            }
            .foregroundStyle(Theme.paper)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.ink, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityElement(children: .combine)
            .padding(.top, 10)
            let protein = Format.number(breakdown.proteinPerKg), fat = Format.number(breakdown.fatPerKg)
            Text("Protéines \(protein) g/kg · lipides \(fat) g/kg · glucides le reste")
                .font(Theme.text(.caption))
                .foregroundStyle(Theme.muted)
                .padding(.top, 10)
        }
        .foregroundStyle(Theme.ink)
        .card(padding: 16, radius: 22)
    }

    private func row(_ title: Text, detail: String?, value: String, strong: Bool = false) -> some View {
        let title = title.font(Theme.text(.subheadline, strong ? .bold : .regular))
        let detail = detail.map { Text($0).font(Theme.text(.caption)).foregroundStyle(Theme.muted) }
        let value = Text(value)
            .font(Theme.text(.subheadline, strong ? .bold : .medium))
            .monospacedDigit()
            .foregroundStyle(strong ? Theme.ink : Theme.muted)
        return VStack(spacing: 0) {
            // Une ligne si tout tient ; sinon le détail passe sous le titre (très grande taille), jamais un mot coupé.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    title.fixedSize()
                    detail?.fixedSize()
                    Spacer(minLength: 8)
                    value.fixedSize()
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        title
                        detail
                    }
                    Spacer(minLength: 0)
                    value.fixedSize()
                }
            }
            .padding(.vertical, 9)
            .accessibilityElement(children: .combine)
            Rectangle().fill(Theme.line).frame(height: 1)
        }
    }

    private static func signed(_ value: Int) -> String {
        Format.signed(Double(value))
    }
}

/// Sources des formules utilisées par le calcul (règle App Store 1.4.1, spec 032 S-13). Ne citer que ce que fait
/// `NutritionCalculator` : Mifflin-St Jeor, MET nets, protéines par défaut ; `HydrationGoal` (spec 034) : eau ; le
/// reste est un choix de l'app.
struct CalculationSources: View {
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 12) {
                source(
                    "Métabolisme de base : équation de Mifflin-St Jeor.",
                    citation: "Mifflin MD, St Jeor ST et al. Am J Clin Nutr 1990;51(2):241-247.",
                    url: "https://doi.org/10.1093/ajcn/51.2.241"
                )
                source("Facteurs d'activité : multiplicateurs usuels du métabolisme de base, retenus par convention.")
                source(
                    "Sport : dépense nette (MET − 1) × poids × durée, d'après le Compendium des activités physiques.",
                    citation: "Ainsworth BE et al. Med Sci Sports Exerc 2011;43(8):1575-1581.",
                    url: "https://doi.org/10.1249/MSS.0b013e31821ece12"
                )
                source(
                    "Protéines : 1,8 à 2 g/kg par défaut, dans la fourchette conseillée aux sportifs (1,4 à 2 g/kg).",
                    citation: "Jäger R et al. ISSN position stand: protein and exercise. J Int Soc Sports Nutr 2017;14:20.",
                    url: "https://doi.org/10.1186/s12970-017-0177-8"
                )
                source("Lipides, plancher calorique et écart selon l'objectif : choix de l'app, pas une norme publiée.")
                source(
                    """
                    Eau : 30 ml/kg par jour dont 80 % en boissons, soit 24 ml/kg à boire, entre 1,6 et 3,2 L. \
                    Bonus d'activité : choix de l'app.
                    """,
                    citation: "EFSA NDA Panel. Dietary Reference Values for water. EFSA Journal 2010;8(3):1459.",
                    url: "https://doi.org/10.2903/j.efsa.2010.1459"
                )
                source(
                    "Valeurs des aliments : table Ciqual 2025 de l'ANSES.",
                    citation: "ciqual.anses.fr",
                    url: "https://ciqual.anses.fr"
                )
            }
            .padding(.top, 10)
        } label: {
            Text("Sources").font(Theme.text(.subheadline, .bold)).foregroundStyle(Theme.ink)
        }
        .tint(Theme.ink)
        .accessibilityIdentifier("calculationSources")
        .card(padding: 16, radius: 22)
    }

    private func source(_ text: LocalizedStringKey, citation: String? = nil, url: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(text)
                .font(Theme.text(.footnote))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let citation, let url, let link = URL(string: url) {
                Link(destination: link) {
                    Text(verbatim: citation)
                        .font(Theme.text(.caption))
                        .multilineTextAlignment(.leading)
                }
                .foregroundStyle(Theme.accent)
            }
        }
    }
}
