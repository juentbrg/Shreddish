import ShreddishCore
import SwiftData
import SwiftUI

/// Accord avant le premier envoi à OpenAI (spec 017, FR-1714).
struct AIConsentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AIConsentForm {
                AIConsent.grant(at: model.clock.now)
                dismiss()
                // Action qui attendait l'accord relancée (ex. première génération).
                Task { await model.resumeAfterConsent() }
            } later: {
                model.cancelAwaitingConsent()
                dismiss()
            }
            .navigationTitle("Tes données et l'IA")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// Contenu de l'accord : feuille avant une action IA, ou dernière étape du premier lancement.
struct AIConsentForm: View {
    let accept: () -> Void
    let later: () -> Void

    var body: some View {
        List {
            Section {
                Text("""
                    Pour composer tes menus et rédiger les recettes, Shreddish envoie une partie de tes \
                    données à OpenAI. OpenAI ne s'en sert pas pour entraîner ses modèles et les efface au bout \
                    de 30 jours au plus.
                    """)
            }
            ThemedSection("Envoyé") {
                ForEach(AIConsent.sentData, id: \.self) { Label($0, systemImage: "arrow.up.circle") }
            }
            ThemedSection("Jamais envoyé") {
                ForEach(AIConsent.neverSent, id: \.self) { Label($0, systemImage: "lock") }
            }
            Section {
                // Deux boutons sans fond de ligne : pas de trait séparateur isolé entre eux.
                Button("J'accepte", action: accept)
                    .buttonStyle(PillButtonStyle())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("acceptAIConsent")
                Button("Pas maintenant", role: .cancel, action: later)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("declineAIConsent")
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
                    title: String(localized: "Tes données sont sur ton iPhone"),
                    message: String(localized: """
                        Et dans sa sauvegarde iCloud si elle est activée. Avec ton accord, seuls tes cibles, tes \
                        préférences, tes repas et ton stock partent à OpenAI. Aucun compte, aucun traceur.
                        """)
                )
            }
            Section {
                NavigationLink("Politique de confidentialité") { LegalText(title: "Politique de confidentialité", text: LegalTexts.privacy) }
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
                // Un seul geste : fichier préparé à l'ouverture de l'écran, la feuille de partage s'ouvre au toucher.
                if let exportURL {
                    ShareLink(item: exportURL) {
                        Label("Exporter mes données", systemImage: "square.and.arrow.up")
                    }
                    .accessibilityIdentifier("exportData")
                } else {
                    Label("Exporter mes données", systemImage: "square.and.arrow.up")
                        .foregroundStyle(Theme.muted)
                }
            } footer: {
                ListFooter {
                    Text("""
                        Fichier lisible par d'autres apps : profil, préférences, plannings (repas, ingrédients, macros), journal, \
                        pesées, mensurations, recettes, foyer. Les photos restent sur ton iPhone.
                        """)
                }
            }
        }
        .themedList()
        .navigationTitle("Confidentialité")
        .task { exportURL = try? DataExportFile.write(from: context) }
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
    Shreddish enregistre tes données sur ton iPhone. Aucun compte, aucune publicité, aucun traceur.

    Sur ton iPhone : ton profil (âge, taille, poids, activité, objectif), tes préférences, tes plannings, ton journal, \
    tes pesées, tes mensurations et tes photos de progrès sont enregistrés sur ton appareil. Si la sauvegarde iCloud \
    de ton iPhone est activée, ces données figurent aussi dans cette sauvegarde, conservée par Apple sous ton compte. \
    Nous n'y avons pas accès.

