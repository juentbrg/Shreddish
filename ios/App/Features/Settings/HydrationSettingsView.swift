import ShreddishCore
import SwiftData
import SwiftUI

/// Hydratation en option (spec 034, FR-3401) : désactivée par défaut ; rappels, plage éveillée, verre, objectif.
struct HydrationSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context

    var body: some View {
        @Bindable var hydration = model.hydration
        let settings = hydration.settings
        let autoGoal = hydration.goalMl(in: context, manual: false)
        List {
            Section {
                PageHero(
                    symbol: "drop.fill", tint: Theme.fat.bar,
                    title: settings.enabled ? String(localized: "Hydratation activée") : String(localized: "Hydratation désactivée"),
                    message: String(localized: """
                        Un objectif d'eau pour la journée, un plan heure par heure et un rappel quand il est temps de boire.
                        """)
                )
            }
            Section {
                Toggle("Suivre mon hydratation", isOn: $hydration.settings.enabled)
                    .accessibilityIdentifier("hydrationToggle")
            } footer: {
                ListFooter {
                    Text("Désactivée, les rappels pour boire sont retirés ; tes saisies restent dans le journal.")
                }
            }
            if settings.enabled {
                ThemedSection("Objectif du jour") {
                    Toggle("Objectif manuel", isOn: Binding(
                        get: { hydration.settings.manualGoalMl != nil },
                        set: { hydration.settings.manualGoalMl = $0 ? autoGoal : nil }
                    ))
                    .accessibilityIdentifier("hydrationManualGoal")
                    if let manual = settings.manualGoalMl {
                        Stepper(value: Binding(
                            get: { manual },
                            set: { hydration.settings.manualGoalMl = HydrationGoal.roundToStep($0) }
                        ), in: HydrationSettings.manualRange, step: 250) {
                            LabeledContent(String(localized: "Objectif"), value: Format.ml(manual))
                        }
                    } else {
                        LabeledContent(String(localized: "Objectif automatique"), value: Format.ml(autoGoal))
                            .accessibilityIdentifier("hydrationAutoGoal")
                    }
                }
                Section {
                    EmptyView()
                } footer: {
                    ListFooter {
                        Text("""
                            Automatique : 24 ml par kg de ton poids le plus récent (boissons, hors eau des aliments), plus ton \
                            sport moyen du jour ou ta dépense active Santé au-dessus de la moyenne. Entre 1,6 et 3,2 L. \
                            Sources dans Profil.
                            """)
                    }
                }
                ThemedSection("Verre ou gourde") {
                    Picker("Contenance", selection: $hydration.settings.glassMl) {
                        ForEach(HydrationSettings.glassOptions, id: \.self) { ml in
                            Text(Format.ml(ml)).tag(ml)
                        }
                    }
                    .accessibilityIdentifier("hydrationGlass")
                }
                Section {
                    Picker("Rappels", selection: $hydration.settings.mode) {
                        Text("Intelligents").tag(HydrationReminderMode.smart)
                        Text("Intervalle fixe").tag(HydrationReminderMode.interval)
                    }
                    .accessibilityIdentifier("hydrationMode")
                    if settings.mode == .interval {
                        Picker("Toutes les", selection: $hydration.settings.intervalMinutes) {
                            ForEach(HydrationSettings.intervalOptions, id: \.self) { minutes in
                                Text(Self.duration(minutes)).tag(minutes)
                            }
                        }
                    }
                    time("Réveil", minutes: $hydration.settings.wakeStartMinutes)
                    time("Coucher", minutes: $hydration.settings.wakeEndMinutes)
                } header: {
                    ListHeader { Text("Rappels pour boire") }
                } footer: {
                    ListFooter {
                        Text(settings.mode == .smart
                            ? """
                                Seulement quand tu as au moins un verre de retard sur ton plan. Aucun rappel une fois \
                                l'objectif atteint, dans la dernière heure avant le coucher, ni à 20 min d'un rappel de repas.
                                """
                            : """
                                À intervalle régulier pendant la journée, même si tu as déjà bu. Aucun rappel une fois \
                                l'objectif atteint, dans la dernière heure avant le coucher, ni à 20 min d'un rappel de repas.
                                """)
                    }
                }
                Section {
                    LabeledContent(String(localized: "Apple Santé"), value: model.health.isEnabled
                        ? String(localized: "Eau lue et écrite") : String(localized: "Désactivé"))
                } footer: {
                    ListFooter {
                        Text("""
                            Santé activé : l'eau d'une gourde connectée ou d'une autre app compte dans ta journée, et tes \
                            saisies y sont enregistrées. Une gourde qui synchronise app fermée n'annule pas un rappel déjà posé.
                            """)
                    }
                }
            }
        }
        .themedList()
        .navigationTitle("Hydratation")
        .task { await model.notifications.requestAuthorizationIfNeeded() }
    }

    static func duration(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    private func time(_ title: LocalizedStringKey, minutes: Binding<Int>) -> some View {
        DatePicker(title, selection: Binding(
            get: {
                Calendar.current.date(
                    bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: .now
                ) ?? .now
            },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        ), displayedComponents: .hourAndMinute)
    }
}
