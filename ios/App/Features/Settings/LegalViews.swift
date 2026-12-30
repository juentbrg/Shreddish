import ShreddishCore
import SwiftData
import SwiftUI

/// Accord avant le premier envoi à OpenAI (spec 017, FR-1714), demandé au moment d'une action IA.
struct AIConsentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MarketSheet("Tes données et l'IA", close: later) {
            AIConsentDetails()
        } footer: {
            AIConsentButtons {
                AIConsent.grant(at: model.clock.now)
                dismiss()
                // Action qui attendait l'accord relancée (ex. première génération).
                Task { await model.resumeAfterConsent() }
                model.recipes.fillMissing(in: context)
            } later: { later() }
        }
    }

    private func later() {
        model.cancelAwaitingConsent()
        dismiss()
    }
}

/// Contenu de l'accord : feuille avant une action IA, ou dernière étape du premier lancement.
struct AIConsentDetails: View {
    var body: some View {
        Text("""
            Pour composer tes menus et rédiger les recettes, Shreddish envoie une partie de tes \
            données à OpenAI. OpenAI ne s'en sert pas pour entraîner ses modèles et les efface au bout \
            de 30 jours au plus.
            """)
            .font(Theme.text(.subheadline)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        AIDataLists()
        NoteText("""
            Sans accord, l'app fonctionne sauf la génération des menus et des recettes. Retirable dans \
            Profil → Confidentialité.
            """)
            .padding(.horizontal, 4)
    }
}

struct AIConsentButtons: View {
    let accept: () -> Void
    let later: () -> Void

    var body: some View {
        Button("J'accepte", action: accept).buttonStyle(.market).accessibilityIdentifier("acceptAIConsent")
        Button("Pas maintenant", action: later).buttonStyle(.market(.calm)).accessibilityIdentifier("declineAIConsent")
    }
}

/// Confidentialité, conditions, export et retrait du consentement (spec 017, FR-1714).
struct PrivacySettingsView: View {
    @Environment(\.modelContext) private var context
    @State private var consent = AIConsent.isGranted
    @State private var exportURL: URL?
    @State private var showsSharing = false

