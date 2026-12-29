import ShreddishCore
import SwiftUI

enum SupplementText {
    /// Résumé sous le nom du complément : « Chocolat · Dose de 30 g · … ».
    static func summary(_ info: SupplementInfo, name: String) -> String {
        let values = values(info, name: name)
        guard let flavor = info.flavor, !flavor.isEmpty else { return values }
        return flavor.capitalizedFirst + " · " + values
    }

    private static func values(_ info: SupplementInfo, name: String) -> String {
        switch info.resolvedKind(for: name) {
        case .macro:
            guard let serving = info.servingG else {
                return info.proteinPerServingG.map { String(localized: "\(Format.number($0)) g de protéines par dose") }
                    ?? String(localized: "Préciser les valeurs par dose")
            }
            // Abréviations traduites (P · G · L en français, P · C · F en anglais).
            var parts = [String(localized: "Dose de \(Format.number(serving)) g")]
            if let kcal = info.kcalPerServing { parts.append("\(Format.number(kcal, digits: 0)) kcal") }
            let grams = { (value: Double) in "\(Format.number(value)) g" }
            if let protein = info.proteinPerServingG { parts.append(String(localized: "P \(grams(protein))")) }
            if let carbs = info.carbsPerServingG { parts.append(String(localized: "G \(grams(carbs))")) }
            if let fat = info.fatPerServingG { parts.append(String(localized: "L \(grams(fat))")) }
            return parts.joined(separator: " · ")
        case .dose:
            guard let amount = info.doseAmount else { return String(localized: "Préciser la dose") }
            let perDay = info.dosesPerDay ?? 1
            let dose = (info.doseUnit ?? .g).amount(amount)
            return String(localized: "\(dose) par prise") + ", " + String(localized: "\(perDay) fois par jour")
        }
    }
}

extension SupplementUnit {
    /// Quantité avec son unité, accordée au nombre (« 1 gélule », « 2 gélules », « 30 g »).
    func amount(_ value: Double) -> String {
        let count = Int(value)
        guard Double(count) == value else { return "\(Format.number(value)) \(label)" }
        switch self {
        case .gelule: return String(localized: "\(count) gélules")
        case .comprime: return String(localized: "\(count) comprimés")
        case .sachet: return String(localized: "\(count) sachets")
        default: return "\(Format.number(value)) \(label)"
        }
    }

    var label: String {
        switch self {
        case .g: "g"
        case .mg: "mg"
        case .µg: "µg"
        case .ml: "ml"
        case .gelule: String(localized: "gélules")
        case .comprime: String(localized: "comprimés")
        case .sachet: String(localized: "sachets")
        }
    }
}

/// Détail d'un complément selon sa nature (spec 007), enregistré à la saisie.
struct SupplementSheet: View {
    let name: String
    let preferences: Preferences
    @Environment(\.dismiss) private var dismiss
    @State private var info = SupplementInfo()

    var body: some View {
        let kind = info.resolvedKind(for: name)
        MarketSheet(verbatim: FoodNames.label(name)) {
            SegmentBar(options: [.init(.macro, "Apporte des macros"), .init(.dose, "Dose simple")], selection: Binding(
                get: { kind }, set: { info.kind = $0 }
            ))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("supplementKind")
            if kind == .macro {
                flavor("Goût")
                HStack(spacing: 12) {
                    field("Taille d'une dose", $info.servingG, unit: "g", id: "servingSize")
                    field("Calories", $info.kcalPerServing, unit: "kcal", id: "kcalPerServing")
                }
                HStack(spacing: 12) {
                    field("Protéines", $info.proteinPerServingG, unit: "g", id: "proteinPerServing")
                    field("Glucides", $info.carbsPerServingG, unit: "g", id: "carbsPerServing")
                }
                HStack(spacing: 12) {
                    field("Lipides", $info.fatPerServingG, unit: "g", id: "fatPerServing")
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                }
                NoteText("Valeurs de l'étiquette, par dose. Calories et macros comptées, goût respecté dans les recettes.").padding(.horizontal, 4)
            } else {
                dose
                flavor("Goût, facultatif")
                NoteText("Aucune calorie, prise placée dans un repas.").padding(.horizontal, 4)
            }
        } footer: {
            Button("Retirer ce complément") {
                preferences.supplementList.removeAll { $0 == name }
                dismiss()
            }
            .buttonStyle(.market(.danger))
            .accessibilityIdentifier("removeSupplement")
        }
        .keyboardDoneButton()
        .onAppear { info = preferences.supplementInfo(for: name) }
        .onChange(of: info) { _, value in preferences.setSupplementInfo(value, for: name) }
    }

    private func flavor(_ label: LocalizedStringKey) -> some View {
        FieldBox(label: label) {
            TextField("Goût (ex. chocolat, vanille)", text: Binding(get: { info.flavor ?? "" }, set: { info.flavor = $0.isEmpty ? nil : $0 }))
                .accessibilityIdentifier("supplementFlavor")
        }
    }

    private var dose: some View {
        let unit = info.doseUnit ?? .g
        return VStack(spacing: 14) {
            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    TextField("0", value: $info.doseAmount, format: .number.precision(.fractionLength(0...2)).locale(Format.locale))
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.center)
                        .fixedSize()
                        .font(Theme.display(64, .heavy, relativeTo: .largeTitle)).tracking(-2)
                        .foregroundStyle(Theme.ink)
                        .accessibilityLabel("Par prise")
                        .accessibilityIdentifier("doseAmount")
                    Text(verbatim: unit.label).font(Theme.display(24, .bold, relativeTo: .title3)).foregroundStyle(Theme.carbs.ink)
                }
                Text("par prise").font(Theme.text(.subheadline)).foregroundStyle(Theme.carbs.ink)
            }
            .frame(maxWidth: .infinity)
            .softCard(Theme.carbs)
            WrapLayout(spacing: 8) {
                ForEach(SupplementUnit.allCases, id: \.self) { option in
                    ChipButton(verbatim: option.label, isOn: option == unit) { withAnimation(Motion.snappy) { info.doseUnit = option } }
                }
            }
            ControlRow(title: "Prises par jour") {
                MarketStepper(label: "Prises par jour", value: Binding(get: { info.dosesPerDay ?? 1 }, set: { info.dosesPerDay = $0 }), range: 1...4) {
                    "\($0)"
                }
            }
            .padding(.horizontal, 18)
            .marketCard(padding: 0)
        }
    }

    private func field(_ title: LocalizedStringKey, _ value: Binding<Double?>, unit: String, id: String) -> some View {
        FieldBox(label: title, unit: unit) {
            TextField("0", value: value, format: .number.precision(.fractionLength(0...1)).locale(Format.locale))
                .keyboardType(.decimalPad)
                .accessibilityLabel(Text(title))
                .accessibilityIdentifier(id)
        }
        .frame(maxWidth: .infinity)
    }
}
