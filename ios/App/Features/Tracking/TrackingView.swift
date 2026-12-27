import ShreddishCore
import SwiftData
import SwiftUI

/// Onglet Suivi (2026-12-27, FR-018g) : poids, diète (cible, son calcul, macros, calibration), bilan de la semaine, corps
/// (30 derniers jours, mensurations, photos). Fiche et réglages : onglet Profil.
struct TrackingView: View {
    @Environment(AppModel.self) private var model
    @Query private var profiles: [Profile]
    @Query private var plans: [WeeklyPlan]
    @Query(sort: \WeightEntry.dayKey) private var weights: [WeightEntry]
    @Query private var measurements: [BodyMeasurement]
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let profile = profiles.first, let targets = profile.targets(clock: model.clock) {
                    content(profile: profile, targets: targets)
                } else {
                    ContentUnavailableView {
                        EmptyLabel(title: "Profil incomplet", systemImage: "person.crop.circle.badge.exclamationmark")
                    }
                }
            }
            .paperBackground(columns: true)
            .navigationTitle("Suivi")
            // « Peser » et rappel de pesée : champ du poids prêt à la saisie.
            .navigationDestination(for: WeighInRoute.self) { _ in WeightView(focusEntry: true) }
            .onAppear(perform: openDeepLink)
            .onChange(of: model.deepLink) { openDeepLink() }
        }
    }

    /// Rappel de pesée touché : saisie de la pesée.
    private func openDeepLink() {
        guard model.deepLink == .weighIn else { return }
        model.deepLink = nil
        path = NavigationPath([WeighInRoute()])
    }

    private func content(profile: Profile, targets: NutritionTargets) -> some View {
        ScrollView {
            // Grande fenêtre : poids et diète à gauche, bilans à droite.
            SideColumns(spacing: 14) {
                WeightSummaryCard(profile: profile) { path.append(WeighInRoute()) }
                RowGroup {
                    IconRow("Courbe et historique des pesées", detail: "", symbol: "chart.xyaxis.line", tint: Theme.success,
                        id: "weightHistory") { WeightView() }
                }
                SectionTitle(title: "Diète").padding(.top, 8)
                diet(profile: profile, targets: targets)
                if let week = reviewedWeek {
                    SectionTitle(title: "Bilan de la semaine", trailing: Format.shortRange(week)).padding(.top, 8)
                        .sideColumn(.trailing)
                    WeekReviewCard(plan: week)
                        .sideColumn(.trailing)
                }
                SectionTitle(title: "Corps", trailing: "30 derniers jours").padding(.top, 8)
                    .sideColumn(.trailing)
                BodyCard(report: .make(today: model.today, weights: weights, measurements: measurements, plans: plans))
                    .sideColumn(.trailing)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
    }

    /// Semaine d'aujourd'hui, sinon la dernière commencée ; aucune avant le premier planning.
    private var reviewedWeek: WeeklyPlan? {
        let active = plans.filter(\.isCurrent).sorted { $0.startDay < $1.startDay }
        let weeks = PlanStore.browsableWeeks(active: active, history: plans.filter { !$0.isCurrent })
        return PlanStore.week(of: model.today, in: weeks).flatMap { $0.startDay <= model.today ? $0 : nil }
    }

    @ViewBuilder private func diet(profile: Profile, targets: NutritionTargets) -> some View {
        TargetsHeroCard(goal: profile.goal, targets: targets, adjustment: targets.breakdown.calorieAdjustment)
        if let message = model.calibrationMessage {
            Label(message, systemImage: "scalemass.fill")
                .font(Theme.text(.subheadline))
                .foregroundStyle(Theme.success)
                .card()
                .accessibilityIdentifier("calibrationMessage")
        }
        ForEach(targets.warnings, id: \.self) { warning in
            Label(warning.message, systemImage: "exclamationmark.triangle.fill")
                .font(Theme.text(.subheadline))
                .foregroundStyle(Theme.tomatoInk)
                .card()
        }
        RowGroup {
            IconRow("D'où vient ta cible", detail: "Mifflin-St Jeor", symbol: "function", tint: Theme.ink, id: "targetDetail") {
                TargetDetailView()
            }
            RowDivider()
            IconRow(
                "Ajuster les macros",
                detail: String(localized: "P \(targets.proteinG) g · G \(targets.carbsG) g · L \(targets.fatG) g"),
                symbol: "chart.pie.fill", tint: Theme.protein.ink, id: "macroSettings"
            ) { MacroSettingsView() }
            RowDivider()
            IconRow(
                "Calibration",
                detail: profile.isAutoCalibrationOn ? String(localized: "Auto, par les pesées") : String(localized: "Manuelle"),
                symbol: "scope", tint: Theme.fat.ink, id: "calibration"
            ) { CalibrationView() }
        }
        if profile.dailyActivity == nil {
            NavigationLink {
                ProfileEditView()
            } label: {
                Label(
                    String(localized: "Précise ton activité (séances, intensité, pas) pour une dépense plus juste."),
                    systemImage: "figure.strengthtraining.traditional"
                )
                .font(Theme.text(.subheadline))
                .foregroundStyle(Theme.ink)
                .card()
            }
            .buttonStyle(.plain)
        }
        TargetNotices(profile: profile)
    }
}

/// Rappels montrés à chaque consultation des cibles (spec 017, FR-1714) : grossesse non détectable, avis médical.
private struct TargetNotices: View {
    let profile: Profile

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if profile.sex == .female {
                Label(
                    String(localized: "Enceinte ou allaitante : ces cibles ne s'appliquent pas, demande l'avis de ton médecin."),
                    systemImage: "heart.text.square"
                )
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("pregnancyNotice")
            }
            Text("Estimations, pas un avis médical.").foregroundStyle(Theme.muted)
        }
        .font(Theme.text(.footnote))
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Détail du calcul de la cible et ses sources (FR-002 à FR-005, spec 032 S-13).
struct TargetDetailView: View {
    @Environment(AppModel.self) private var model
    @Query private var profiles: [Profile]

    var body: some View {
        ScrollView {
            if let profile = profiles.first, let targets = profile.targets(clock: model.clock) {
                VStack(alignment: .leading, spacing: 14) {
                    CalculationLadder(breakdown: targets.breakdown, targets: targets, profile: profile)
                    CalculationSources()
                    TargetNotices(profile: profile)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
                .readableWidth()
            }
        }
        .paperBackground()
        .navigationTitle("Ta cible")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Repas mangés et moyenne face à la cible, vers le bilan complet (FR-018b).
private struct WeekReviewCard: View {
    @Environment(AppModel.self) private var model
    let plan: WeeklyPlan

    var body: some View {
        let summary = Totals.weeklySummary(days: plan.sortedDays.map(\.log), clock: model.clock)
        NavigationLink {
            WeeklySummaryView(plan: plan)
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 10) {
                    if let rate = summary.adherenceRate {
                        line("Repas suivis", value: Format.percent(rate), detail: "\(summary.eatenCount)/\(summary.plannedCount)")
                        ProgressBar(value: rate, fill: Theme.success, height: 8)
                        if let targets = plan.targets {
                            line(
                                "Moyenne par jour", value: Format.kcal(summary.averageActual.kcal),
                                detail: "/ \(Format.kcal(Double(targets.targetKcal)))"
                            )
                            ProgressBar(
                                value: summary.averageActual.kcal / Double(max(targets.targetKcal, 1)),
                                fill: summary.averageActual.kcal > Double(targets.targetKcal) * 1.1 ? Theme.tomato : Theme.ink, height: 8
                            )
                        }
                    } else {
                        Text("Aucun jour terminé. Le jour compte à partir de 21 h.")
                            .font(Theme.text(.subheadline))
                            .foregroundStyle(Theme.ink)
                            .multilineTextAlignment(.leading)
                    }
                }
                Image(systemName: "chevron.right")
                    .font(Theme.text(.footnote, .semibold))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            .card(padding: 16, radius: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("weekReview")
    }

    private func line(_ title: LocalizedStringKey, value: String, detail: String) -> some View {
        StatLine(title: title) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: value).font(Theme.text(.headline, .bold)).foregroundStyle(Theme.ink)
                Text(verbatim: detail).font(Theme.text(.caption)).foregroundStyle(Theme.muted)
            }
        }
    }
}

/// Bilan des 30 derniers jours, puis mensurations, photos et partage (spec 017, FR-1708).
private struct BodyCard: View {
    let report: MonthlyReport

    var body: some View {
        RowGroup {
            VStack(spacing: 12) {
                stat("Poids", report.weightChange.map { "\(Format.signed($0, digits: 1)) kg" } ?? String(localized: "\(report.weighIns) pesées"))
                if let waist = report.waistChange { stat("Tour de taille", "\(Format.signed(waist, digits: 1)) cm") }
                if let adherence = report.adherence {
                    stat("Repas suivis", "\(Format.percent(adherence)) (\(report.mealsEaten)/\(report.mealsPlanned))")
                }
            }
            .padding(16)
            Rectangle().fill(Theme.line).frame(height: 1)
            IconRow("Mes progrès", detail: String(localized: "Pesées, photos, mesures"), symbol: "camera.fill", tint: Theme.wheatInk,
                id: "bodyProgress") { BodyProgressView() }
        }
    }

    private func stat(_ title: LocalizedStringKey, _ value: String) -> some View {
        StatLine(title: title) {
            Text(verbatim: value).font(Theme.text(.subheadline, .bold)).foregroundStyle(Theme.ink)
        }
    }
}

/// Libellé à gauche, valeur à droite ; valeur dessous si la ligne ne tient pas (très grande taille).
private struct StatLine<Value: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let value: () -> Value

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                label.fixedSize()
                Spacer(minLength: 0)
                value().fixedSize()
            }
            VStack(alignment: .leading, spacing: 2) {
                label
                value()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private var label: some View {
        Text(title).font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
    }
}