    var body: some View {
        SubPage("Confidentialité", palette: Theme.leaf, spacing: 20) {
            HStack(alignment: .top, spacing: 14) {
                Ico("lock", size: 27).foregroundStyle(Theme.leaf.soft).frame(width: 60, height: 60).background(Theme.leaf.ink, in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tes données sont sur ton appareil").font(Theme.display(21, .bold, relativeTo: .title3)).tracking(-0.4)
                        .foregroundStyle(Theme.ink)
                    Text("""
                        Et dans sa sauvegarde iCloud si elle est activée. Synchronisation iCloud en option, sans donnée de santé. \
                        Avec ton accord, seuls tes cibles, tes \
                        préférences, tes repas et ton stock partent à OpenAI. Aucun compte, aucun traceur.
                        """)
                        .font(Theme.text(.subheadline)).foregroundStyle(Theme.leaf.ink)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .softCard(Theme.leaf)
            VStack(alignment: .leading, spacing: 10) {
                RowCard {
                    ToggleRow(title: "Envoi à OpenAI autorisé", detail: "Pour créer menus et recettes", isOn: $consent)
                        .onChange(of: consent) { _, on in if on { AIConsent.grant() } else { AIConsent.revoke() } }
                        .accessibilityIdentifier("aiConsentToggle")
                    Button { showsSharing = true } label: {
                        MarketRow(title: Text("Ce qui est envoyé, ce qui ne l'est jamais")) { RowChevron() }
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("aiDataDetails")
                }
                NoteText("Désactivé : plus aucun envoi, les menus et recettes déjà créés restent.").padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 10) {
                // Un seul geste : fichier préparé à l'ouverture de l'écran, la feuille de partage s'ouvre au toucher.
                if let exportURL {
                    ShareLink(item: exportURL) { IconText("Exporter mes données", icon: "share") }
                        .buttonStyle(.market(.card))
                        .accessibilityIdentifier("exportData")
                } else {
                    Button {} label: { IconText("Exporter mes données", icon: "share") }.buttonStyle(.market(.card)).disabled(true)
                }
                NoteText("""
                    Fichier lisible par d'autres apps : profil, préférences, plannings (repas, ingrédients, macros), journal, \
                    pesées, mensurations, recettes, foyer. Les photos restent sur ton appareil.
                    """)
                    .padding(.horizontal, 4)
            }
            RowCard {
                link("Politique de confidentialité") { LegalText(title: "Politique de confidentialité", text: LegalTexts.privacy) }
                link("Conditions d'utilisation") { LegalText(title: "Conditions", text: LegalTexts.terms) }
            }
            EraseButton()
        }
        .task { exportURL = try? DataExportFile.write(from: context) }
        // Fichier en clair (profil, pesées, journal) : gardé le temps de la page seulement.
        .onDisappear { DataExportFile.remove() }
        .sheet(isPresented: $showsSharing) {
            MarketSheet("Tes données et l'IA") { AIDataLists() }
        }
    }

    private func link(_ title: LocalizedStringKey, @ViewBuilder destination: @escaping () -> some View) -> some View {
        NavigationLink(destination: destination) {
            MarketRow(title: Text(title)) { ArtTile(glyph: .icon("doc"), palette: Theme.neutral) } trailing: { RowChevron() }
        }
        .buttonStyle(PressableStyle())
    }
}

/// Texte juridique découpé à ses titres (« Abonnement : … »), sommaire en pastilles ; mots inchangés.
struct LegalText: View {
    let title: String
    let text: String
    @State private var current = 0

    private struct Part: Identifiable {
        let id: Int
        let title: String?
        let body: String
    }

    private var parts: [Part] {
        text.components(separatedBy: "\n\n").enumerated().map { index, paragraph in
            // Titre : quelques mots avant le premier deux-points, sans phrase.
            guard index > 0, let colon = paragraph.firstIndex(of: ":") else { return Part(id: index, title: nil, body: paragraph) }
            let head = paragraph[..<colon].trimmingCharacters(in: .whitespacesAndNewlines)
            guard head.count <= 52, !head.contains(".") else { return Part(id: index, title: nil, body: paragraph) }
            let rest = paragraph[paragraph.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            return Part(id: index, title: head, body: rest.capitalizedFirst)
        }
    }

    var body: some View {
        let parts = parts
        ScrollViewReader { proxy in
            SubPage(LocalizedStringKey(title), palette: Theme.neutral, spacing: 16) {
                WrapLayout(spacing: 8) {
                    ForEach(parts.filter { $0.title != nil }) { part in
                        ChipButton(verbatim: part.title ?? "", isOn: current == part.id) {
                            current = part.id
                            withAnimation(Motion.snappy) { proxy.scrollTo(part.id, anchor: .top) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(parts) { part in
                        VStack(alignment: .leading, spacing: 6) {
                            if let title = part.title {
                                Text(verbatim: title).font(Theme.display(20, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            Text(verbatim: part.body).font(Theme.text(.body)).foregroundStyle(Theme.ink).textSelection(.enabled)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id(part.id)
                    }
                }
                .marketCard()
            }
        }
    }
}

/// Ce qui part à OpenAI et ce qui n'y part jamais.
struct AIDataLists: View {
    var body: some View {
        list("Envoyé à OpenAI", AIConsent.sentData, icon: "check", palette: Theme.leaf)
        list("Jamais envoyé", AIConsent.neverSent, icon: "x", palette: Theme.action)
    }

    private func list(_ title: LocalizedStringKey, _ items: [String], icon: String, palette: MacroPalette) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(Theme.display(20, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 12) {
                    Ico(icon, size: 20).foregroundStyle(palette.ink)
                    Text(verbatim: item).font(Theme.text(.subheadline)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .softCard(palette)
    }
}

/// Export RGPD : écrit le JSON de `DataExport` (ShreddishCore) dans un fichier partageable.
enum DataExportFile {
    private static var url: URL { FileManager.default.temporaryDirectory.appending(path: "shreddish-export.json") }

    static func remove() { try? FileManager.default.removeItem(at: url) }

    @MainActor
    static func write(from context: ModelContext) throws -> URL {
        try DataExport.data(in: context, prices: Prices.shared.level).write(to: url)
        return url
    }
}

/// Textes juridiques. À faire relire par un juriste avant publication.
enum LegalTexts {
    static let privacy = String(localized: """
    Shreddish enregistre tes données sur ton appareil. Aucun compte, aucune publicité, aucun traceur.

    Sur ton appareil : ton profil (âge, taille, poids, activité, objectif), tes préférences, tes plannings, ton journal, \
    tes pesées, tes mensurations et tes photos de progrès y sont enregistrés. Si la sauvegarde iCloud \
    de ton appareil est activée, ces données figurent aussi dans cette sauvegarde, conservée par Apple sous ton compte. \
    Nous n'y avons pas accès.

    Synchronisation iCloud : désactivée par défaut. Une fois activée, tes menus, tes recettes enregistrées, ta liste de \
    courses, ton stock et tes réglages de cuisine (budget, goûts, équipement, temps de préparation) sont copiés, \
    chiffrés, dans ton espace iCloud privé, conservé par Apple sous ton compte, pour les retrouver sur tes autres \
    appareils. Restent sur ton appareil : ton profil, tes cibles, tes pesées, tes mensurations, tes photos, ton \
    hydratation, ton journal et tes réglages d'allergies, de régimes, de compléments, de jeûne et de foyer. Les menus \
    composés d'après ces réglages sont copiés entiers : plats, heures, compléments cuisinés et valeurs nutritionnelles. \
    Nous n'avons pas accès à cet espace. \
    Pour l'effacer : Profil → iCloud → Effacer d'iCloud, ou Profil → Supprimer toutes mes données.

    Liste partagée par lien : si tu partages ta liste de courses par lien, la liste est contenue dans le lien lui-même ; \
    elle n'est ni envoyée à notre serveur ni enregistrée par lui. Toute personne qui a le lien peut la lire.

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

    Signaler un repas : si tu signales un repas composé par l'intelligence artificielle, notre serveur reçoit et garde \
    le motif choisi, le contenu du repas (nom, ingrédients, recette) et ton commentaire éventuel, rattachés à ton \
    identifiant d'installation aléatoire. Ils servent uniquement à vérifier et corriger les menus, et sont effacés après \
    12 mois, ou dès que tu supprimes tes données.

    Notre serveur : les échanges sont chiffrés. Ils passent par le réseau de Cloudflare, Inc. (États-Unis), notre \
    sous-traitant pour la protection contre les attaques, qui traite ton adresse IP et relaie les échanges, dans le \
    cadre des clauses contractuelles types de la Commission européenne. Notre serveur enregistre ton identifiant \
    d'installation aléatoire, la plateforme (iOS) et, pour les limites d'usage, le nombre d'actions d'IA par jour et par type, jamais leur contenu \
    ; ces compteurs sont effacés après 90 jours. Il enregistre aussi une clé publique créée par ton appareil et un \
    compteur, qui prouvent que la demande vient bien de l'app (service App Attest d'Apple), sans lien avec ton identité. \
    Ton adresse IP sert uniquement à limiter les abus ; elle est gardée \
    en mémoire une heure au plus et jamais enregistrée. Ton identifiant d'installation et ce qui s'y rattache sont \
    effacés après 24 mois sans activité, mais pas tant que des informations d'abonnement sont encore conservées.

    Code-barres : seul le code scanné est envoyé à Open Food Facts pour retrouver le produit.

    Apple Santé : désactivé par défaut. Une fois activé, Shreddish lit ton poids et ta dépense active et y écrit les \
    apports de ton journal ; avec l'hydratation activée, il lit aussi l'eau enregistrée par d'autres apps ou une gourde \
    connectée et y écrit l'eau que tu saisis. Les échanges restent entre Shreddish et Santé, sur ton appareil ; aucune \
    de ces mesures n'est envoyée à OpenAI ni à notre serveur. Seule ta cible calorique, que l'app peut ajuster d'après \
    elles, est envoyée à OpenAI avec tes autres cibles quand tu composes un menu.

    Tes droits (RGPD) : exporter tes données (Profil → Confidentialité), les supprimer (Profil → Supprimer toutes \
    mes données), retirer ton accord à l'envoi à OpenAI à tout moment, adresser une réclamation à la CNIL (cnil.fr). \
    La suppression efface aussi l'identifiant d'installation de ton appareil sur notre serveur et ce qui s'y rattache \
    (compteurs, signalements) ; les informations \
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
    géré dans l'app ; le partage familial d'Apple est accepté. Il vaut sur les \
    appareils Apple compatibles.

    Droit de rétractation : l'abonnement est acheté et facturé par Apple, sur l'App Store. Les demandes de \
    rétractation et de remboursement se font auprès d'Apple, selon ses conditions (reportaproblem.apple.com). \
    L'essai gratuit n'est pas facturé.

    Usage : l'app est destinée à un usage personnel. Il est interdit d'en contourner les limites, d'accéder sans \
    autorisation à nos serveurs ou d'en perturber le fonctionnement. Des limites d'usage raisonnables s'appliquent \
    à l'intelligence artificielle pour garantir le service à tous.

    Responsabilité et droit applicable : nous faisons notre possible pour que le service soit disponible et \
    fiable, sans pouvoir le garantir en permanence. Ces conditions sont soumises au droit français. En cas de \
    litige, une solution amiable est recherchée en priorité ; à défaut, tu peux saisir les tribunaux \
    compétents ou, gratuitement, le médiateur de la consommation lorsque les mentions légales du site de Shreddish en \
    indiquent un.
    """)
}
