import ShreddishCore
import SwiftUI

/// Onglet d'une page recette.
enum RecipeTab: Hashable, CaseIterable {
    case ingredients, steps, nutrition
}

/// Page recette (repas et recettes sauvegardées) : assiette qui se remplit des ingrédients sortis, onglets épinglés Ingrédients,
/// Étapes, Nutrition ; « Mode cuisine » en bas tant qu'il y a des étapes. Grande fenêtre (iPad) : tout à l'écran, ingrédients et
/// nutrition à gauche, étapes à droite, sans onglets.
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
    let foods: [IngredientDTO]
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
    @State private var width: CGFloat = 0
    @State private var isPastTitle = false
    @State private var turn = 0.0
    @State private var served = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isWide: Bool { width >= Theme.wideBreakpoint }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18, pinnedViews: [.sectionHeaders]) {
                plate
                header
                Section {
                    Group {
                        if isWide {
                            columns
                        } else {
                            content
                                .id(tab)
                                .transition(.opacity.combined(with: .offset(y: 8)))
                        }
                        bottom.frame(maxWidth: Theme.readableWidth).frame(maxWidth: .infinity)
                    }
                    .marketColumn(columnWidth)
                } header: {
                    if !isWide { tabBar }
                }
            }
            .padding(.bottom, 28)
        }
        .background(Theme.paper.ignoresSafeArea())
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 290 } action: { _, past in
            withAnimation(.easeOut(duration: 0.2)) { isPastTitle = past }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(isPastTitle ? .automatic : .hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(name).font(Theme.display(17, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                    .lineLimit(1).opacity(isPastTitle ? 1 : 0).accessibilityHidden(true)
            }
        }
        .modifier(CookingButton(isShown: !steps.isEmpty && (isWide || tab != .nutrition), label: cookingLabel) { cooking = true })
        .sensoryFeedback(.selection, trigger: tab)
        .fullScreenCover(isPresented: $cooking) {
            CookingModeView(steps: steps, foods: foods, title: name, start: steps.indices.first { !done.contains($0) } ?? 0) { finished in
                done.formUnion(finished)
            }
        }
    }

    private var columnWidth: CGFloat { Theme.contentWidth(in: width, columns: isWide) }

    private var cookingLabel: Text {
        done.isEmpty ? Text("Mode cuisine") : Text("Reprendre à l'étape \(min(done.count + 1, steps.count))")
    }

    // MARK: En-tête

    /// Assiette posée sur le bord du champ de couleur ; dès le premier ingrédient sorti, les autres s'effacent.
    private var plate: some View {
        let arts = FoodArt.meal(name: name, ingredients: foods, limit: 5)
        let out = Set(ready.filter(foods.indices.contains).map { FoodArt.art(for: foods[$0].name, aisle: foods[$0].aisle) })
        return StillPlate(items: StillPlate.arrange(arts, dimmed: out.isEmpty ? [] : Set(arts).subtracting(out)), side: 232, turn: turn)
            .scaleEffect(served || reduceMotion ? 1 : 0.86)
            .contentShape(Circle())
            .onTapGesture {
                guard !reduceMotion else { return }
                withAnimation(.spring(duration: 0.9, bounce: 0.25)) { turn += 360 }
            }
            .sensoryFeedback(.impact(flexibility: .soft), trigger: turn)
            .onAppear { withAnimation(.spring(duration: 0.45, bounce: 0.4)) { served = true } }
            .motion(.spring(duration: 0.4, bounce: 0.3), value: out)
            .frame(maxWidth: .infinity)
            .background(alignment: .bottom) {
                VStack(spacing: 0) {
                    type.palette.soft.padding(.top, -1400)
                    FieldEdge(palette: type.palette)
                }
                .padding(.bottom, 34)
            }
            .accessibilityHidden(true)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(subtitle)
                .font(Theme.text(.subheadline, .bold))
                .foregroundStyle(type.palette.ink)
            Text(name)
                .font(Theme.display(32, .heavy, relativeTo: .largeTitle)).tracking(-0.8)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            WrapLayout(spacing: 16) {
                fact(Format.shortDuration(minutes), "clock")
                fact(Format.cost(costEur), "euro")
                fact(Format.kcal(kcal), "flame")
            }
            VStack(spacing: 12) { top }
        }
        .marketColumn(columnWidth)
        .padding(.top, 6)
    }

    private func fact(_ value: String, _ icon: String) -> some View {
        HStack(spacing: 6) {
            Ico(icon, size: 19).foregroundStyle(Theme.muted)
            Text(verbatim: value).font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.ink)
        }
    }

    // MARK: Onglets

    private var tabBar: some View {
        SegmentBar(options: [
            .init(.ingredients, "Ingrédients", id: "recipeTab-ingredients"),
            .init(.steps, "Étapes", id: "recipeTab-steps"),
            .init(.nutrition, "Nutrition", id: "recipeTab-nutrition"),
        ], selection: $tab)
        .marketColumn()
        .padding(.vertical, 6)
        .background(Theme.paper.opacity(isPastTitle ? 0.96 : 0))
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
        HStack(alignment: .top, spacing: 36) {
            VStack(alignment: .leading, spacing: 16) {
                SectionHead("Ingrédients")
                ingredients($ready)
                SectionHead("Nutrition").padding(.top, 12)
                nutrition
            }
            .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 16) {
                SectionHead("Étapes")
                stepList
            }
            .frame(maxWidth: .infinity)
        }
        .padding(.top, 8)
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

