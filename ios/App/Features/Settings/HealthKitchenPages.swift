import ShreddishCore
import SwiftUI

/// Santé : régimes cumulables (spec 017, FR-1703), allergies, compléments possédés (spec 004, FR-301).
struct HealthPreferencesPage: View {
    @Environment(AppModel.self) private var model
    @Bindable var preferences: Preferences
    @State private var isAdding = false
    @State private var editing: Supplement?

    private struct Supplement: Identifiable {
        let name: String
        var id: String { name }
    }

    var body: some View {
        SubPage("Santé", palette: Theme.action, spacing: 28) {
            section("Régime", note: String(localized: "Cumulables")) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
                    ForEach([Diet.vegetarian, .vegan, .pescatarian, .halal, .kosher, .glutenFree, .lactoseFree], id: \.self) { tile($0) }
                }
                NoteText("Respectés dans chaque ingrédient, comme les allergies.").padding(.horizontal, 4)
            }
            section("Allergies") {
                AllergyPicker(items: Binding(get: { preferences.allergyList }, set: { preferences.allergyList = $0 }))
                NoteText("Vérifiées sur chaque repas : ingrédients, recette, produits scannés. Vérifie toujours les étiquettes.")
                    .padding(.horizontal, 4)
                if model.cloud.isEnabled {
                    NoteText("Elles ne passent pas par iCloud : note-les aussi sur tes autres appareils.").padding(.horizontal, 4)
                }
            }
            section("Compléments") {
                if !preferences.supplementList.isEmpty {
                    RowCard {
                        ForEach(preferences.supplementList, id: \.self) { name in
                            Button { editing = Supplement(name: name) } label: { supplement(name) }
                                .buttonStyle(PressableStyle())
                                .accessibilityIdentifier("item-\(name)")
                        }
                    }
                }
                Button { isAdding = true } label: { IconText("Ajouter un complément", icon: "plus") }
                    .buttonStyle(.market(.card))
                    .accessibilityIdentifier("addSupplement")
                NoteText("Comptés à 0 €, hors liste de courses.").padding(.horizontal, 4)
            }
        }
        .sheet(isPresented: $isAdding) {
            AddItemSheet(
                title: "Ajouter un complément", placeholder: "ex. whey", suggestions: Suggestions.supplements, added: preferences.supplementList
            ) { name in
                withAnimation(Motion.snappy) { preferences.supplementList.append(name) }
                Task {
                    // Valeurs à préciser dans la foulée, une fois la feuille d'ajout partie.
                    try? await Task.sleep(for: .milliseconds(400))
                    editing = Supplement(name: name)
                }
            }
        }
        .sheet(item: $editing) { SupplementSheet(name: $0.name, preferences: preferences) }
    }

    private func section(_ title: LocalizedStringKey, note: String = "", @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead(title, note: note)
            content()
        }
    }

    private func tile(_ diet: Diet) -> some View {
        let isOn = preferences.diets.contains(diet)
        return Button {
            withAnimation(Motion.snappy) {
                var diets = preferences.diets.filter { $0 != diet }
                if !isOn { diets.append(diet) }
                preferences.diets = Diet.allCases.filter(diets.contains)
            }
        } label: { ChoiceTile(title: diet.label, art: diet.art, isOn: isOn, palette: Theme.leaf) }
            .buttonStyle(SpringPressStyle())
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityIdentifier("diet-\(diet.rawValue)")
    }

    private func supplement(_ name: String) -> some View {
        let info = preferences.supplementInfo(for: name), isMacro = info.resolvedKind(for: name) == .macro
        return MarketRow(title: Text(verbatim: FoodNames.label(name)), detail: SupplementText.summary(info, name: name)) {
            ArtTile(glyph: .icon(isMacro ? "box" : "bolt"), palette: isMacro ? Theme.plum : Theme.carbs)
        } trailing: { RowChevron() }
    }
}

private extension Diet {
    var art: String {
        switch self {
        case .vegetarian: "epinard"
        case .vegan: "lentilles"
        case .pescatarian: "saumon"
        case .halal: "boeuf"
        case .kosher: "poulet"
        case .glutenFree: "pain"
        case .lactoseFree: "skyr"
        }
    }
}

