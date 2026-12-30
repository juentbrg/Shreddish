import ShreddishCore
import SwiftData
import SwiftUI

/// Apple Santé en option (spec 017, FR-1709) : désactivé tant que l'utilisateur ne l'active pas ; ce qui est lu et écrit.
struct HealthSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context

    var body: some View {
        let health = model.health
        SubPage(
            "Apple Santé", subtitle: String(localized: "Les échanges restent sur ton appareil."),
            palette: health.isEnabled ? Theme.action : Theme.neutral, spacing: 16
        ) {
            if !health.isAvailable {
                NoticeCard(palette: Theme.neutral, icon: "info", message: String(localized: "Apple Santé n'est pas disponible sur cet appareil."))
            }
            if let error = health.lastError {
                NoticeCard(palette: Theme.action, icon: "alert", title: String(localized: "Autorisation Santé refusée"), message: error)
                    .accessibilityIdentifier("healthError")
            }
            if health.isEnabled { measured }
            RowCard {
                row("Poids", String(localized: "Tes pesées"), .food("balance"), Theme.leaf, tag: "Lu", Theme.fat)
                row("Dépense active", String(localized: "Pour calibrer ta cible"), .icon("flame"), Theme.carbs, tag: "Lu", Theme.fat)
                row("Repas du journal", String(localized: "Calories et macros"), .icon("fork"), Theme.action, tag: "Écrit", Theme.leaf)
                if model.hydration.settings.enabled {
                    row("Eau bue", String(localized: "Autres apps et gourdes connectées comprises"), .food("eau"), Theme.fat, tag: "Lu et écrit", Theme.plum)
                }
            }
            .opacity(health.isEnabled ? 1 : 0.5)
            if !health.isEnabled {
                Button("Synchroniser avec Santé") { toggle.wrappedValue = true }
                    .buttonStyle(.market)
                    .disabled(!health.isAvailable)
                    .accessibilityIdentifier("enableHealth")
            }
            NoteText("""
                Importe tes pesées (balance connectée), lit ta dépense active et enregistre les apports du \
                journal. Ces mesures ne quittent pas ton appareil ; seule ta cible calorique, que l'app peut ajuster d'après elles, sert à composer tes menus.
                """)
                .padding(.horizontal, 4)
        }
        .toolbar {
            HeaderToggle(title: "Synchroniser avec Santé", isOn: toggle, id: "healthToggle", isEnabled: health.isAvailable)
        }
    }

    private var toggle: Binding<Bool> {
        let health = model.health
        return Binding(
            get: { health.isEnabled },
            set: { on in
                if on {
                    Task { await health.enable(container: context.container, clock: model.clock) }
                } else {
                    withAnimation(Motion.snappy) { health.disable() }
                }
            }
        )
    }

    private var measured: some View {
        HStack(spacing: 18) {
            HeartBeat()
            VStack(alignment: .leading, spacing: 1) {
                Text("Dépense active mesurée").font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.action.ink)
                if let active = model.health.averageActiveKcal {
                    Text(verbatim: Format.kcal(active)).font(Theme.display(30, .heavy, relativeTo: .title)).tracking(-0.8).foregroundStyle(Theme.ink)
                    Text("par jour").font(Theme.text(.footnote)).foregroundStyle(Theme.action.ink)
                } else {
                    Text("Pas encore de données").font(Theme.display(21, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink)
                }
            }
            Spacer(minLength: 0)
        }
        .softCard(Theme.action)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("healthMeasured")
    }

    private func row(
        _ title: LocalizedStringKey, _ detail: String, _ glyph: ArtTile.Glyph, _ palette: MacroPalette, tag: LocalizedStringKey,
        _ tagPalette: MacroPalette
    ) -> some View {
        MarketRow(title: Text(title), detail: detail) {
            ArtTile(glyph: glyph, palette: palette)
        } trailing: { Tag(tag, palette: tagPalette) }
            .accessibilityElement(children: .combine)
    }
}

/// Interrupteur dans la barre, en face du titre.
struct HeaderToggle: ToolbarContent {
    let title: LocalizedStringKey
    @Binding var isOn: Bool
    let id: String
    var isEnabled = true

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Color(hex: 0x3B9157))
                .disabled(!isEnabled)
                .accessibilityIdentifier(id)
        }
        .sharedBackgroundVisibility(.hidden)
    }
}

/// Cœur qui bat doucement.
private struct HeartBeat: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 46)).foregroundStyle(Theme.action.bar)
            .phaseAnimator(reduceMotion ? [1.0] : [1.0, 1.12, 1.0, 1.0]) { view, scale in view.scaleEffect(scale) } animation: { _ in
                .easeInOut(duration: 0.32)
            }
            .frame(width: 62)
            .accessibilityHidden(true)
    }
}
