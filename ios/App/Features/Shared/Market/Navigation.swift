import ShreddishCore
import SwiftData
import SwiftUI

extension AppModel.Tab {
    var title: LocalizedStringKey {
        switch self {
        case .meals: "Repas"
        case .shopping: "Courses"
        case .recipes: "Recettes"
        case .tracking: "Suivi"
        }
    }

    /// Dessin du marché, le même que sur les pages.
    var art: String {
        switch self {
        case .meals: "avoine"
        case .shopping: "panier"
        case .recipes: "casserole"
        case .tracking: "balance"
        }
    }

    /// Couleur de la page, sous l'onglet choisi.
    var palette: MacroPalette {
        switch self {
        case .meals: Theme.carbs
        case .shopping: Theme.action
        case .recipes: Theme.budget
        case .tracking: Theme.leaf
        }
    }

    var id: String {
        switch self {
        case .meals: "tab-meals"
        case .shopping: "tab-shopping"
        case .recipes: "tab-recipes"
        case .tracking: "tab-tracking"
        }
    }
}

/// Bas d'une page racine : panier des courses, puis barre flottante. Le contenu se fond dans le papier avant de les atteindre :
/// rien ne se lit derrière ni entre eux. Grande fenêtre : onglets dans la barre latérale, le panier reste seul.
struct MarketDock: ViewModifier {
    var accessory: AnyView?
    @Environment(\.hasSideRail) private var hasSideRail

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            if hasSideRail {
                accessory
            } else {
                VStack(spacing: 0) {
                    accessory
                    MarketTabBar().padding(.horizontal, 14).padding(.bottom, 2)
                }
                .frame(maxWidth: .infinity)
                .background { veil }
            }
        }
    }

    /// Fondu au-dessus, papier plein jusqu'au bas de l'écran.
    private var veil: some View {
        VStack(spacing: 0) {
            LinearGradient(colors: [Theme.paper.opacity(0), Theme.paper], startPoint: .top, endPoint: .bottom).frame(height: 28)
                .allowsHitTesting(false)
            Theme.paper
        }
        .padding(.top, -28)
        .ignoresSafeArea(edges: .bottom)
    }
}

/// Barre flottante : quatre onglets dessinés, pastille de la couleur de la page qui glisse, bouton rond « + ».
struct MarketTabBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Onglet montré par la pastille : part de l'onglet précédent à l'arrivée sur la page.
    @State private var shown: AppModel.Tab?

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 0) {
                ForEach(AppModel.Tab.allCases, id: \.self) { tab in TabButton(tab: tab, isOn: tab == current) }
            }
            .background {
                GeometryReader { proxy in
                    let width = proxy.size.width / CGFloat(AppModel.Tab.allCases.count)
                    Capsule()
                        .fill(current.palette.soft)
                        .frame(width: width)
                        .offset(x: width * CGFloat(AppModel.Tab.allCases.firstIndex(of: current) ?? 0))
                }
            }
            .padding(5)
            .frame(maxWidth: 440)
            .background(Capsule().fill(Theme.card).floatingShadow())
            AddButton()
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabBar")
        .onAppear {
            shown = model.previousTab
            slide(to: model.selectedTab)
        }
        .onChange(of: model.selectedTab) { _, tab in slide(to: tab) }
    }

    private var current: AppModel.Tab { shown ?? model.selectedTab }

    private func slide(to tab: AppModel.Tab) {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.3)) { shown = tab }
    }
}

private struct TabButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let tab: AppModel.Tab
    let isOn: Bool
    var isVertical = false

    var body: some View {
        Button {
            model.select(tab)
        } label: {
            VStack(spacing: isVertical ? 6 : 2) {
                FoodImage(tab.art, size: isVertical ? 36 : 30)
                    .scaleEffect(isOn ? 1.14 : 0.94, anchor: .bottom)
                    .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.5), value: isOn)
                Text(tab.title)
                    .font(Theme.text(.caption2, isOn ? .bold : .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    // « Mahlzeiten » en grande police : dans l'arrondi de la pastille.
                    .padding(.horizontal, isVertical ? 4 : 6)
            }
            .foregroundStyle(isOn ? tab.palette.ink : Theme.muted)
            .frame(maxWidth: .infinity, minHeight: isVertical ? 80 : 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(SpringPressStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(tab.id)
        .sensoryFeedback(.selection, trigger: isOn) { _, new in new }
    }
}

/// Bouton « + » : ouvre pesée, eau, écart, planification, recette.
private struct AddButton: View {
    @Environment(AppModel.self) private var model
    var side: CGFloat = 64

    var body: some View {
        Button { model.isAddMenuOpen = true } label: {
            Ico("plus", size: 26)
                .foregroundStyle(Theme.onAccent)
                .frame(width: side, height: side)
                .background(Circle().fill(Theme.accent).floatingShadow())
                .contentShape(Circle())
        }
        .buttonStyle(SpringPressStyle())
        .accessibilityLabel("Ajouter")
        .accessibilityIdentifier("addMenu")
    }
}

/// Barre latérale des grandes fenêtres (iPad) : onglets, « + », profil.
struct MarketSideRail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 10) {
            VStack(spacing: 10) {
                ForEach(AppModel.Tab.allCases, id: \.self) { tab in
                    TabButton(tab: tab, isOn: tab == model.selectedTab, isVertical: true)
                }
            }
            .background {
                GeometryReader { proxy in
                    let height = (proxy.size.height + 10) / CGFloat(AppModel.Tab.allCases.count)
                    RoundedRectangle(cornerRadius: 34, style: .continuous)
                        .fill(model.selectedTab.palette.soft)
                        .frame(height: height - 10)
                        .offset(y: height * CGFloat(AppModel.Tab.allCases.firstIndex(of: model.selectedTab) ?? 0))
                        .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.3), value: model.selectedTab)
                }
            }
            Spacer(minLength: 0)
            AddButton(side: 76)
            Button { model.profileRequested += 1 } label: {
                Ico("user", size: 24).foregroundStyle(Theme.ink)
                    .frame(width: 76, height: 64)
                    .background(Theme.well, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            }
            .buttonStyle(SpringPressStyle())
            .accessibilityLabel("Profil et réglages")
            .accessibilityIdentifier("openProfile")
        }
        .padding(12)
        .frame(width: 100)
        .background(RoundedRectangle(cornerRadius: 46, style: .continuous).fill(Theme.card).floatingShadow())
        .padding(.leading, 20)
        .padding(.vertical, 16)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabBar")
    }
}

