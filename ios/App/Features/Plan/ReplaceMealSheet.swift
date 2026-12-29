import ShreddishCore
import SwiftData
import SwiftUI

/// « Une envie particulière ? » (spec 014, FR-1410 et FR-1411) : envies tirées d'une liste fermée par autocomplétion,
/// puis autre idée de l'IA ; ou recette sauvegardée placée sans IA. `type` : moment du repas remplacé (valeur, le repas
/// est supprimé ensuite). `replace` et `pick` sont appelés feuille fermée.
struct ReplaceMealSheet: View {
    let mealName: String
    let type: MealType
    let preferences: Preferences?
    let replace: ([Craving]) -> Void
    let pick: (SavedRecipe) -> Void
    @Query(sort: \SavedRecipe.savedAt, order: .reverse) private var recipes: [SavedRecipe]
    @State private var query = ""
    @State private var picked: [Craving] = []
    @State private var showsAll = false
    @Environment(\.dismiss) private var dismiss

    /// Envies montrées d'emblée, les autres par la recherche ou « Voir tout ».
    private static let first: [Craving] = [
        .spicy, .quick, .asian, .italian, .fresh, .oven, .fish, .vegetarian, .comforting, .light, .cheese, .noCooking,
    ]

    var body: some View {
        MarketSheet(
            "Une envie particulière ?", subtitle: String(localized: "« \(mealName) » et sa recette seront remplacés."), closeLabel: "Annuler"
        ) {
            FieldBox(icon: "search") {
                TextField("Épicé, asiatique, rapide…", text: $query)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { if let craving = shown.first, !query.isEmpty { toggle(craving) } }
                    .accessibilityIdentifier("cravingField")
                if !query.isEmpty { RoundButton("Effacer", icon: "x", kind: .clear, tint: Theme.muted) { query = "" }.padding(.trailing, -12) }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
                ForEach(shown, id: \.self) { craving in
                    CravingTile(craving: craving, isOn: picked.contains(craving)) { toggle(craving) }
                        .disabled(picked.count >= Craving.maxPicked && !picked.contains(craving))
                }
            }
            .animation(Motion.snappy, value: shown)
            if shown.isEmpty { NoteText("Aucune envie à ce nom.").frame(maxWidth: .infinity) }
            if query.isEmpty, !showsAll {
                Button("Voir tout") { withAnimation(Motion.snappy) { showsAll = true } }
                    .buttonStyle(.market(.calm, small: true))
            }
            savedRecipes
        } footer: {
            Button {
                dismiss()
                replace(picked)
            } label: {
                IconText(picked.isEmpty ? "Autre idée, au hasard" : "Trouver une idée", icon: "swap")
            }
            .buttonStyle(.market)
            .accessibilityIdentifier("replaceWithIdea")
        }
        .sensoryFeedback(.selection, trigger: picked)
    }

    @ViewBuilder private var savedRecipes: some View {
        let allowed = recipes.filter { CravingText.allowed($0.dto, preferences: preferences) }
        let sorted = allowed.filter { $0.type == type } + allowed.filter { $0.type != type }
        if !sorted.isEmpty {
            SectionHead("Ou une de tes recettes").padding(.top, 10)
            NoteText("Sans IA, quantités ajustées à ce qu'il te reste à manger ce jour-là.").padding(.horizontal, 4)
            RowCard {
                ForEach(sorted) { recipe in
                    Button {
                        dismiss()
                        pick(recipe)
                    } label: {
                        MarketRow(title: Text(recipe.name), detail: "\(recipe.type.label) · \(Format.kcal(recipe.kcal))") {
                            MealArtTile(type: recipe.type, arts: recipe.arts(2), size: 52)
                        } trailing: { RowChevron() }
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("chooseRecipe")
                }
            }
        }
    }

    /// Envies compatibles avec les régimes et aliments bannis : choisies d'abord gardées en place, puis filtrées par le texte tapé
    /// (accents et casse ignorés).
    private var shown: [Craving] {
        let diets = preferences?.diets ?? [], excluded = preferences?.excludedFoods ?? []
        let allowed = Craving.allCases.filter { $0.allowed(diets: diets, excluded: excluded) }
        let typed = TextNormalizer.basic(query)
        guard typed.isEmpty else {
            return allowed.map { ($0, TextNormalizer.basic(CravingText.label($0))) }
                .filter { $0.1.contains(typed) }
                .sorted { ($0.1.hasPrefix(typed) ? 0 : 1, $0.1) < ($1.1.hasPrefix(typed) ? 0 : 1, $1.1) }
                .map(\.0)
        }
        let start = Self.first.filter(allowed.contains)
        return start + allowed.filter { !start.contains($0) && (showsAll || picked.contains($0)) }
    }

    private func toggle(_ craving: Craving) {
        withAnimation(Motion.snappy) {
            if let index = picked.firstIndex(of: craving) {
                picked.remove(at: index)
            } else if picked.count < Craving.maxPicked {
                picked.append(craving)
                query = ""
            }
        }
    }
}

/// Envie : dessin et nom, cerclée une fois choisie.
private struct CravingTile: View {
    let craving: Craving
    let isOn: Bool
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                FoodImage(CravingText.art(craving), size: 42)
                Text(CravingText.label(craving)).font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, minHeight: 92)
            .background(isOn ? Theme.action.soft : Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Theme.action.ink, lineWidth: isOn ? 2.5 : 0))
            .marketShadow()
            .opacity(isEnabled ? 1 : 0.5)
        }
        .buttonStyle(SpringPressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("craving-\(craving.rawValue)")
    }
}

