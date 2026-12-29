import ShreddishCore
import SwiftData
import SwiftUI

/// Ajout d'un extra libre (FR-018). Kcal vides : calculées depuis les macros.
struct AddExtraView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let day: DayPlan

    @State private var name = ""
    @State private var quantity = ""
    @State private var kcal = ""
    @State private var protein = ""
    @State private var carbs = ""
    @State private var fat = ""

    private var macros: MacroTotals {
        let protein = Format.parse(protein) ?? 0
        let carbs = Format.parse(carbs) ?? 0
        let fat = Format.parse(fat) ?? 0
        let fromMacros = 4 * protein + 4 * carbs + 9 * fat
        return MacroTotals(kcal: Format.parse(kcal) ?? fromMacros, proteinG: protein, carbsG: carbs, fatG: fat)
    }

    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && macros.kcal > 0
            && [kcal, protein, carbs, fat].allSatisfy { $0.isEmpty || (Format.parse($0) ?? -1) >= 0 }
    }

    var body: some View {
        MarketSheet("Saisie libre", closeLabel: "Annuler") {
            FieldBox(label: "Nom") {
                TextField("Carré de chocolat", text: $name)
                    .accessibilityLabel("Nom")
                    .accessibilityIdentifier("extraName")
            }
            FieldBox(label: "Quantité, facultatif") {
                TextField("2 carrés", text: $quantity).accessibilityLabel("Quantité, facultatif")
            }
            Grid(horizontalSpacing: 12, verticalSpacing: 14) {
                GridRow {
                    number("Calories", unit: "kcal", text: $kcal, id: "extraKcal")
                    number("Protéines", unit: "g", text: $protein, id: "extraProtein")
                }
                GridRow {
                    number("Glucides", unit: "g", text: $carbs, id: "extraCarbs")
                    number("Lipides", unit: "g", text: $fat, id: "extraFat")
                }
            }
            if kcal.isEmpty, macros.kcal > 0 {
                HStack(spacing: 12) {
                    Ico("flame", size: 22)
                    Text("Calculé depuis les macros : \(Format.kcal(macros.kcal)).").font(Theme.text(.subheadline, .medium))
                }
                .foregroundStyle(Theme.leaf.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .softCard(Theme.leaf, padding: 16)
                .transition(Motion.riseIn)
            }
        } footer: {
            Button("Ajouter") { save() }
                .buttonStyle(.market)
                .disabled(!isValid)
                .accessibilityIdentifier("saveExtra")
        }
        .motion(value: kcal.isEmpty && macros.kcal > 0)
        .keyboardDoneButton()
    }

    private func number(_ title: LocalizedStringKey, unit: String, text: Binding<String>, id: String) -> some View {
        FieldBox(label: title, unit: unit) {
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .accessibilityLabel(title)
                .accessibilityIdentifier(id)
        }
    }

    private func save() {
        let extra = ExtraEntry(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            quantityLabel: quantity.isEmpty ? nil : quantity, macros: macros, loggedAt: model.clock.now
        )
        day.extras.append(extra)
        try? context.save()
        model.toast = String(localized: "Écart noté, \(Format.kcal(macros.kcal))")
        dismiss()
    }
}
