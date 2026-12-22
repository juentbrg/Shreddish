import ShreddishCore
import SwiftData
import SwiftUI

/// Apple Santé en option (spec 017, FR-1709) : désactivé tant que l'utilisateur ne l'active pas.
struct HealthSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context

    var body: some View {
        let health = model.health
        List {
            Section {
                PageHero(
                    symbol: "heart.fill", tint: Theme.tomato,
                    title: health.isEnabled
                        ? String(localized: "Synchronisation activée")
                        : String(localized: "Synchronisation désactivée"),
                    message: String(localized: """
                        Poids et dépense active lus, apports du journal \
                        écrits. Les échanges restent sur ton iPhone.
                        """)
                )
            }
            Section {
                Toggle("Synchroniser avec Santé", isOn: Binding(
                    get: { health.isEnabled },
                    set: { on in
                        if on {
                            Task { await health.enable(container: context.container, clock: model.clock) }
                        } else {
                            health.disable()
                        }
                    }
                ))
                .disabled(!health.isAvailable)
                .accessibilityIdentifier("healthToggle")
            } footer: {
                ListFooter {
                    Text(health.isAvailable
                        ? String(localized: """
                            Importe tes pesées (balance connectée), lit ta dépense active et enregistre les apports du \
                            journal. Rien ne quitte ton appareil.
                            """)
                        : String(localized: "Apple Santé n'est pas disponible sur cet appareil."))
                }
            }
            if model.hydration.settings.enabled {
                Section {
                    LabeledContent(String(localized: "Eau bue"), value: String(localized: "Lue et écrite"))
                } footer: {
                    ListFooter {
                        Text("""
                            Hydratation activée : l'eau des autres apps et des gourdes connectées compte dans ta journée, \
                            tes saisies sont enregistrées dans Santé.
                            """)
                    }
                }
            }
            if health.isEnabled {
                ThemedSection("Activité mesurée") {
                    LabeledContent(
                        String(localized: "Dépense active"),
                        value: health.averageActiveKcal.map { String(localized: "\(Format.kcal($0)) / jour") } ?? String(localized: "Pas encore de données")
                    )
                }
            }
            if let error = health.lastError {
                Section {
                    Text(error).foregroundStyle(Theme.tomato)
                }
            }
        }
        .themedList()
        .navigationTitle("Apple Santé")
    }
}
