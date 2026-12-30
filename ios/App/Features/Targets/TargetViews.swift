import ShreddishCore
import SwiftData
import SwiftUI

/// « Ta cible » dans le Suivi : kcal par jour, macros, accès au calcul, aux macros et à la calibration, messages.
struct TargetSection: View {
    @Environment(AppModel.self) private var model
    let profile: Profile
    let targets: NutritionTargets

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Ta cible") { Tag(goal, palette: Theme.budget) }
            messages
            card
            TargetNotices(profile: profile)
        }
    }

    private var goal: String {
        let adjustment = targets.breakdown.calorieAdjustment
        return abs(adjustment) > 0.001 ? "\(profile.goal.label), \(Format.percent(adjustment, signed: true))" : profile.goal.label
    }

    @ViewBuilder private var messages: some View {
        if let message = model.calibrationMessage {
            NoticeCard(palette: Theme.leaf, icon: "check", message: message).accessibilityIdentifier("calibrationMessage")
        }
        TargetWarnings(targets: targets)
        if profile.dailyActivity == nil {
            NavigationLink { ProfileEditView() } label: {
                MarketRow(
                    title: Text("Précise ton activité"), detail: String(localized: "Séances, intensité, pas : une dépense plus juste")
                ) { FoodImage("avocat", size: 44) } trailing: { RowChevron() }
                    .marketCard(padding: 12)
            }
            .buttonStyle(PressableStyle())
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            TargetFigure(targets: targets)
            VStack(spacing: 0) {
                let spent = Format.kcal(targets.breakdown.tdee)
                link("D'où vient ta cible", detail: String(localized: "\(spent) dépensées par jour"), icon: "target", id: "targetDetail") {
                    TargetDetailView()
                }
                Rectangle().fill(Theme.line).frame(height: 1)
                link("Ajuster les macros", detail: isPersonal
                    ? String(localized: "Avec tes réglages") : String(localized: "Calculées pour ton objectif"), icon: "pie", id: "macroSettings") {
                    MacroSettingsView()
                }
                Rectangle().fill(Theme.line).frame(height: 1)
                link("Calibration", detail: profile.isAutoCalibrationOn
                    ? String(localized: "Auto, par les pesées") : String(localized: "Manuelle"), icon: "gear", id: "calibration") {
                    CalibrationView()
                }
            }
            .padding(.top, 8)
            .padding(.bottom, -8)
        }
        .marketCard()
    }

    private var isPersonal: Bool { profile.proteinPerKg != nil || profile.fatPerKg != nil || profile.calorieAdjustment != nil }

    private func link(
        _ title: LocalizedStringKey, detail: String, icon: String, id: String, @ViewBuilder destination: @escaping () -> some View
    ) -> some View {
        NavigationLink(destination: destination) {
            MarketRow(title: Text(title), detail: detail) {
                Ico(icon, size: 20).foregroundStyle(Theme.ink).frame(width: 40, height: 40)
                    .background(Theme.well, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } trailing: { RowChevron() }
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier(id)
    }
}

/// Cible du jour en grand et ses trois macros.
struct TargetFigure: View {
    let targets: NutritionTargets

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 6) { figure; unit }
                VStack(alignment: .leading, spacing: 0) { figure; unit }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("targetKcal")
            MacroTileRow {
                MacroTile(title: "Protéines", value: Double(targets.proteinG), target: nil, palette: Theme.protein)
                MacroTile(title: "Glucides", value: Double(targets.carbsG), target: nil, palette: Theme.carbs)
                MacroTile(title: "Lipides", value: Double(targets.fatG), target: nil, palette: Theme.fat)
            }
        }
    }

    private var figure: some View {
        Text(Format.number(Double(targets.targetKcal), digits: 0))
            .font(Theme.display(44, .heavy, relativeTo: .largeTitle)).tracking(-1.2)
            .monospacedDigit()
            .rollingNumber(Double(targets.targetKcal))
            .foregroundStyle(Theme.ink)
            .fixedSize()
    }

    private var unit: some View {
        Text("kcal par jour").font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
    }
}

