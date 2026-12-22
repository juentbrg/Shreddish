import ShreddishCore
import SwiftUI

/// Onglet d'une page recette.
enum RecipeTab: Hashable, CaseIterable {
    case ingredients, steps, nutrition
}

/// Page recette en onglets (repas et recettes sauvegardées) : en-tête compact, onglets épinglés Ingrédients,
/// Étapes, Nutrition, une seule chose à l'écran ; « Mode cuisine » en bas tant qu'il y a des étapes. Grande fenêtre (iPad) :
/// tout à l'écran, ingrédients et nutrition à gauche, étapes à droite, sans onglets.
struct RecipePage<Top: View, Ingredients: View, Pending: View, Bottom: View>: View {
    let type: MealType
    let subtitle: String
    let name: String
    let minutes: Int
    let costEur: Double
    let kcal: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    let ingredientCount: Int
    /// Étapes rédigées ; vides : `pending` à la place.
    let steps: [String]
    @ViewBuilder var top: Top
    /// Ingrédients ; coches de la mise en place gardées par la page (onglets, rotation).
    @ViewBuilder var ingredients: (Binding<Set<Int>>) -> Ingredients
    @ViewBuilder var pending: Pending
    @ViewBuilder var bottom: Bottom

    @State private var tab: RecipeTab = .ingredients
    @State private var done: Set<Int> = []
    @State private var ready: Set<Int> = []
    @State private var cooking = false
    @State private var isWide = false
    @Namespace private var tabIndicator

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16, pinnedViews: [.sectionHeaders]) {
                header
                Section {
                    if isWide {
                        columns
                    } else {
                        content
                            .id(tab)
                            .transition(.opacity.combined(with: .offset(y: 8)))
                    }
                    bottom
                        .readableWidth()
                } header: {
                    if !isWide { tabBar }
                }
            }
            .padding(.bottom, 28)
        }
        .paperBackground(columns: true)
        .onGeometryChange(for: Bool.self) { $0.size.width >= Theme.wideBreakpoint } action: { isWide = $0 }
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if !steps.isEmpty && (isWide || tab != .nutrition) {
                Button {
                    cooking = true
                } label: {
                    Label(done.isEmpty ? "Mode cuisine" : "Reprendre à l'étape \(min(done.count + 1, steps.count))",
                        systemImage: "frying.pan.fill")
                }
                .buttonStyle(PillButtonStyle())
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .readableWidth()
                .accessibilityIdentifier("cookingMode")
            }
        }
        .sensoryFeedback(.selection, trigger: tab)
        .fullScreenCover(isPresented: $cooking) {
            CookingModeView(steps: steps, title: name, start: steps.indices.first { !done.contains($0) } ?? 0) { finished in
                done.formUnion(finished)
            }
        }
    }

    // MARK: En-tête

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                MealTile(type: type, size: 44)
                Text(subtitle)
                    .font(Theme.text(.footnote, .bold))
                    .foregroundStyle(type.tileColors.ink)
            }
            Text(name)
                .font(Theme.display(28, .heavy, relativeTo: .largeTitle))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Label(Format.shortDuration(minutes), systemImage: "timer")
                Label(Format.cost(costEur), systemImage: "eurosign")
                Label(Format.kcal(kcal), systemImage: "flame.fill")
            }
            .font(Theme.text(.subheadline, .semibold))
            .foregroundStyle(Theme.ink)
            .labelStyle(CompactLabelStyle())
            top
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }

    // MARK: Onglets

    private var tabBar: some View {
        HStack(spacing: 4) {
            tabButton(.ingredients, String(localized: "Ingrédients"), count: ingredientCount)
            tabButton(.steps, String(localized: "Étapes"), count: steps.isEmpty ? nil : steps.count)
            tabButton(.nutrition, String(localized: "Nutrition"), count: nil)
        }
        .padding(4)
        .background(Theme.card, in: Capsule())
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Theme.paper.opacity(0.96))
    }

    private func tabButton(_ value: RecipeTab, _ title: String, count: Int?) -> some View {
        let selected = tab == value
        return Button {
            withAnimation(Motion.snappy) { tab = value }
        } label: {
            // Compteur retiré plutôt que libellé coupé (grande police, allemand).
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    Text(title)
                    if let count {
                        Text("\(count)")
                            .font(Theme.text(.caption2, .bold).monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(selected ? Theme.onAccent.opacity(0.25) : Theme.line, in: Capsule())
                    }
                }
                Text(title)
            }
            .font(Theme.text(.subheadline, .semibold))
            .foregroundStyle(selected ? Theme.onAccent : Theme.ink)
            .lineLimit(1)
            // Très grandes tailles : réduit jusqu'à tenir (« Ingrédients » entier en XXL) plutôt que « Ingrédi… ».
            .minimumScaleFactor(0.35)
            // Marges internes : le texte ne touche jamais le bord de la pastille.
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background {
                // Pastille qui glisse d'un onglet à l'autre.
                if selected { Capsule().fill(Theme.accent).matchedGeometryEffect(id: "tab", in: tabIndicator) }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("recipeTab-\(value)")
    }

    // MARK: Contenu

    @ViewBuilder private var content: some View {
        switch tab {
        case .ingredients: ingredients($ready)
        case .steps: stepList
        case .nutrition: nutrition
        }
    }

    /// Ingrédients et étapes côte à côte : rien à changer d'onglet en cuisinant.
    private var columns: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                columnTitle("Ingrédients")
                ingredients($ready)
                columnTitle("Nutrition")
                nutrition
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 16) {
                columnTitle("Étapes")
                stepList
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 8)
    }

    private func columnTitle(_ title: LocalizedStringKey) -> some View {
        SectionTitle(title: title).padding(.horizontal, 20)
    }

    @ViewBuilder private var stepList: some View {
        if steps.isEmpty {
            pending
        } else {
            RecipeSteps(steps: steps, done: $done)
        }
    }

    private var nutrition: some View {
        RecipeNutrition(kcal: kcal, proteinG: proteinG, carbsG: carbsG, fatG: fatG, costEur: costEur)
    }
}

/// Icône et texte serrés.
private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.foregroundStyle(Theme.muted)
            configuration.title
        }
    }
}

/// Onglet Nutrition : kcal, répartition des macros, détail par macro, coût.
struct RecipeNutrition: View {
    let kcal: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    let costEur: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Format.number(kcal, digits: 0))
                        .font(Theme.display(40, .heavy, relativeTo: .largeTitle))
                        .monospacedDigit()
                    Text("kcal").font(Theme.text(.headline)).foregroundStyle(Theme.muted)
                }
                .foregroundStyle(Theme.ink)
                MacroSplit(proteinG: proteinG, carbsG: carbsG, fatG: fatG)
            }
            .card(padding: 18, radius: 24)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Coût de la portion").font(Theme.text(.subheadline, .semibold))
                    Spacer()
                    Text(Format.cost(costEur)).font(Theme.text(.subheadline, .bold).monospacedDigit())
                }
                .foregroundStyle(Theme.ink)
                FrancePriceNote()
            }
            .card(padding: 16, radius: 22)
            Text("Valeurs Ciqual (ANSES), estimations, pas un avis médical.")
                .font(Theme.text(.caption))
                .foregroundStyle(Theme.muted)
        }
        .padding(.horizontal, 20)
    }
}
