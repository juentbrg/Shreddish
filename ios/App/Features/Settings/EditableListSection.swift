import ShreddishCore
import SwiftUI

/// Suggestions d'autocomplétion des listes de préférences.
enum Suggestions {
    static let equipment = [
        "Micro-ondes", "Four", "Plaques de cuisson", "Airfryer", "Robot cuiseur", "Mixeur plongeant", "Blender",
        "Autocuiseur", "Cuiseur à riz", "Cuiseur vapeur", "Poêle", "Wok", "Casserole", "Plancha", "Grill",
        "Grille-pain", "Gaufrier", "Croque-monsieur", "Mijoteuse", "Robot pâtissier", "Balance de cuisine",
        "Mandoline", "Hachoir", "Boîtes de conservation",
    ]

    static let supplements = [
        "Whey", "Isolat de whey", "Caséine", "Protéine végétale", "Créatine", "Gainer", "Barres protéinées",
        "Oméga-3", "Vitamine D", "Multivitamines", "Magnésium", "Zinc", "BCAA", "Électrolytes", "Caféine",
    ]

    /// Les 14 allergènes à déclaration obligatoire dans l'UE.
    static let allergens = [
        "Gluten", "Crustacés", "Œufs", "Poisson", "Arachide", "Soja", "Lait", "Fruits à coque", "Céleri",
        "Moutarde", "Sésame", "Sulfites", "Lupin", "Mollusques",
    ]

    /// Libellés traduits des allergènes et équipements suggérés : la valeur enregistrée reste en français, comme
    /// l'attendent la vérification des allergènes et la génération ; une saisie libre s'affiche telle quelle.
    static func label(_ value: String) -> String { labels[value] ?? value }

    private static let labels: [String: String] = [
        "Gluten": String(localized: "Gluten"), "Crustacés": String(localized: "Crustacés"),
        "Œufs": String(localized: "Œufs"), "Poisson": String(localized: "Poisson"),
        "Arachide": String(localized: "Arachide"), "Soja": String(localized: "Soja"), "Lait": String(localized: "Lait"),
        "Fruits à coque": String(localized: "Fruits à coque"), "Céleri": String(localized: "Céleri"),
        "Moutarde": String(localized: "Moutarde"), "Sésame": String(localized: "Sésame"),
        "Sulfites": String(localized: "Sulfites"), "Lupin": String(localized: "Lupin"),
        "Mollusques": String(localized: "Mollusques"),
        "Micro-ondes": String(localized: "Micro-ondes"), "Four": String(localized: "Four"),
        "Plaques de cuisson": String(localized: "Plaques de cuisson"), "Airfryer": String(localized: "Airfryer"),
        "Robot cuiseur": String(localized: "Robot cuiseur"), "Mixeur plongeant": String(localized: "Mixeur plongeant"),
        "Blender": String(localized: "Blender"), "Autocuiseur": String(localized: "Autocuiseur"),
        "Cuiseur à riz": String(localized: "Cuiseur à riz"), "Cuiseur vapeur": String(localized: "Cuiseur vapeur"),
        "Poêle": String(localized: "Poêle"), "Wok": String(localized: "Wok"), "Casserole": String(localized: "Casserole"),
        "Plancha": String(localized: "Plancha"), "Grill": String(localized: "Grill"),
        "Grille-pain": String(localized: "Grille-pain"), "Gaufrier": String(localized: "Gaufrier"),
        "Croque-monsieur": String(localized: "Croque-monsieur"), "Mijoteuse": String(localized: "Mijoteuse"),
        "Robot pâtissier": String(localized: "Robot pâtissier"),
        "Balance de cuisine": String(localized: "Balance de cuisine"), "Mandoline": String(localized: "Mandoline"),
        "Hachoir": String(localized: "Hachoir"), "Boîtes de conservation": String(localized: "Boîtes de conservation"),
    ]

    static let foods = [
        "Poulet", "Dinde", "Bœuf", "Steak haché", "Porc", "Jambon", "Saumon", "Thon", "Cabillaud", "Crevettes",
        "Œufs", "Tofu", "Lentilles", "Pois chiches", "Haricots rouges", "Riz", "Pâtes", "Pommes de terre",
        "Patate douce", "Quinoa", "Semoule", "Flocons d'avoine", "Pain complet", "Brocoli", "Courgette",
        "Épinards", "Haricots verts", "Carottes", "Poivron", "Champignons", "Tomate", "Avocat", "Banane",
        "Pomme", "Fruits rouges", "Skyr", "Fromage blanc", "Yaourt grec", "Fromage", "Lait", "Beurre de cacahuète",
        "Amandes", "Chocolat noir", "Coriandre", "Oignon", "Ail", "Champignons de Paris", "Aubergine", "Chou-fleur",
    ]
}

/// Liste modifiable : ajout avec autocomplétion, suppression visible sur chaque ligne (et balayage).
struct EditableListSection: View {
    let title: String
    let placeholder: String
    @Binding var items: [String]
    let footer: String?
    var suggestions: [String] = []
    /// Libellé affiché d'une valeur enregistrée (suggestions traduites).
    var label: (String) -> String = { $0 }
    /// Sous-titre d'un élément (ex. protéines par dose).
    var detail: ((String) -> String?)?
    /// Écran de détail d'un élément (ex. préciser la dose).
    var destination: ((String) -> AnyView)?
    @State private var draft = ""

    private var matches: [String] {
        let query = TextNormalizer.singular(draft)
        let added = Set(items.map(TextNormalizer.singular))
        return suggestions
            .filter { !added.contains(TextNormalizer.singular($0)) }
            .filter { query.isEmpty || TextNormalizer.singular($0).contains(query) || TextNormalizer.singular(label($0)).contains(query) }
            .prefix(query.isEmpty ? 8 : 12)
            .map { $0 }
    }

    var body: some View {
        Section {
            ForEach(items, id: \.self) { item in
                HStack {
                    if let destination {
                        NavigationLink {
                            destination(item)
                        } label: {
                            row(item)
                        }
                        .accessibilityIdentifier("item-\(item)")
                    } else {
                        row(item)
                    }
                    DeleteRowButton(label: label(item)) { remove(item) }
                }
            }
            .onDelete { items.remove(atOffsets: $0) }
            HStack {
                TextField(placeholder, text: $draft)
                    .onSubmit { add(draft) }
                    .accessibilityIdentifier("\(title)-field")
                Button("Ajouter") { add(draft) }
                    .buttonStyle(.borderless)
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if !matches.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(matches, id: \.self) { suggestion in
                            Button {
                                add(suggestion)
                            } label: {
                                Label(label(suggestion), systemImage: "plus")
                                    .font(Theme.text(.subheadline))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.accentColor.opacity(0.12), in: Capsule())
                            }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("suggestion-\(suggestion)")
                        }
                    }
                }
            }
        } header: {
            ListHeader {
                Text(LocalizedStringKey(title))
            }
        } footer: {
            ListFooter {
                if let footer { Text(LocalizedStringKey(footer)) }
            }
        }
    }

    private func row(_ item: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(label(item))
                if let text = detail?(item) {
                    Text(text)
                        .font(Theme.text(.caption))
                        .foregroundStyle(Theme.muted)
                }
            }
            Spacer()
        }
        .contentShape(Rectangle())
    }

    private func add(_ value: String) {
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        if !items.contains(where: { TextNormalizer.basic($0) == TextNormalizer.basic(value) }) {
            items.append(value)
        }
        draft = ""
    }

    private func remove(_ item: String) {
        items.removeAll { $0 == item }
    }
}