/// Saisie demandée par le bouton « + ».
enum QuickAction: String, Identifiable, CaseIterable {
    case recipe, plan, weigh, water, extra
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .recipe: "Recette"
        case .plan: "Planifier"
        case .weigh: "Pesée"
        case .water: "Verre d'eau"
        case .extra: "Écart"
        }
    }

    var art: String {
        switch self {
        case .recipe: "toque"
        case .plan: "panier"
        case .weigh: "balance"
        case .water: "eau"
        case .extra: "chocolat"
        }
    }

    var palette: MacroPalette {
        switch self {
        case .recipe: Theme.leaf
        case .plan: Theme.budget
        case .weigh: Theme.action
        case .water: Theme.fat
        case .extra: Theme.protein
        }
    }
}

/// Menu du bouton « + » : pastilles colorées qui montent une à une.
struct AddMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.hasSideRail) private var hasSideRail
    let run: (QuickAction) -> Void
    @State private var isOpen = false

    private var actions: [QuickAction] {
        QuickAction.allCases.filter {
            switch $0 {
            case .water: model.hydration.settings.enabled
            case .plan: model.hasAPIKey && !model.isBusy
            default: true
            }
        }
    }

    var body: some View {
        ZStack(alignment: hasSideRail ? .bottomLeading : .bottomTrailing) {
            Theme.paper.opacity(isOpen ? 0.9 : 0)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            VStack(alignment: hasSideRail ? .leading : .trailing, spacing: 12) {
                ForEach(Array(actions.enumerated()), id: \.element) { index, action in
                    Button {
                        close()
                        run(action)
                    } label: {
                        HStack(spacing: 14) {
                            Text(action.title)
                                .font(Theme.display(20, .bold, relativeTo: .headline))
                                .foregroundStyle(Theme.ink)
                            FoodImage(action.art, size: 42)
                                .frame(width: 56, height: 56)
                                .background(action.palette.bar.opacity(0.3), in: Circle())
                        }
                        .padding(.leading, 24)
                        .padding(.trailing, 10)
                        .frame(minHeight: 76)
                        .background(action.palette.soft, in: Capsule())
                    }
                    .buttonStyle(SpringPressStyle())
                    .accessibilityIdentifier("add-\(action.rawValue)")
                    .offset(y: isOpen || reduceMotion ? 0 : 60)
                    .opacity(isOpen ? 1 : 0)
                    .animation(
                        reduceMotion ? .easeOut(duration: 0.15)
                            : .spring(duration: 0.45, bounce: 0.35).delay(isOpen ? Double(actions.count - 1 - index) * 0.045 : 0),
                        value: isOpen
                    )
                }
                Button(action: close) {
                    Ico("plus", size: 26)
                        .foregroundStyle(Theme.paper)
                        .rotationEffect(.degrees(isOpen ? 45 : 0))
                        .frame(width: 64, height: 64)
                        .background(Theme.ink, in: Circle())
                }
                .buttonStyle(SpringPressStyle())
                .accessibilityLabel("Fermer")
                .padding(.top, 10)
            }
            .padding(.trailing, hasSideRail ? 0 : 14)
            .padding(.leading, hasSideRail ? 38 : 0)
            .padding(.bottom, hasSideRail ? 96 : 2)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0.2), value: isOpen)
        .onAppear { isOpen = true }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .sensoryFeedback(.impact(weight: .light), trigger: isOpen) { _, new in new }
    }

    private func close() {
        isOpen = false
        Task {
            try? await Task.sleep(for: .milliseconds(220))
            model.isAddMenuOpen = false
        }
    }
}

/// Mot bref en haut de l'écran, qui s'efface seul (« Un verre ajouté, 250 ml »).
struct ToastView: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(Theme.text(.body, .semibold))
            .foregroundStyle(Theme.paper)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.ink).floatingShadow())
            .padding(.horizontal, 40)
            .padding(.top, 8)
            .accessibilityIdentifier("toast")
    }
}