/// Textes des envies et filtre des recettes proposées.
enum CravingText {
    static func label(_ craving: Craving) -> String {
        labels[craving] ?? craving.rawValue
    }

    static func art(_ craving: Craving) -> String { arts[craving] ?? "plat" }

    private static let arts: [Craving: String] = [
        .spicy: "epices", .quick: "oeuf", .comforting: "casserole", .light: "courgette", .fresh: "citron", .crunchy: "radis",
        .creamy: "avocat", .noCooking: "salade", .onePot: "casserole", .oven: "patate", .grilled: "saucisse", .soup: "soupe",
        .salad: "salade", .pasta: "pates", .rice: "riz", .potatoes: "patate", .eggs: "oeufs", .fish: "saumon", .chicken: "poulet",
        .beef: "boeuf", .pork: "porc", .vegetarian: "lentilles", .legumes: "haricots", .cheese: "fromage", .sweet: "fraise",
        .asian: "riz", .italian: "pizza", .mexican: "tortilla", .indian: "poischiche", .mediterranean: "tomate", .oriental: "semoule",
        .french: "croissant",
    ]

    private static var labels: [Craving: String] {
        [
        .spicy: String(localized: "Épicé"),
        .quick: String(localized: "Rapide"),
        .comforting: String(localized: "Réconfortant"),
        .light: String(localized: "Léger"),
        .fresh: String(localized: "Frais"),
        .crunchy: String(localized: "Croquant"),
        .creamy: String(localized: "Crémeux"),
        .noCooking: String(localized: "Sans cuisson"),
        .onePot: String(localized: "Tout en une casserole"),
        .oven: String(localized: "Au four"),
        .grilled: String(localized: "Grillé"),
        .soup: String(localized: "Soupe"),
        .salad: String(localized: "Salade"),
        .pasta: String(localized: "Pâtes"),
        .rice: String(localized: "Riz"),
        .potatoes: String(localized: "Pommes de terre"),
        .eggs: String(localized: "Œufs"),
        .fish: String(localized: "Poisson"),
        .chicken: String(localized: "Poulet"),
        .beef: String(localized: "Bœuf"),
        .pork: String(localized: "Porc"),
        .vegetarian: String(localized: "Végétarien"),
        .legumes: String(localized: "Légumineuses"),
        .cheese: String(localized: "Fromage"),
        .sweet: String(localized: "Sucré"),
        .asian: String(localized: "Asiatique"),
        .italian: String(localized: "Italien"),
        .mexican: String(localized: "Mexicain"),
        .indian: String(localized: "Indien"),
        .mediterranean: String(localized: "Méditerranéen"),
        .oriental: String(localized: "Oriental"),
        .french: String(localized: "Cuisine française"),
        ]
    }

    /// Ni allergie du foyer, ni régime enfreint, ni aliment banni.
    static func allowed(_ meal: MealDTO, preferences: Preferences?) -> Bool {
        guard let preferences else { return true }
        return AllergyGuard.conflict(in: meal, preferences: preferences) == nil
            && Diet.violation(in: meal, diets: preferences.diets) == nil
            && AIOutputValidator.excludedFood(in: meal, excluded: preferences.excludedFoods) == nil
    }
}