/// Rappels montrés à chaque consultation des cibles (spec 017, FR-1714) : grossesse non détectable, avis médical.
struct TargetNotices: View {
    let profile: Profile

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if profile.sex == .female {
                NoticeCard(
                    palette: Theme.neutral, icon: "info",
                    message: String(localized: "Enceinte ou allaitante : ces cibles ne s'appliquent pas, demande l'avis de ton médecin.")
                )
                .accessibilityIdentifier("pregnancyNotice")
            }
            NoteText("Estimations, pas un avis médical.").padding(.horizontal, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Détail du calcul de la cible et ses sources (FR-002 à FR-005, spec 032 S-13).
struct TargetDetailView: View {
    @Environment(AppModel.self) private var model
    @Query private var profiles: [Profile]

    var body: some View {
        SubPage("D'où vient ta cible", spacing: 14) {
            if let profile = profiles.first, let targets = profile.targets(clock: model.clock) {
                CalculationLadder(breakdown: targets.breakdown, targets: targets, profile: profile)
                CalculationSources()
                TargetNotices(profile: profile)
            }
        }
    }
}

/// D'où vient la cible, en cascade : chaque barre part de là où la précédente s'arrête ; rayée si elle retire.
struct CalculationLadder: View {
    @Environment(AppModel.self) private var model
    let breakdown: CalculationBreakdown
    let targets: NutritionTargets
    let profile: Profile
    @State private var isShown = false

    var body: some View {
        // Lignes arrondies dont la somme tombe juste sur chaque total affiché (QA 2026-12-14).
        let ladder = breakdown.ladder(targetKcal: targets.targetKcal, floorApplied: targets.floorApplied)
        let activity = ladder.bmr + ladder.activity, sport = activity + (ladder.exercise ?? 0)
        let top = Double(max(sport, ladder.tdee, targets.targetKcal))
        VStack(alignment: .leading, spacing: 18) {
            row("Métabolisme de base", detail: String(localized: "Taille, poids, âge et sexe (Mifflin-St Jeor)"),
                value: Format.number(Double(ladder.bmr), digits: 0), bar: Bar(0, ladder.bmr, top, Theme.fat.bar))
            if let daily = breakdown.dailyActivityFactor {
                row("Activité au quotidien", detail: dailyDetail(daily), value: Self.signed(ladder.activity),
                    bar: Bar(ladder.bmr, activity, top, Theme.carbs.bar))
                row("Sport", detail: sportDetail, value: Self.signed(ladder.exercise ?? 0), bar: Bar(activity, sport, top, Theme.leaf.bar))
            } else {
                row("Activité", detail: "× \(Format.number(breakdown.activityFactor, digits: 3))", value: Self.signed(ladder.activity),
                    bar: Bar(ladder.bmr, activity, top, Theme.carbs.bar))
            }
            if let calibration = ladder.calibration {
                row("Ajusté par tes pesées", detail: nil, value: Self.signed(calibration),
                    bar: Bar(ladder.tdee - calibration, ladder.tdee, top, Theme.leaf.bar))
            }
            DashedLine()
            row("Dépense estimée", detail: nil, value: Format.number(Double(ladder.tdee), digits: 0), bar: nil)
            row(Text(verbatim: "\(profile.goal.label), \(Format.percent(breakdown.calorieAdjustment, signed: true))"), detail: pace(ladder.goal),
                value: Self.signed(ladder.goal), bar: Bar(ladder.tdee, ladder.tdee + ladder.goal, top, Theme.leaf.bar))
            if let floor = ladder.floor {
                row("Plancher de sécurité", detail: nil, value: Self.signed(floor),
                    bar: Bar(targets.targetKcal - floor, targets.targetKcal, top, Theme.leaf.bar))
            }
            total
            let protein = Format.number(breakdown.proteinPerKg), fat = Format.number(breakdown.fatPerKg)
            NoteText("Protéines \(protein) g/kg, lipides \(fat) g/kg, glucides le reste.")
        }
        .marketCard()
        .onAppear { withAnimation(Motion.isReduced ? nil : .spring(duration: 0.8, bounce: 0.15)) { isShown = true } }
    }

    private struct Bar {
        let from: Int, to: Int, top: Double, color: Color

        init(_ from: Int, _ to: Int, _ top: Double, _ color: Color) {
            self.from = from
            self.to = to
            self.top = max(top, 1)
            self.color = color
        }

        var isRemoved: Bool { to < from }
    }

    private var total: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Ta cible").font(Theme.text(.body, .bold))
            Spacer(minLength: 8)
            Text(Format.number(Double(targets.targetKcal), digits: 0)).font(Theme.display(30, .heavy, relativeTo: .title)).monospacedDigit()
            Text(verbatim: "kcal").font(Theme.text(.footnote))
        }
        .foregroundStyle(Theme.paper)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Theme.ink, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func dailyDetail(_ factor: Double) -> String {
        let multiplier = "× \(Format.number(factor, digits: 2))"
        return profile.dailyActivity.map { "\($0.label), \(multiplier)" } ?? multiplier
    }

    private var sportDetail: String {
        guard let training = profile.training, training.sessionsPerWeek > 0 else { return String(localized: "moyenne par jour") }
        return String(localized: "\(training.sessionsPerWeek) × \(training.minutesPerSession) min par semaine, en moyenne par jour")
    }

    /// Rythme attendu : 7 700 kcal par kilo, rapporté au poids.
    private func pace(_ goal: Int) -> String? {
        guard goal != 0, profile.weightKg > 0 else { return nil }
        let share = "\(Format.number(abs(Double(goal)) * 7 / 7700 / profile.weightKg * 100)) %"
        return goal < 0
            ? String(localized: "Pour perdre environ \(share) du poids par semaine")
            : String(localized: "Pour prendre environ \(share) du poids par semaine")
    }

    private func row(_ title: LocalizedStringKey, detail: String?, value: String, bar: Bar?) -> some View {
        row(Text(title), detail: detail, value: value, bar: bar)
    }

    private func row(_ title: Text, detail: String?, value: String, bar: Bar?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                title.font(Theme.text(.body, .semibold)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Text(verbatim: value).font(Theme.display(bar == nil ? 24 : 20, .bold, relativeTo: .title3)).monospacedDigit().fixedSize()
            }
            if let bar { track(bar) }
            if let detail { NoteText(detail) }
        }
        .foregroundStyle(Theme.ink)
        .accessibilityElement(children: .combine)
    }

