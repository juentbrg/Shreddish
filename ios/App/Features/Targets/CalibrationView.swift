import ShreddishCore
import SwiftData
import SwiftUI

/// État et réglages de la calibration par les pesées (spec 002, FR-106 à FR-109) : balance à fléau entre la formule et la
/// dépense réelle.
struct CalibrationView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query var profiles: [Profile]
    @State private var refresh = 0

    var body: some View {
        SubPage("Calibration", palette: Theme.leaf, spacing: 16) {
            if let profile = profiles.first {
                let outcome = { _ = refresh; return CalibrationService.outcome(profile: profile, context: context, clock: model.clock) }()
                Text("L'app compare ce que tu as mangé et ce que dit la balance, sur 4 semaines.")
                    .font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                status(outcome, profile: profile)
                settings(profile)
                actions(profile, outcome: outcome)
                NoteText("""
                    Sur les 4 dernières semaines, l'app compare ce que tu as mangé (jours entièrement cochés \
                    dans le journal) à l'évolution de ton poids : 1 kg ≈ 7 700 kcal. La dépense réelle en \
                    découle. Chaque semaine, la cible avance de la moitié de l'écart, 150 kcal au plus.
                    """)
                    .padding(.horizontal, 4)
            }
        }
    }

    // MARK: État

    @ViewBuilder private func status(_ outcome: CalibrationOutcome?, profile: Profile) -> some View {
        switch outcome {
        case let .estimate(estimate): estimated(estimate, profile: profile)
        case let .insufficientData(completeDays, weightSpanDays): waiting(completeDays, weightSpanDays, profile: profile)
        case let .implausible(observed):
            VStack(spacing: 8) {
                BeamBalance(tilt: 11)
                heading("Estimation écartée")
                Text("Dépense de \(Format.kcal(observed)), trop loin du calcul : des écarts oubliés ?")
                    .font(Theme.text(.subheadline)).foregroundStyle(Theme.leaf.ink)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
            .softCard(Theme.leaf)
        case nil: NoticeCard(palette: Theme.neutral, icon: "info", message: String(localized: "Profil incomplet."))
        }
    }

    @ViewBuilder private func estimated(_ estimate: EnergyEstimate, profile: Profile) -> some View {
        let formula = CalibrationService.formulaTdee(profile: profile, clock: model.clock)
        let gap = formula.map { (estimate.observedTdee - $0) / $0 } ?? 0
        VStack(spacing: 14) {
            BeamBalance(tilt: max(-11, min(11, -gap * 90)))
            HStack(alignment: .center, spacing: 8) {
                if let formula {
                    side("Formule", formula)
                    Tag(Format.percent(gap, signed: true), palette: MacroPalette(soft: Theme.card, ink: Theme.ink, bar: Theme.ink))
                }
                side("Dépense réelle", estimate.observedTdee).accessibilityIdentifier("observedTdee")
            }
        }
        .softCard(Theme.leaf)
        HStack(spacing: 10) {
            fact(Format.number(estimate.averageIntake, digits: 0), "kcal mangées")
            fact("\(Format.signed(estimate.weeklyChangeKg, digits: 2)) kg", "par semaine")
            fact(String(localized: "\(estimate.completeDays) j"), "complets")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func waiting(_ days: Int, _ span: Int, profile: Profile) -> some View {
        VStack(spacing: 14) {
            BeamBalance(tilt: 0)
            heading("Encore un peu de données")
            HStack(alignment: .top, spacing: 16) {
                progress(days, of: EnergyCalibration.requiredCompleteDays, "jours de journal complets")
                progress(span, of: EnergyCalibration.requiredWeightSpanDays, "jours couverts par les pesées")
            }
        }
        .softCard(Theme.leaf)
        VStack(alignment: .leading, spacing: 6) {
            NoteText("Coche tous tes repas et pèse-toi 2 fois par semaine.")
            if let active = CalibrationService.activityTdee(
                profile: profile, averageActiveKcal: model.health.isEnabled ? model.health.averageActiveKcal : nil, clock: model.clock
            ) {
                NoteText("En attendant, ta dépense active (Apple Santé) ajuste tes cibles : \(Format.kcal(active)) par jour estimés.")
            }
        }
        .padding(.horizontal, 4)
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title).font(Theme.display(21, .bold, relativeTo: .title3)).tracking(-0.4).foregroundStyle(Theme.ink)
            .accessibilityAddTraits(.isHeader)
    }

    private func side(_ title: LocalizedStringKey, _ kcal: Double) -> some View {
        VStack(spacing: 0) {
            Text(title).font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.leaf.ink).multilineTextAlignment(.center)
            Text(Format.number(kcal, digits: 0)).font(Theme.display(27, .heavy, relativeTo: .title2)).tracking(-0.7)
                .foregroundStyle(Theme.ink).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func fact(_ value: String, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 1) {
            Text(verbatim: value).font(Theme.display(21, .heavy, relativeTo: .title3)).foregroundStyle(Theme.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
            NoteText(title)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .marketCard(padding: 12, radius: 24)
        .accessibilityElement(children: .combine)
    }

    private func progress(_ value: Int, of total: Int, _ title: LocalizedStringKey) -> some View {
        VStack(spacing: 8) {
            MarketRing(value: Double(min(value, total)) / Double(total), side: 96, lineWidth: 10, track: Theme.leaf.ink.opacity(0.18)) {
                Text(verbatim: "\(min(value, total))/\(total)").font(Theme.display(21, .heavy)).foregroundStyle(Theme.ink)
            }
            Text(title).font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.leaf.ink)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Réglages

    private func settings(_ profile: Profile) -> some View {
        @Bindable var profile = profile
        return RowCard {
            ToggleRow(title: "Ajuster chaque semaine", detail: "La moitié de l'écart, 150 kcal au plus", isOn: $profile.isAutoCalibrationOn)
                .accessibilityIdentifier("autoCalibration")
            line("Ajustement actuel") {
                Text(verbatim: "\(Format.signed(profile.tdeeAdjustmentKcal ?? 0))\u{00A0}kcal")
                    .font(Theme.display(19, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
            }
            .accessibilityIdentifier("currentAdjustment")
            if let last = profile.lastCalibrationAt {
                line("Dernier ajustement") {
                    Text(last.formatted(.dateTime.day().month().locale(Format.locale))).font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
                }
            }
        }
    }

    private func line(_ title: LocalizedStringKey, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(title).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
            Spacer(minLength: 0)
            value()
        }
        .frame(minHeight: 54)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func actions(_ profile: Profile, outcome: CalibrationOutcome?) -> some View {
        if case let .estimate(estimate) = outcome {
            Button {
                withAnimation(Motion.snappy) {
                    model.calibrationMessage = CalibrationService.apply(observedTdee: estimate.observedTdee, to: profile, clock: model.clock)
                    try? context.save()
                    refresh += 1
                }
            } label: { IconText("Recalibrer maintenant", icon: "refresh") }
                .buttonStyle(.market)
                .sensoryFeedback(.success, trigger: refresh)
        }
        if profile.tdeeAdjustmentKcal != nil {
            Button("Réinitialiser l'ajustement") {
                withAnimation(Motion.snappy) {
                    profile.tdeeAdjustmentKcal = nil
                    // Daté de maintenant : sinon l'ajustement automatique revient au prochain passage dans l'app.
                    profile.lastCalibrationAt = model.clock.now
                    model.calibrationMessage = nil
                    try? context.save()
                    refresh += 1
                }
            }
            .buttonStyle(.market(.danger))
        }
    }
}

/// Balance à fléau : penche vers le côté le plus lourd (positif : à droite).
struct BeamBalance: View {
    let tilt: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle = 0.0

    var body: some View {
        ZStack(alignment: .top) {
            Capsule().fill(Theme.leaf.ink).frame(width: 9, height: 112).padding(.top, 20)
            Capsule().fill(Theme.leaf.ink).frame(width: 92, height: 8).padding(.top, 126)
            ZStack(alignment: .top) {
                Capsule().fill(Theme.leaf.ink).frame(width: 216, height: 9).padding(.top, 16)
                HStack(alignment: .top, spacing: 0) {
                    pan
                    Spacer(minLength: 0)
                    pan
                }
                .frame(width: 280)
                .padding(.top, 20)
            }
            .rotationEffect(.degrees(angle), anchor: UnitPoint(x: 0.5, y: 0.2))
            Circle().fill(Theme.card).frame(width: 25, height: 25).overlay(Circle().strokeBorder(Theme.leaf.ink, lineWidth: 5)).padding(.top, 8)
        }
        .frame(height: 138)
        .frame(maxWidth: .infinity)
        .onAppear { withAnimation(reduceMotion ? nil : .spring(duration: 1.1, bounce: 0.5)) { angle = tilt } }
        .onChange(of: tilt) { withAnimation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.4)) { angle = tilt } }
        .accessibilityHidden(true)
    }

    private var pan: some View {
        VStack(spacing: 0) {
            Chains().stroke(Theme.leaf.ink, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round)).frame(width: 52, height: 60)
            UnevenRoundedRectangle(bottomLeadingRadius: 28, bottomTrailingRadius: 28).fill(Theme.accent).frame(width: 66, height: 26)
        }
        // Les plateaux restent d'aplomb.
        .rotationEffect(.degrees(-angle * 0.7), anchor: .top)
    }

    private struct Chains: Shape {
        func path(in rect: CGRect) -> Path {
            Path {
                $0.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                $0.addLine(to: CGPoint(x: rect.midX, y: rect.minY))
                $0.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            }
        }
    }
}
