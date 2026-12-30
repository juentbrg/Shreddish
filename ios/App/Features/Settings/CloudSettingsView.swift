import ShreddishCore
import SwiftData
import SwiftUI

/// iCloud en option (spec 039) : ce qui passe d'un appareil à l'autre, ce qui reste ici.
struct CloudSettingsView: View {
    @Environment(AppModel.self) private var model
    @Query private var allPreferences: [Preferences]
    @Query private var members: [HouseholdMember]
    @State private var checksAllergies = false
    @State private var confirmsErase = false

    private var cloud: CloudSync { model.cloud }

    var body: some View {
        SubPage(
            "iCloud", subtitle: String(localized: "Tes menus et tes courses sur tous tes appareils."),
            palette: cloud.isEnabled ? Theme.fat : Theme.neutral, spacing: 20
        ) {
            if let notice { NoticeCard(palette: Theme.neutral, icon: "info", message: notice).accessibilityIdentifier("cloudStatus") }
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("Passe par iCloud")
                RowCard {
                    row("Menus et recettes", String(localized: "Semaines en cours et à venir"), "fork", Theme.leaf)
                    row("Courses et stock", String(localized: "Articles cochés compris"), "basket", Theme.budget)
                    row("Budget et cuisine", String(localized: "Goûts, équipement, temps de préparation"), "euro", Theme.carbs)
                }
                if !cloud.isEnabled {
                    NoteText("""
                        Déjà des données dans iCloud ? Ses réglages remplacent ceux d'ici, et pour les mêmes jours, la semaine la plus \
                        récente est gardée.
                        """)
                        .padding(.horizontal, 4)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("Reste sur cet appareil")
                RowCard {
                    row("Corps et santé", String(localized: "Profil, cibles, pesées, mensurations, photos, eau"), "heart", Theme.action)
                    row("Journal", String(localized: "Repas mangés, écarts"), "book", Theme.plum)
                    row("Allergies et foyer", String(localized: "Réglages de régimes, compléments et jeûne"), "shield", Theme.neutral)
                }
                NoteText("""
                    À remplir sur chaque appareil. Les menus, eux, passent entiers : heures, compléments cuisinés, calories des plats. Nous \
                    n'avons accès à rien de ce qui passe par ton iCloud.
                    """)
                    .padding(.horizontal, 4)
            }
            if !cloud.isEnabled {
                Button("Synchroniser avec iCloud") { checksAllergies = true }
                    .buttonStyle(.market)
                    .disabled(!cloud.isAvailable)
                    .accessibilityIdentifier("enableCloud")
            }
            if cloud.isAvailable, cloud.hasCopy {
                Button { confirmsErase = true } label: { IconText("Effacer d'iCloud", icon: "trash") }
                    .buttonStyle(.market(.danger))
                    .accessibilityIdentifier("eraseCloud")
            }
        }
        .toolbar {
            HeaderToggle(title: "Synchroniser avec iCloud", isOn: toggle, id: "cloudToggle", isEnabled: cloud.isAvailable)
        }
        // Les allergies ne voyagent pas : relues ici avant que les menus arrivent ou partent.
        .sheet(isPresented: $checksAllergies) {
            CloudAllergySheet(allergies: allergies) { Task { await cloud.enable() } }
        }
        .sheet(isPresented: $confirmsErase) {
            ConfirmSheet(
                glyph: .icon("trash"), title: Text("Effacer d'iCloud ?"),
                message: Text("""
                    Tes menus, tes courses et tes recettes y sont effacés. Chaque appareil garde les siens et arrête sa synchronisation.
                    """),
                confirm: "Effacer", confirmKind: .danger, confirmID: "confirmEraseCloud"
            ) { Task { await cloud.erase() } }
        }
    }

    private var allergies: [String] { Household.allergies(user: allPreferences.first?.allergyList ?? [], members: members) }

    private var toggle: Binding<Bool> {
        Binding(get: { cloud.isEnabled }, set: { on in
            if on { checksAllergies = true } else { withAnimation(Motion.snappy) { cloud.disable() } }
        })
    }

    private var notice: String? {
        guard cloud.isAvailable else { return String(localized: "iCloud n'est pas disponible sur cet appareil.") }
        return switch cloud.status {
        case .idle: nil
        case .syncing: String(localized: "Synchronisation en cours…")
        case .synced(let date): String(localized: "À jour à \(date.formatted(date: .omitted, time: .shortened)).")
        case .offline: String(localized: "En attente du réseau.")
        case .noAccount: String(localized: "Connecte cet appareil à iCloud dans Réglages.")
        case .full: String(localized: "Ton espace iCloud est plein : les derniers changements attendent.")
        case .failed: String(localized: "Synchronisation interrompue. Elle reprendra à la prochaine ouverture.")
        case .erased: String(localized: "Données effacées d'iCloud. Cet appareil garde les siennes.")
        case .erasesLater: String(localized: "Données effacées d'iCloud dès le retour du réseau.")
        case .accountChanged: String(localized: "Compte iCloud changé : synchronisation arrêtée, données gardées sur cet appareil.")
        }
    }

    private func row(_ title: LocalizedStringKey, _ detail: String, _ icon: String, _ palette: MacroPalette) -> some View {
        MarketRow(title: Text(title), detail: detail) { ArtTile(glyph: .icon(icon), palette: palette) } trailing: { EmptyView() }
            .accessibilityElement(children: .combine)
    }
}

/// Allergies de cet appareil, à confirmer avant d'activer iCloud : un menu créé ailleurs ne les connaît pas.
struct CloudAllergySheet: View {
    let allergies: [String]
    let activate: () -> Void

    var body: some View {
        ConfirmSheet(
            glyph: .icon("shield"), title: Text("Vérifie tes allergies"),
            message: allergies.isEmpty
                ? Text("Aucune n'est notée sur cet appareil. Elles ne passent pas par iCloud : note-les sur chaque appareil avant d'y créer des menus.")
                : Text("""
                    Notées sur cet appareil : \(allergies.formatted(.list(type: .and))). Elles ne passent pas par iCloud : note-les sur chaque \
                    appareil avant d'y créer des menus.
                    """),
            confirm: "C'est bon, activer", confirmID: "confirmCloud", action: activate
        )
    }
}