    Menus et recettes : seulement après ton accord, Shreddish envoie à OpenAI tes cibles nutritionnelles et ton \
    objectif ; tes préférences (budget et plafond, allergies, y compris celles des personnes de ton foyer, régimes, \
    aliments aimés ou exclus, équipement, compléments possédés, temps de préparation, horaires des repas et de \
    l'entraînement, séances par semaine) ; les noms des plats et de leurs ingrédients, avec les quantités (repas \
    prévus ou à rédiger, articles de ton stock, recettes enregistrées) ; les envies que tu choisis. Jamais ton âge, \
    ton sexe, ta taille, ton poids, ton journal, tes pesées, tes mensurations, tes photos, les prénoms de ton foyer ni \
    tes données de santé. OpenAI (États-Unis) agit comme sous-traitant : transfert encadré par les clauses \
    contractuelles types de la Commission européenne ; requêtes jamais utilisées pour entraîner ses modèles, \
    conservées 30 jours au plus pour la détection des abus, puis effacées.

    Abonnement : le paiement est traité par Apple ; nous ne recevons ni ton nom, ni ton adresse e-mail, ni tes \
    coordonnées bancaires. Pour vérifier ton abonnement, notre serveur reçoit d'Apple les informations de transaction \
    (identifiants, formule, dates d'achat et d'expiration, renouvellement, offre utilisée, prix et devise) et ses \
    notifications (renouvellement, résiliation, remboursement), rattachées à un identifiant d'installation aléatoire. \
    Elles sont conservées tant que l'abonnement existe, puis 25 mois pour la comptabilité et le suivi des \
    remboursements.

    Notre serveur : les échanges sont chiffrés. Il enregistre ton identifiant d'installation aléatoire, la plateforme \
    (iOS ou Android) et, pour les limites d'usage, le nombre d'actions d'IA par jour et par type, jamais leur contenu \
    ; ces compteurs sont effacés après 90 jours. Ton adresse IP sert uniquement à limiter les abus ; elle est gardée \
    en mémoire une heure au plus et jamais enregistrée. Ton identifiant d'installation et ce qui s'y rattache sont \
    effacés après 24 mois sans activité, mais pas tant que des informations d'abonnement sont encore conservées ou \
    qu'une invitation est encore active.

    Code d'invitation : si tu en actives un, notre serveur le rattache à ton identifiant d'installation. Il garde le \
    nom que l'éditeur a donné à l'invitation, une empreinte du code et ses 4 derniers caractères, la durée d'accès et \
    les dates (création, activation, fin d'accès, révocation) ; l'éditeur voit, à côté de ce nom, la plateforme et le \
    nombre d'actions d'IA par jour de l'installation, jamais leur contenu. Ce nom figure aussi au journal du \
    back-office, effacé après 25 mois. Une invitation est effacée 25 mois après sa fin (révocation ou fin d'accès), ou \
    25 mois après la date limite d'activation (30 jours après sa création) si elle n'a jamais été activée. Tu peux \
    aussi demander son effacement en nous écrivant à l'adresse indiquée sur le site de Shreddish.

    Code-barres : seul le code scanné est envoyé à Open Food Facts pour retrouver le produit.

    Apple Santé : désactivé par défaut. Une fois activé, Shreddish lit ton poids et ta dépense active et y écrit les \
    apports de ton journal ; avec l'hydratation activée, il lit aussi l'eau enregistrée par d'autres apps ou une gourde \
    connectée et y écrit l'eau que tu saisis. Les échanges restent entre Shreddish et Santé, sur ton iPhone ; rien \
    n'est envoyé à OpenAI ni à notre serveur.

    Tes droits (RGPD) : exporter tes données (Réglages → Confidentialité), les supprimer (Réglages → Supprimer toutes \
    mes données), retirer ton accord à l'envoi à OpenAI à tout moment, adresser une réclamation à la CNIL (cnil.fr). \
    La suppression efface aussi l'identifiant d'installation de ton appareil sur notre serveur et ce qui s'y rattache \
    (compteurs, accès offert) ; un accès par code d'invitation prend alors fin définitivement, et les informations \
    d'abonnement restent conservées, détachées, pour la durée indiquée plus haut. Responsable du traitement : \
    l'éditeur indiqué dans les mentions légales du site de Shreddish.
    """)

    static let terms = String(localized: """
    Shreddish aide à planifier des repas selon des cibles nutritionnelles calculées par des formules reconnues \
    (Mifflin-St Jeor), à rédiger les recettes et à préparer la liste de courses. Utiliser l'app vaut acceptation \
    de ces conditions et de la politique de confidentialité.

    Pas un avis médical : Shreddish n'est ni un dispositif médical ni un avis médical ; les cibles, les menus et \
    les valeurs affichées sont des estimations. L'app est réservée aux adultes. Ne l'utilise pas sans l'accord de \
    ton médecin si tu es enceinte ou allaitante, ou en cas de trouble du comportement alimentaire, de diabète, de maladie rénale ou de \
    tout traitement qui dépend de ton alimentation.

    Contenus générés : les menus et les recettes sont composés par une intelligence artificielle, puis contrôlés \
    par l'app ; une erreur reste possible. Vérifie toujours les étiquettes en cas d'allergie ou d'intolérance. Les \
    valeurs nutritionnelles (table Ciqual de l'ANSES, Open Food Facts) et les prix sont des estimations.

    Abonnement : mensuel ou annuel, au prix affiché avant tout achat. L'essai gratuit de 7 jours est proposé une \
    seule fois par identifiant Apple ; il se convertit en abonnement payant, qui se renouvelle ensuite pour la \
    même durée, sauf résiliation au moins 24 heures avant la fin de la période en cours. Paiement, résiliation et \
    remboursements sont gérés par Apple, dans les réglages de ton identifiant Apple. Un abonnement couvre le foyer \
    géré dans l'app ; le partage familial d'Apple est accepté. Il vaut sur la plateforme où il a été acheté : un \
    abonnement App Store ne s'active pas sur Android, ni un abonnement Google Play sur iPhone.

    Droit de rétractation : l'abonnement est acheté et facturé par Apple, sur l'App Store. Les demandes de \
    rétractation et de remboursement se font auprès d'Apple, selon ses conditions (reportaproblem.apple.com). \
    L'essai gratuit n'est pas facturé.

    Usage : l'app est destinée à un usage personnel. Il est interdit d'en contourner les limites, d'accéder sans \
    autorisation à nos serveurs ou d'en perturber le fonctionnement. Des limites d'usage raisonnables s'appliquent \
    à l'intelligence artificielle pour garantir le service à tous.

    Responsabilité et droit applicable : nous faisons notre possible pour que le service soit disponible et \
    fiable, sans pouvoir le garantir en permanence. Ces conditions sont soumises au droit français. En cas de \
    litige, une solution amiable est recherchée en priorité ; à défaut, tu peux recourir gratuitement au \
    médiateur de la consommation indiqué dans les mentions légales du site de Shreddish, ou saisir les tribunaux \
    compétents.
    """)
}
