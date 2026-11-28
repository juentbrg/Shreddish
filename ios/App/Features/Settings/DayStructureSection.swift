import ShreddishCore
import SwiftUI

/// Structure de la journée (spec 026) : automatique (l'IA décide) ou manuelle. Manuelle : un repas par ligne,
/// autant que le nombre de repas par jour, calés sur la fenêtre de jeûne ; moment et heure ajustables.
struct DayStructureSection: View {
    @Bindable var preferences: Preferences
    /// Copie observée de la structure (gardée dans les réglages de l'appareil), dans l'ordre d'édition.
    @State private var slots: [DaySlot] = DayStructure.stored() ?? []

    private var isManual: Bool { !slots.isEmpty }

    var body: some View {
        Section {
            Picker("Structure de la journée", selection: Binding(
                get: { isManual },
                set: { manual in save(manual ? suggestion : []) }
            )) {
                Text("Automatique").tag(false)
                Text("Manuel").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("dayStructureMode")
            if isManual {
                ForEach(slots.indices, id: \.self) { index in
                    SlotRow(slot: slots[index]) { slot in
                        var next = slots
                        next[index] = slot
                        save(next)
                    }
                    .accessibilityIdentifier("daySlot-\(index)")
                }
            }
        } header: {
            ListHeader { Text("Structure de la journée") }
        } footer: {
            ListFooter {
                Text(isManual
                    ? LocalizedStringKey("Calée sur ton nombre de repas et ton jeûne ; ajuste le moment ou l'heure de chaque repas.")
                    : LocalizedStringKey("L'IA choisit les repas et leurs heures."))
            }
        }
        // Nombre de repas ou fenêtre de jeûne changés : structure manuelle recalée.
        .onChange(of: preferences.mealsPerDay) { if isManual { save(suggestion) } }
        .onChange(of: preferences.eatingWindow) { if isManual { save(suggestion) } }
    }

    private var suggestion: [DaySlot] {
        DayStructure.suggested(count: preferences.mealsPerDay, window: preferences.eatingWindow)
    }

    /// Enregistre dans l'ordre d'édition (lignes stables) ; vide : automatique.
    private func save(_ value: [DaySlot]) {
        slots = value
        preferences.dayStructure = value.isEmpty ? nil : value
    }
}

/// Un repas : moment (menu) et heure, chacun avec sa propre zone de toucher dans la ligne.
private struct SlotRow: View {
    let slot: DaySlot
    let change: (DaySlot) -> Void

    var body: some View {
        HStack {
            Menu {
                ForEach(MealType.allCases, id: \.self) { type in
                    Button(type.label) {
                        var next = slot
                        next.type = type
                        change(next)
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(slot.type.label).font(Theme.text(.body, .semibold))
                    Image(systemName: "chevron.up.chevron.down").font(Theme.text(.caption2, .semibold))
                }
                .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.borderless)
            Spacer()
            DatePicker("Heure", selection: Binding(
                get: {
                    Calendar.current.date(bySettingHour: slot.minutes / 60, minute: slot.minutes % 60, second: 0, of: .now) ?? .now
                },
                set: { date in
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                    var next = slot
                    next.minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
                    change(next)
                }
            ), displayedComponents: .hourAndMinute)
            .labelsHidden()
            .buttonStyle(.borderless)
        }
    }
}
