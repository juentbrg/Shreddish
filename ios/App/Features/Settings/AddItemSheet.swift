import ShreddishCore
import SwiftUI

/// Ajout à une liste (allergie, équipement, complément, aliment) : recherche dans les suggestions, ou nom libre.
struct AddItemSheet: View {
    let title: LocalizedStringKey
    let placeholder: LocalizedStringKey
    let suggestions: [String]
    /// Déjà dans la liste : pas reproposés.
    var added: [String] = []
    /// Dessin de l'aliment devant chaque proposition.
    var showsArt = false
    let add: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var isTyping: Bool

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var matches: [String] {
        let query = TextNormalizer.singular(query), added = Set(added.map(TextNormalizer.singular))
        let found = suggestions
            .filter { !added.contains(TextNormalizer.singular($0)) }
            .filter { query.isEmpty || TextNormalizer.singular($0).contains(query) || TextNormalizer.singular(FoodNames.label($0)).contains(query) }
        // Nom exact d'abord : « lait » avant « chocolat au lait ».
        return Array((found.filter(isExact) + found.filter { !isExact($0) }).prefix(24))
    }

    /// Même nom, dans la langue enregistrée ou affichée, au singulier comme au pluriel.
    private func isExact(_ item: String) -> Bool {
        let query = TextNormalizer.singular(trimmed)
        return !query.isEmpty && (TextNormalizer.singular(item) == query || TextNormalizer.singular(FoodNames.label(item)) == query)
    }

    /// Nom libre, sauf s'il figure déjà dans les propositions ou dans la liste.
    private var isNew: Bool { !trimmed.isEmpty && !(suggestions + added).contains(where: isExact) }

    /// Touche « OK » : le nom tapé, jamais une proposition qui ne fait que le contenir (allergie « lait », pas « lait de coco »).
    private func submit() {
        if let exact = matches.first(where: isExact) { choose(exact) } else if isNew { choose(trimmed) }
    }

    var body: some View {
        MarketSheet(title, closeLabel: "Annuler") {
            FieldBox(icon: "search") {
                TextField(placeholder, text: $query)
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit(submit)
                    .accessibilityIdentifier("addItemField")
            }
            WrapLayout(spacing: 8) {
                if isNew {
                    ChipButton(verbatim: String(localized: "Ajouter « \(trimmed) »"), isOn: true, icon: "plus") { choose(trimmed) }
                        .accessibilityIdentifier("addFreeItem")
                }
                ForEach(matches, id: \.self) { item in
                    ChipButton(verbatim: FoodNames.label(item), isOn: false, art: showsArt ? FoodArt.art(for: item) : nil) { choose(item) }
                        .accessibilityIdentifier("suggestion-\(item)")
                }
            }
        }
        .onAppear { isTyping = true }
    }

    private func choose(_ item: String) {
        add(item)
        dismiss()
    }
}

/// Allergies en pastilles : les 14 allergènes réglementaires, les ajouts libres, « Autre ».
struct AllergyPicker: View {
    @Binding var items: [String]
    @State private var isAdding = false

    private var shown: [String] {
        Suggestions.allergens + items.filter { item in !Suggestions.allergens.contains { TextNormalizer.basic($0) == TextNormalizer.basic(item) } }
    }

    /// Allergies hors des 14 familles : l'app ne connaît que leur nom.
    private var unknown: [String] { items.filter { Allergen.families(for: $0).isEmpty } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            chips
            if !unknown.isEmpty {
                NoteText("""
                    \(unknown.map(FoodNames.label).formatted(.list(type: .and))) : reconnu à son nom seulement. Vérifie les étiquettes \
                    des produits composés.
                    """)
                    .padding(.horizontal, 4)
                    .accessibilityIdentifier("freeAllergyNote")
            }
        }
    }

    private var chips: some View {
        WrapLayout(spacing: 8) {
            ForEach(shown, id: \.self) { item in
                let isOn = contains(item)
                Button { withAnimation(Motion.snappy) { toggle(item) } } label: {
                    HStack(spacing: 7) {
                        if isOn { Ico("alert", size: 17) }
                        Text(verbatim: FoodNames.label(item))
                    }
                    .font(Theme.text(.subheadline, .semibold))
                    .foregroundStyle(isOn ? Theme.radishSoft : Theme.ink)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background { Capsule().fill(isOn ? Theme.radishInk : Theme.card).marketShadow() }
                }
                .buttonStyle(SpringPressStyle())
                .accessibilityAddTraits(isOn ? .isSelected : [])
                .accessibilityIdentifier("allergy-\(item)")
            }
            Button { isAdding = true } label: {
                IconText("Autre", icon: "plus", size: 17)
                    .font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 16).frame(minHeight: 44).background(Theme.well, in: Capsule())
            }
            .buttonStyle(SpringPressStyle())
            .accessibilityIdentifier("addAllergy")
        }
        .sensoryFeedback(.selection, trigger: items)
        .sheet(isPresented: $isAdding) {
            AddItemSheet(title: "Autre allergie", placeholder: "ex. kiwi", suggestions: Suggestions.foods, added: items) { item in
                if !contains(item) { withAnimation(Motion.snappy) { items.append(item) } }
            }
        }
    }

    private func contains(_ item: String) -> Bool { items.contains { TextNormalizer.basic($0) == TextNormalizer.basic(item) } }

    private func toggle(_ item: String) {
        if contains(item) { items.removeAll { TextNormalizer.basic($0) == TextNormalizer.basic(item) } } else { items.append(item) }
    }
}
