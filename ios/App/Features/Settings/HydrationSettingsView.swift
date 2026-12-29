import ShreddishCore
import SwiftData
import SwiftUI

/// Hydratation en option (spec 034, FR-3401) : désactivée par défaut ; objectif, verre, rappels, plage éveillée.
struct HydrationSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context

    private var goal: Int { model.hydration.goalMl(in: context, includeTodayActivity: false) }

    var body: some View {
        @Bindable var hydration = model.hydration
        SubPage("Hydratation", palette: Theme.fat, hero: hydration.settings.enabled ? AnyView(hero) : nil, spacing: 24) {
            if hydration.settings.enabled {
                manualGoal
                glass
                reminders
                health
            } else {
                off
            }
        }
        .toolbar {
            HeaderToggle(title: "Suivre mon hydratation", isOn: $hydration.settings.enabled.animation(Motion.snappy), id: "hydrationToggle")
        }
        .task { await model.notifications.requestAuthorizationIfNeeded() }
    }

    // MARK: Objectif

    private var hero: some View {
        let glasses = Int((Double(goal) / Double(max(model.hydration.settings.glassMl, 1))).rounded(.up))
        return VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: Format.liters(goal)).font(Theme.display(60, .heavy, relativeTo: .largeTitle)).tracking(-2)
                .rollingNumber(Double(goal))
                .accessibilityIdentifier("hydrationAutoGoal")
            Text("soit \(glasses) verres par jour").font(Theme.text(.subheadline, .semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(Theme.ink)
        .marketColumn()
        .padding(.top, 4)
        .padding(.bottom, 62)
        .background { WaterLevel(level: 0.62).background(Theme.fat.soft) }
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 32, bottomTrailingRadius: 32, style: .continuous))
    }

    private var manualGoal: some View {
        let hydration = model.hydration
        return VStack(alignment: .leading, spacing: 10) {
            RowCard {
                ToggleRow(title: "Objectif manuel", detail: "Sinon : 24 ml par kg, plus le sport", isOn: Binding(
                    get: { hydration.settings.manualGoalMl != nil },
                    set: { on in
                        withAnimation(Motion.snappy) {
                            hydration.settings.manualGoalMl = on ? hydration.goalMl(in: context, manual: false) : nil
                        }
                    }
                ))
                .accessibilityIdentifier("hydrationManualGoal")
                if let manual = hydration.settings.manualGoalMl {
                    ControlRow(title: "Objectif") {
                        MarketStepper(label: "Objectif", value: Binding(
                            get: { manual }, set: { hydration.settings.manualGoalMl = HydrationGoal.roundToStep($0) }
                        ), range: HydrationSettings.manualRange, step: 250) { Format.liters($0) }
                    }
                    .accessibilityIdentifier("hydrationManualStepper")
                }
            }
            if hydration.settings.manualGoalMl == nil {
                NoteText("""
                    Automatique : 24 ml par kg de ton poids le plus récent (boissons, hors eau des aliments), plus ton \
                    sport moyen du jour ou ta dépense active Santé au-dessus de la moyenne. Entre 1,6 et 3,2 L. \
                    Sources dans Suivi, « D'où vient ta cible ».
                    """)
                    .padding(.horizontal, 4)
            }
        }
    }

    // MARK: Verre

    private var glass: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Ton verre")
            HStack(spacing: 8) {
                ForEach(HydrationSettings.glassOptions, id: \.self) { ml in
                    let isOn = model.hydration.settings.glassMl == ml
                    Button { withAnimation(Motion.snappy) { model.hydration.settings.glassMl = ml } } label: {
                        VStack(spacing: 8) {
                            Spacer(minLength: 0)
                            GlassGlyph(ml: ml)
                            Text(verbatim: "\(ml)").font(Theme.text(.subheadline, .bold)).foregroundStyle(Theme.ink)
                                .lineLimit(1).minimumScaleFactor(0.6)
                        }
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .frame(height: 124)
                        .background(isOn ? Theme.fat.soft : Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Theme.fat.ink, lineWidth: isOn ? 2.5 : 0) }
                        .marketShadow()
                    }
                    .buttonStyle(SpringPressStyle())
                    .accessibilityLabel(Text(verbatim: Format.ml(ml)))
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                    .accessibilityIdentifier("glass-\(ml)")
                }
            }
            .sensoryFeedback(.impact(flexibility: .soft), trigger: model.hydration.settings.glassMl)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("hydrationGlass")
            NoteText("Contenance en ml.").padding(.horizontal, 4)
        }
    }

    // MARK: Rappels

    private var reminders: some View {
        @Bindable var hydration = model.hydration
        let isSmart = hydration.settings.mode == .smart
        return VStack(alignment: .leading, spacing: 12) {
            SectionHead("Rappels pour boire")
            VStack(alignment: .leading, spacing: 14) {
                SegmentBar(
                    options: [.init(.smart, "Intelligents"), .init(.interval, "Intervalle fixe")], selection: $hydration.settings.mode
                )
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("hydrationMode")
                Text(isSmart
                    ? LocalizedStringKey("Seulement quand tu as au moins un verre de retard sur ton plan.")
                    : LocalizedStringKey("À intervalle régulier pendant la journée, même si tu as déjà bu."))
                    .font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if !isSmart {
                    WrapLayout(spacing: 8) {
                        ForEach(HydrationSettings.intervalOptions, id: \.self) { minutes in
                            ChipButton(verbatim: Self.duration(minutes), isOn: hydration.settings.intervalMinutes == minutes) {
                                withAnimation(Motion.snappy) { hydration.settings.intervalMinutes = minutes }
                            }
                            .accessibilityIdentifier("interval-\(minutes)")
                        }
                    }
                }
                Rectangle().fill(Theme.line).frame(height: 1)
                HStack(spacing: 12) {
                    bound("Réveil", icon: "sun", tint: Theme.carbs.bar, $hydration.settings.wakeStartMinutes)
                    bound("Coucher", icon: "moon", tint: Theme.plum.ink, $hydration.settings.wakeEndMinutes)
                }
            }
            .marketCard()
            NoteText("Rien une fois l'objectif atteint, ni dans la dernière heure avant le coucher, ni à moins de 20 min d'un rappel de repas.")
                .padding(.horizontal, 4)
        }
    }

    private func bound(_ title: LocalizedStringKey, icon: String, tint: Color, _ minutes: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                Ico(icon, size: 19).foregroundStyle(tint)
                Text(title).font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
            }
            Text(verbatim: Format.clock(minutes.wrappedValue)).font(Theme.display(23, .heavy, relativeTo: .title3)).foregroundStyle(Theme.ink)
                .contentTransition(.numericText())
        }
        .accessibilityHidden(true)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            DatePicker(title, selection: TimePill.date(minutes), displayedComponents: .hourAndMinute)
                .labelsHidden().scaleEffect(x: 1.7, y: 1.9).colorMultiply(.clear)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: Santé, arrêt

    private var health: some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink { HealthSettingsView() } label: {
                MarketRow(
                    title: Text("Apple Santé"), detail: model.health.isEnabled ? String(localized: "Eau lue et écrite") : String(localized: "Désactivé")
                ) { ArtTile(glyph: .icon("heart"), palette: Theme.action) } trailing: { RowChevron() }
                    .padding(.horizontal, 18).padding(.vertical, 4)
                    .marketCard(padding: 0)
            }
            .buttonStyle(SpringPressStyle())
            NoteText("""
                Santé activé : l'eau d'une gourde connectée ou d'une autre app compte dans ta journée, et tes \
                saisies y sont enregistrées. Une gourde qui synchronise app fermée n'annule pas un rappel déjà posé.
                """)
                .padding(.horizontal, 4)
        }
    }

    private var off: some View {
        VStack(spacing: 14) {
            FoodImage("eau", size: 210).modifier(Bob())
            Text("Un verre au bon moment").font(Theme.display(32, .heavy, relativeTo: .title)).tracking(-0.8).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Un objectif d'eau pour la journée, un plan heure par heure et un rappel quand il est temps de boire.")
                .font(Theme.text(.body)).foregroundStyle(Theme.muted)
            Button("Suivre mon hydratation") { withAnimation(Motion.snappy) { model.hydration.settings.enabled = true } }
                .buttonStyle(.market)
                .padding(.top, 8)
                .accessibilityIdentifier("enableHydration")
            NoteText("Désactivée, les rappels pour boire sont retirés ; tes saisies restent dans le journal.")
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.top, 20)
    }

    static func duration(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

/// Verre dont la taille suit la contenance.
private struct GlassGlyph: View {
    let ml: Int

    var body: some View {
        let share = min(max(Double(ml) / 750, 0.15), 1).squareRoot(), height = 18 + 56 * share, width = 20 + 20 * share
        UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 7, bottomTrailingRadius: 7, topTrailingRadius: 3, style: .continuous)
            .fill(Theme.wave)
            .overlay(alignment: .top) { Rectangle().fill(Theme.fat.soft).frame(height: 7) }
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 7, bottomTrailingRadius: 7, topTrailingRadius: 3))
            .frame(width: width, height: height)
            .accessibilityHidden(true)
    }
}
