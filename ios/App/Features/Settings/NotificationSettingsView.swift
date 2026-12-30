import ShreddishCore
import SwiftUI
import UIKit

/// Rappels (spec 016) : chacun activable, avec son heure.
struct NotificationSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var isPickingLead = false

    private var isDenied: Bool { model.notifications.authorization == .denied }

    var body: some View {
        @Bindable var notifications = model.notifications
        SubPage(
            "Rappels", subtitle: Self.summary(notifications), palette: isDenied ? Theme.neutral : Theme.carbs,
            icon: isDenied ? nil : "bell", spacing: 16
        ) {
            if isDenied { denied }
            RowCard {
                meals($notifications.settings.mealsEnabled, lead: notifications.settings.mealLeadMinutes)
                row("Pesée", "Chaque jour", .food("balance"), Theme.action, $notifications.settings.weighInEnabled, $notifications.settings.weighInMinutes)
                row("Planifier", "La veille de la fin", .icon("cal"), Theme.leaf, $notifications.settings.planNextEnabled,
                    $notifications.settings.planNextMinutes)
                row("Batch cooking", "Jour de session", .food("casserole"), Theme.plum, $notifications.settings.prepEnabled,
                    $notifications.settings.prepMinutes)
                row("Courses", "Premier jour", .food("panier"), Theme.budget, $notifications.settings.shoppingEnabled,
                    $notifications.settings.shoppingMinutes)
                row("Bilan", "Dernier soir", .icon("chart"), Theme.fat, $notifications.settings.recapEnabled, $notifications.settings.recapMinutes)
            }
            .disabled(isDenied)
            .opacity(isDenied ? 0.5 : 1)
            if !isDenied {
                NoticeCard(palette: Theme.carbs, icon: "fork", message: String(localized: """
                    Depuis le rappel d'un repas : « Mangé » ou « Sauté », sans ouvrir l'app.
                    """))
            }
            NoteText("Pas de rappel si la pesée est faite ou si tous les articles sont cochés.").padding(.horizontal, 4)
        }
        .sheet(isPresented: $isPickingLead) { LeadSheet(minutes: $notifications.settings.mealLeadMinutes) }
        .task { await model.notifications.requestAuthorizationIfNeeded() }
    }

    /// « 6 actifs sur 6 », « Aucun rappel ».
    static func summary(_ service: NotificationService) -> String {
        let settings = service.settings
        let active = [settings.mealsEnabled, settings.weighInEnabled, settings.planNextEnabled, settings.prepEnabled,
                      settings.shoppingEnabled, settings.recapEnabled].filter(\.self).count
        return active == 0 || service.authorization == .denied ? String(localized: "Aucun rappel") : String(localized: "\(active) actifs sur 6")
    }

    private var denied: some View {
        NoticeCard(
            palette: Theme.action, icon: "bell", title: String(localized: "Notifications refusées"),
            message: String(localized: "Aucun rappel ne s'affichera pour Shreddish.")
        ) {
            Button("Autoriser dans Réglages iOS") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
            .buttonStyle(.market)
            .accessibilityIdentifier("openSystemNotifications")
        }
    }

    private func meals(_ isOn: Binding<Bool>, lead: Int) -> some View {
        ReminderRow(title: "Repas", detail: Text(verbatim: Self.lead(lead)), glyph: .icon("fork"), palette: Theme.carbs, isOn: isOn, id: "mealReminders") {
            RoundButton("Moment du rappel", icon: "down", kind: .well) { isPickingLead = true }
                .accessibilityIdentifier("mealLead")
        }
    }

    private func row(
        _ title: LocalizedStringKey, _ detail: LocalizedStringKey, _ glyph: ArtTile.Glyph, _ palette: MacroPalette, _ isOn: Binding<Bool>,
        _ minutes: Binding<Int>
    ) -> some View {
        ReminderRow(title: title, detail: Text(detail), glyph: glyph, palette: palette, isOn: isOn) { TimePill(label: "Heure", minutes: minutes) }
    }

    static func lead(_ minutes: Int) -> String {
        minutes == 0 ? String(localized: "À l'heure") : String(localized: "\(minutes) min avant")
    }
}

/// Rappel : pastille, titre, réglage (heure ou avance), interrupteur ; réglage sous le titre en grande police.
private struct ReminderRow<Setting: View>: View {
    let title: LocalizedStringKey
    let detail: Text
    let glyph: ArtTile.Glyph
    let palette: MacroPalette
    @Binding var isOn: Bool
    var id: String?
    @ViewBuilder let setting: Setting
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ArtTile(glyph: glyph, palette: palette)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                    detail.font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
                if isOn, !typeSize.isAccessibilitySize { setting.transition(.opacity.combined(with: .scale(scale: 0.8))) }
                Toggle(isOn: $isOn.animation(Motion.snappy)) {
                    Text(title)
                    detail
                }
                .labelsHidden()
                .tint(Color(hex: 0x3B9157))
                .modifier(OptionalIdentifier(id: id))
            }
            if isOn, typeSize.isAccessibilitySize { setting }
        }
        .padding(.vertical, 9)
        .frame(minHeight: 68)
    }
}

private struct LeadSheet: View {
    @Binding var minutes: Int
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        MarketSheet("Rappel des repas") {
            RowCard {
                ForEach(NotificationSettings.leadOptions, id: \.self) { option in
                    OptionRow(title: Text(verbatim: NotificationSettingsView.lead(option)), isOn: option == minutes) {
                        withAnimation(Motion.snappy) { minutes = option }
                        dismiss()
                    }
                    .accessibilityIdentifier("lead-\(option)")
                }
            }
        }
    }
}
