import ShreddishCore
import SwiftData
import SwiftUI

/// Accord avant le premier envoi à OpenAI (spec 017, FR-1714).
struct AIConsentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("""
                        Pour composer tes menus et rédiger les recettes, Shreddish envoie une partie de tes données à \
                        OpenAI. OpenAI ne les conserve pas au-delà de la réponse et ne s'en sert pas pour entraîner \
                        ses modèles.
                        """)
                }
                ThemedSection("Envoyé") {
                    ForEach(AIConsent.sentData, id: \.self) { Label($0, systemImage: "arrow.up.circle") }
                }
                ThemedSection("Jamais envoyé") {
                    ForEach(AIConsent.neverSent, id: \.self) { Label($0, systemImage: "lock") }
                }
                Section {
                    Button("J'accepte") {
                        AIConsent.grant(at: model.clock.now)
                        dismiss()
                    }
                    .buttonStyle(PillButtonStyle())
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("acceptAIConsent")
                    Button("Pas maintenant", role: .cancel) { dismiss() }
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                } footer: {
                    ListFooter {
                        Text("""
                            Sans accord, l'app fonctionne sauf la génération des menus et des recettes. Retirable dans \
                            Réglages → Confidentialité.
                            """)
                    }
                }
            }
            .themedList()
            .navigationTitle("Tes données et l'IA")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// Confidentialité, conditions, export et retrait du consentement (spec 017, FR-1714).
struct PrivacySettingsView: View {
    @Environment(\.modelContext) private var context
    @State private var consent = AIConsent.isGranted
    @State private var exportURL: URL?

    var body: some View {
        List {
            Section {
                PageHero(
                    symbol: "lock.shield.fill", tint: Theme.success,
                    title: String(localized: "Tes données restent sur ton iPhone"),
                    message: String(localized: """
                        Seules tes cibles et préférences partent à OpenAI, \
                        avec ton accord. Aucun compte, aucun traceur.
                        """)
                )
            }
            Section {
                NavigationLink("Politique de confidentialité") { LegalText(title: "Confidentialité", text: LegalTexts.privacy) }
                NavigationLink("Conditions d'utilisation") { LegalText(title: "Conditions", text: LegalTexts.terms) }
            }
            Section {
                Toggle("Envoi à OpenAI autorisé", isOn: $consent)
                    .onChange(of: consent) { _, on in if on { AIConsent.grant() } else { AIConsent.revoke() } }
                    .accessibilityIdentifier("aiConsentToggle")
            } footer: {
                ListFooter {
                    Text("Désactivé : plus aucun envoi, les menus et recettes déjà créés restent.")
                }
            }
            Section {
                if let exportURL {
                    ShareLink("Partager l'export", item: exportURL)
                } else {
                    Button("Exporter mes données", systemImage: "square.and.arrow.up") {
                        exportURL = try? DataExportFile.write(from: context)
                    }
                    .accessibilityIdentifier("exportData")
                }
            } footer: {
                ListFooter {
                    Text("""
                        Fichier JSON lisible : profil, préférences, plannings (repas, ingrédients, macros), journal, \
                        pesées, mensurations, recettes, foyer. Les photos restent sur ton iPhone.
                        """)
                }
            }
        }
        .themedList()
        .navigationTitle("Confidentialité")
    }
}

struct LegalText: View {
    let title: String
    let text: String

    var body: some View {
        ScrollView {
            Text(text)
                .font(Theme.text(.body))
                .foregroundStyle(Theme.ink)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .paperBackground()
        .navigationTitle(LocalizedStringKey(title))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Export RGPD : écrit le JSON de `DataExport` (ShreddishCore) dans un fichier partageable.
enum DataExportFile {
    @MainActor
    static func write(from context: ModelContext) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "shreddish-export.json")
        try DataExport.data(in: context, prices: Prices.shared.level).write(to: url)
        return url
    }
}

/// Textes juridiques. À faire relire par un juriste avant publication.
enum LegalTexts {
    static let privacy = String(localized: """
    Shreddish garde tes données sur ton iPhone. Aucun compte, aucune publicité, aucun traceur.

    Données envoyées à OpenAI, seulement après ton accord : tes cibles nutritionnelles, ton objectif, tes préférences \
    alimentaires et les ingrédients des repas à rédiger. Jamais ton âge, ton poids, ta taille, ton journal, tes photos \
    ni tes données de santé. OpenAI (États-Unis) agit comme sous-traitant : transfert encadré par les clauses \
    contractuelles types de la Commission européenne ; requêtes jamais utilisées pour entraîner ses modèles, gardées \
    30 jours au plus pour la détection des abus, puis effacées.

    Code-barres : seul le code scanné est envoyé à Open Food Facts pour retrouver le produit.

    Apple Santé : désactivé par défaut. Une fois activé, les échanges restent entre Shreddish et Santé, sur ton iPhone.

    Tes droits (RGPD) : exporter tes données (Réglages → Confidentialité), les supprimer (Réglages → Supprimer toutes \
    mes données), retirer ton accord à l'envoi à OpenAI à tout moment.
    """)

    static let terms = String(localized: """
    Shreddish aide à planifier des repas selon des cibles calculées par des formules reconnues (Mifflin-St Jeor). \
    Ce n'est ni un dispositif médical ni un avis médical.

    Ne l'utilise pas si tu es mineur, enceinte ou allaitante, ou en cas de trouble du comportement alimentaire, \
    de diabète, de maladie rénale ou de tout traitement qui dépend de ton alimentation, sans l'accord de ton médecin.

    Les valeurs nutritionnelles (table Ciqual, Open Food Facts) et les prix sont des estimations. Vérifie les \
    étiquettes en cas d'allergie : l'IA peut se tromper malgré les contrôles.

    L'abonnement se gère dans les réglages de ton identifiant Apple ; l'essai gratuit se convertit sauf résiliation \
    au moins 24 heures avant sa fin.
    """)
}