/// « Mode cuisine » épinglé en bas de page.
private struct CookingButton: ViewModifier {
    let isShown: Bool
    let label: Text
    let action: () -> Void

    func body(content: Content) -> some View {
        content.pinnedAction {
            if isShown {
                Button(action: action) {
                    HStack(spacing: 10) {
                        FoodImage("casserole", size: 32)
                        label
                    }
                }
                .buttonStyle(.market)
                .accessibilityIdentifier("cookingMode")
            }
        }
    }
}

/// Onglet Nutrition : kcal de la portion, part de chaque macro en ligne pleine, coût.
struct RecipeNutrition: View {
    let kcal: Double
    let proteinG: Double
    let carbsG: Double
    let fatG: Double
    let costEur: Double

    var body: some View {
        let shares = Format.percentShares([proteinG * 4, carbsG * 4, fatG * 9])
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Format.number(kcal, digits: 0))
                    .font(Theme.display(52, .heavy, relativeTo: .largeTitle)).tracking(-1.5)
                    .foregroundStyle(Theme.ink)
                Text("kcal, ta portion").font(Theme.text(.body)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
            MacroShare(title: "Protéines", grams: proteinG, share: shares[0], palette: Theme.protein, delay: 0)
            MacroShare(title: "Glucides", grams: carbsG, share: shares[1], palette: Theme.carbs, delay: 0.07)
            MacroShare(title: "Lipides", grams: fatG, share: shares[2], palette: Theme.fat, delay: 0.14)
            HStack {
                Text("Coût de la portion").font(Theme.text(.body)).foregroundStyle(Theme.ink)
                Spacer()
                Text(Format.cost(costEur)).font(Theme.display(20, .heavy, relativeTo: .headline)).foregroundStyle(Theme.ink)
            }
            .padding(.horizontal, 4)
            .padding(.top, 6)
            .accessibilityElement(children: .combine)
            FrancePriceNote()
            NoteText("Valeurs Ciqual (ANSES), estimations, pas un avis médical.").padding(.horizontal, 4)
        }
    }
}

/// Macro : ligne remplie selon sa part des kcal.
private struct MacroShare: View {
    let title: LocalizedStringKey
    let grams: Double
    let share: Int
    let palette: MacroPalette
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var filled = false

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(Theme.text(.body, .bold)).foregroundStyle(palette.ink)
            Spacer(minLength: 8)
            Text(Format.grams(grams)).font(Theme.display(22, .heavy, relativeTo: .title3)).foregroundStyle(Theme.ink)
            Text(Format.percent(Double(share) / 100)).font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                .frame(minWidth: 40, alignment: .trailing)
        }
        .padding(.horizontal, 18)
        .frame(minHeight: 60)
        .background(alignment: .leading) {
            GeometryReader { box in
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(palette.soft)
                    .frame(width: filled || reduceMotion ? max(44, box.size.width * Double(share) / 100) : 44)
            }
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .marketShadow()
        .onAppear { withAnimation(.spring(duration: 0.8, bounce: 0.15).delay(delay)) { filled = true } }
        .accessibilityElement(children: .combine)
    }
}