/// Tuile à activer : dessin éventuel, nom, cadre quand elle est choisie.
struct ChoiceTile: View {
    let title: String
    var art: String?
    let isOn: Bool
    let palette: MacroPalette

    var body: some View {
        VStack(spacing: 6) {
            if let art { FoodImage(art, size: 46) }
            Text(verbatim: title).font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                // Trois par ligne : « Pescétarien » entier.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: art == nil ? 72 : 108)
        .background { RoundedRectangle(cornerRadius: 24, style: .continuous).fill(isOn ? palette.soft : Theme.card).marketShadow() }
        .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(palette.ink, lineWidth: isOn ? 2.5 : 0) }
    }
}

/// Cuisine : batch cooking, équipement, disponibilité des ingrédients (FR-205).
struct KitchenPage: View {
    @Bindable var preferences: Preferences
    @State private var isAdding = false

    /// Toujours supposés présents.
    private static let basics = ["Plaques de cuisson", "Casserole", "Poêle", "Four"]
    private static let common = ["Airfryer", "Micro-ondes", "Mixeur plongeant", "Autocuiseur", "Cuiseur vapeur", "Gaufrier", "Grill"]

    static func owned(_ preferences: Preferences) -> [String] {
        basics + preferences.equipment.filter { item in !basics.contains { TextNormalizer.basic($0) == TextNormalizer.basic(item) } }
    }

    private var extras: [String] {
        Self.common + preferences.equipment.filter { item in
            !(Self.common + Self.basics).contains { TextNormalizer.basic($0) == TextNormalizer.basic(item) }
        }
    }

    var body: some View {
        SubPage("Cuisine", palette: Theme.plum, art: "casserole", spacing: 28) {
            HStack(spacing: 14) {
                FoodImage("casserole", size: 48)
                ToggleRow(title: "Batch cooking", detail: "Une session prépare plusieurs repas", isOn: $preferences.batchCooking)
                    .accessibilityIdentifier("batchCookingToggle")
            }
            .padding(.vertical, -6)
            .marketCard()
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("Équipement")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
                    ForEach(Self.basics, id: \.self) { item in
                        ChoiceTile(title: FoodNames.label(item), isOn: true, palette: Theme.plum)
                            .accessibilityElement(children: .combine)
                            .accessibilityValue("Inclus")
                    }
                    ForEach(extras, id: \.self) { tile($0) }
                    Button { isAdding = true } label: {
                        IconText("Autre", icon: "plus", size: 18).font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 72)
                            .overlay {
                                RoundedRectangle(cornerRadius: 24, style: .continuous)
                                    .strokeBorder(Theme.muted.opacity(0.6), style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    .buttonStyle(SpringPressStyle())
                    .accessibilityIdentifier("addEquipment")
                }
                NoteText("Plaques, casserole, poêle et four inclus.").padding(.horizontal, 4)
            }
            .sensoryFeedback(.selection, trigger: preferences.equipment)
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("Où trouver les ingrédients")
                RowCard {
                    ForEach(IngredientAvailability.allCases, id: \.self) { option in
                        OptionRow(title: Text(verbatim: option.label), detail: option.detail, isOn: preferences.availability == option) {
                            withAnimation(Motion.snappy) { preferences.availability = option }
                        }
                        .accessibilityIdentifier("availability-\(option.rawValue)")
                    }
                }
            }
        }
        .sheet(isPresented: $isAdding) {
            AddItemSheet(
                title: "Autre équipement", placeholder: "ex. airfryer", suggestions: Suggestions.equipment, added: Self.owned(preferences)
            ) { item in withAnimation(Motion.snappy) { preferences.equipment.append(item) } }
        }
    }

    private func tile(_ item: String) -> some View {
        let key = TextNormalizer.basic(item), isOn = preferences.equipment.contains { TextNormalizer.basic($0) == key }
        return Button {
            withAnimation(Motion.snappy) {
                if isOn { preferences.equipment.removeAll { TextNormalizer.basic($0) == key } } else { preferences.equipment.append(item) }
            }
        } label: { ChoiceTile(title: FoodNames.label(item), isOn: isOn, palette: Theme.plum) }
            .buttonStyle(SpringPressStyle())
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityIdentifier("equipment-\(item)")
    }
}
