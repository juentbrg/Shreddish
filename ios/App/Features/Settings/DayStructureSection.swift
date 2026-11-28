import ShreddishCore
import SwiftUI

/// Structure de la journée (spec 026) : automatique, une structure proposée, ou personnalisée (repas, heures).
struct DayStructureSection: View {
    @Bindable var preferences: Preferences
    /// Copie observée de la structure (gardée dans les réglages de l'appareil), dans l'ordre d'édition.
    @State private var slots: [DaySlot] = DayStructure.stored() ?? []
    /// « Personnaliser » choisi : lignes modifiables, même si elles reprennent une structure proposée.
    @State private var customizing = DayStructure.stored().map { DayStructure.Preset.matching($0) == nil } ?? false

    var body: some View {
        Section {
            option(title: "Automatique", detail: String(localized: "L'IA choisit les repas et leurs heures."),
                   selected: slots.isEmpty, id: "auto") {
                customizing = false
                save([])
            }
            ForEach(DayStructure.Preset.allCases, id: \.self) { preset in
                option(title: Self.title(preset), detail: Self.summary(preset.slots),
                       selected: !customizing && DayStructure.Preset.matching(slots) == preset, id: preset.rawValue) {
                    customizing = false
                    save(preset.slots)
                }
            }
            option(title: "Personnaliser", detail: String(localized: "Tes repas, dans ton ordre, à tes heures."),
                   selected: customizing || (!slots.isEmpty && DayStructure.Preset.matching(slots) == nil), id: "custom") {
                customizing = true
                if slots.isEmpty { save(DayStructure.classic) }
            }
            if customizing || (!slots.isEmpty && DayStructure.Preset.matching(slots) == nil) {
                editor
            }
        } header: {
            ListHeader { Text("Structure de la journée") }
        } footer: {
            ListFooter {
                Text(slots.isEmpty
                    ? LocalizedStringKey("Le nombre de repas par jour décide.")
                    : LocalizedStringKey("Chaque jour suit ces repas, à ces heures, avant la fenêtre de jeûne. Prochains plannings."))
            }
        }
    }

    private func option(
        title: LocalizedStringKey, detail: String, selected: Bool, id: String, select: @escaping () -> Void
    ) -> some View {
        Button(action: select) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                    Text(detail).font(Theme.text(.caption)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 8)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Theme.accent : Theme.muted.opacity(0.5))
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("dayStructure-\(id)")
    }

    /// Repas modifiables : lignes stables pendant l'édition (triées à la génération).
    @ViewBuilder private var editor: some View {
        ForEach(slots.indices, id: \.self) { index in
            HStack {
                Picker("Repas", selection: Binding(
                    get: { slots[index].type },
                    set: { type in update(index) { $0.type = type } }
                )) {
                    ForEach(MealType.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .labelsHidden()
                Spacer()
                DatePicker("Heure", selection: Binding(
                    get: {
                        Calendar.current.date(
                            bySettingHour: slots[index].minutes / 60, minute: slots[index].minutes % 60, second: 0, of: .now
                        ) ?? .now
                    },
                    set: { date in
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                        update(index) { $0.minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0) }
                    }
                ), displayedComponents: .hourAndMinute)
                .labelsHidden()
            }
            .accessibilityIdentifier("daySlot-\(index)")
        }
        .onDelete { offsets in
            guard slots.count - offsets.count >= Preferences.mealsPerDayRange.lowerBound else { return }
            var next = slots
            next.remove(atOffsets: offsets)
            save(next)
        }
        if slots.count < Preferences.mealsPerDayRange.upperBound {
            Button("Ajouter un repas", systemImage: "plus") {
                let last = slots.map(\.minutes).max() ?? 12 * 60
                save(slots + [DaySlot(type: .snack, minutes: min(last + 120, 23 * 60))])
            }
            .accessibilityIdentifier("addDaySlot")
        }
    }

    private func update(_ index: Int, _ change: (inout DaySlot) -> Void) {
        guard slots.indices.contains(index) else { return }
        var next = slots
        change(&next[index])
        save(next)
    }

    /// Enregistre dans l'ordre d'édition ; vide : automatique.
    private func save(_ value: [DaySlot]) {
        preferences.dayStructure = value.isEmpty ? nil : value
        slots = value
    }

    private static func title(_ preset: DayStructure.Preset) -> LocalizedStringKey {
        switch preset {
        case .threeMeals: "3 repas"
        case .threeMealsSnack: "3 repas et 1 collation"
        case .fiveMeals: "5 repas"
        case .fastingTwoMeals: "Jeûne : 2 repas"
        case .fastingMealsSnacks: "Jeûne : 2 repas et 2 collations"
        }
    }

    /// « Déjeuner 12:30 · Collation 16:00 · … ».
    private static func summary(_ slots: [DaySlot]) -> String {
        slots.map { "\($0.type.label) \($0.time)" }.joined(separator: " · ")
    }
}
