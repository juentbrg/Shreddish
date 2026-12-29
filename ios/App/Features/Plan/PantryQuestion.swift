import ShreddishCore
import SwiftData
import SwiftUI

/// Ingrédient à écouler saisi avant la génération.
struct PantryRow: Identifiable, Equatable {
    let id = UUID()
    var name = ""
    var quantity = ""
    var unit: MeasureUnit = .g
    /// Code Ciqual d'un reste proposé par l'application.
    var foodCode: Int?
    var pieceG: Double?
    /// Proposé par l'application (reste, repas non mangé) : coché ou décoché, jamais supprimé.
    var isSuggested = false
    var isSelected = true

    init(name: String = "", quantity: String = "", unit: MeasureUnit = .g, foodCode: Int? = nil, pieceG: Double? = nil) {
        self.name = name
        self.quantity = quantity
        self.unit = unit
        self.foodCode = foodCode
        self.pieceG = pieceG
    }

    init(_ ingredient: IngredientDTO) {
        self.init(
            // Sans séparateur de milliers : « 1000 » se relit, « 1 000 » ou « 1,000 » non.
            name: ingredient.name, quantity: String(Int(ingredient.quantity.rounded())),
            unit: ingredient.measureUnit ?? .g, foodCode: ingredient.foodCode, pieceG: ingredient.pieceG
        )
        isSuggested = true
    }

    var ingredient: IngredientDTO? {
        let name = name.trimmingCharacters(in: .whitespaces)
        let digits = quantity.filter { !$0.isWhitespace && $0 != "\u{202F}" && $0 != "\u{00A0}" }
        let value = Double(digits.replacingOccurrences(of: ",", with: "."))
        guard isSelected, !name.isEmpty, let value, value > 0 else { return nil }
        return IngredientDTO(
            name: name, quantity: value, unit: unit.rawValue, aisle: .autre, costEur: 0, pieceG: pieceG, foodCode: foodCode
        )
    }
}

/// « As-tu des ingrédients à écouler ? » : facultatif ; oui, restes proposés à cocher puis saisies libres.
struct PantryQuestion: View {
    @Binding var hasPantry: Bool
    @Binding var rows: [PantryRow]
    let suggestions: [IngredientDTO]
    var suggestionsTitle: LocalizedStringKey = "Restes de ta dernière liste"

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle(isOn: $hasPantry.animation(Motion.snappy)) {
                Text("Des ingrédients à écouler ?").font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .tint(Color(hex: 0x3B9157))
            .frame(minHeight: 44)
            .accessibilityIdentifier("hasPantry")
            if hasPantry {
                NoteText("Restes, conserves, féculents… L'IA s'en sert en priorité et ils sont déduits des courses.")
                if rows.contains(where: \.isSuggested) {
                    SectionHead(suggestionsTitle, size: 20)
                    LazyVGrid(columns: typeSize.tileColumns(spacing: 10), spacing: 10) {
                        ForEach($rows) { $row in
                            if row.isSuggested { SuggestedPantryTile(row: $row) }
                        }
                    }
                }
                ForEach($rows) { $row in
                    if !row.isSuggested { customRow($row) }
                }
                Button { withAnimation(Motion.snappy) { rows.append(PantryRow()) } } label: { IconText("Ajouter un ingrédient", icon: "plus") }
                    .buttonStyle(.market(.card))
                    .accessibilityIdentifier("addPantry")
            }
        }
        .onChange(of: hasPantry) { _, isOn in
            if isOn, rows.isEmpty { rows = suggestions.isEmpty ? [PantryRow()] : suggestions.map(PantryRow.init) }
        }
    }

    private func customRow(_ row: Binding<PantryRow>) -> some View {
        HStack(spacing: 10) {
            FoodImage(FoodArt.match(row.wrappedValue.name) ?? "panier", size: 36)
            TextField("Ingrédient", text: row.name)
                .textInputAutocapitalization(.sentences)
                .accessibilityIdentifier("pantryName")
            TextField("Qté", text: row.quantity)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 60)
                .accessibilityIdentifier("pantryQuantity")
            Picker("Unité", selection: row.unit) {
                Text("g").tag(MeasureUnit.g)
                Text("ml").tag(MeasureUnit.ml)
                Text("pièce").tag(MeasureUnit.piece)
            }
            .labelsHidden()
            .tint(Theme.ink)
            .fixedSize()
            RoundButton("Retirer", icon: "x", kind: .clear, tint: Theme.muted) {
                withAnimation(Motion.snappy) { rows.removeAll { $0.id == row.wrappedValue.id } }
            }
            .padding(.horizontal, -8)
        }
        .font(Theme.text(.body))
        .frame(minHeight: 44)
        .marketCard(padding: 10, radius: 27)
    }
}

/// Reste proposé : case à cocher, nom et quantité modifiable. Décoché, il reste en place, grisé.
private struct SuggestedPantryTile: View {
    @Binding var row: PantryRow

    /// Teinte stable, tirée du nom.
    private var palette: MacroPalette {
        [Theme.leaf, Theme.action, Theme.budget, Theme.fat, Theme.plum][row.name.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 5]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button { row.isSelected.toggle() } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        FoodImage(FoodArt.match(row.name) ?? "panier", size: 48)
                        Spacer(minLength: 0)
                        CheckCircle(isOn: row.isSelected)
                    }
                    Text(row.name).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.name)
            .accessibilityAddTraits(row.isSelected ? .isSelected : [])
            .accessibilityHint("Coché : utilisé en priorité.")
            .accessibilityIdentifier("pantrySuggestion")
            HStack(spacing: 4) {
                TextField("Qté", text: $row.quantity)
                    .keyboardType(.decimalPad)
                    .fixedSize()
                    .disabled(!row.isSelected)
                    .accessibilityLabel("Quantité de \(row.name)")
                Text(row.unit == .piece ? String(localized: "pièce") : row.unit.rawValue)
            }
            .font(Theme.text(.body, .bold))
            .foregroundStyle(palette.ink)
            .frame(minHeight: 32)
        }
        .padding(14)
        .background(row.isSelected ? palette.soft : Theme.card.opacity(0.6), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .opacity(row.isSelected ? 1 : 0.7)
        .sensoryFeedback(.selection, trigger: row.isSelected)
    }
}