    private func track(_ bar: Bar) -> some View {
        GeometryReader { proxy in
            let start = Double(min(bar.from, bar.to)) / bar.top, share = Double(abs(bar.to - bar.from)) / bar.top
            Capsule().fill(Theme.well)
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(bar.isRemoved ? AnyShapeStyle(Theme.radishSoft) : AnyShapeStyle(bar.color))
                .overlay { if bar.isRemoved { Stripes().stroke(Theme.accent, lineWidth: 5) } }
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .frame(width: isShown ? max(proxy.size.width * share, 6) : 0)
                .offset(x: proxy.size.width * start)
        }
        .frame(height: 24)
        .accessibilityHidden(true)
    }

    private static func signed(_ value: Int) -> String { Format.signed(Double(value)) }
}

/// Hachures d'une part retirée.
struct Stripes: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for x in stride(from: rect.minX - rect.height, to: rect.maxX + rect.height, by: 12) {
                path.move(to: CGPoint(x: x, y: rect.maxY))
                path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            }
        }
    }
}

/// Sources des formules utilisées par le calcul (règle App Store 1.4.1, spec 032 S-13). Ne citer que ce que fait
/// `NutritionCalculator` et `EnergyCalibration` : Mifflin-St Jeor, MET nets, protéines par défaut, 7 700 kcal/kg ; `HydrationGoal` (spec 034) : eau ; le
/// reste est un choix de l'app.
struct CalculationSources: View {
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation(Motion.snappy) { expanded.toggle() } } label: {
                MarketRow(title: Text("Sources"), minHeight: 44) {
                    Ico("bookf", size: 20).foregroundStyle(Theme.ink).frame(width: 40, height: 40)
                        .background(Theme.well, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                } trailing: {
                    Ico("down", size: 18).foregroundStyle(Theme.muted).rotationEffect(.degrees(expanded ? 180 : 0))
                }
            }
            .buttonStyle(PressableStyle())
            .accessibilityValue(expanded ? "Ouvert" : "Fermé")
            .accessibilityIdentifier("calculationSources")
            if expanded {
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
                    "Protéines : 1,6 à 2 g/kg par défaut, dans la fourchette conseillée aux sportifs (1,4 à 2 g/kg).",
                    citation: "Jäger R et al. ISSN position stand: protein and exercise. J Int Soc Sports Nutr 2017;14:20.",
                    url: "https://doi.org/10.1186/s12970-017-0177-8"
                )
                source(
                    "Pesées : 1 kg de poids perdu ou pris compte pour 7 700 kcal.",
                    citation: "Wishnofsky M. Caloric equivalents of gained or lost weight. Am J Clin Nutr 1958;6(5):542-546.",
                    url: "https://doi.org/10.1093/ajcn/6.5.542"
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
        }
        .marketCard(padding: 12)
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
