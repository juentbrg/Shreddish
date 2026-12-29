import ShreddishCore
import SwiftData
import SwiftUI

/// Étal d'un rayon : bande de sa couleur aux festons ronds, articles à toucher.
struct AisleStall: View {
    let aisle: Aisle
    let items: [ShoppingItem]
    let hacks: [String: PlanHacks.Use]
    let toggle: (ShoppingItem, CGRect) -> Void
    let showActions: (ShoppingItem) -> Void

    var body: some View {
        let sorted = items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        VStack(alignment: .leading, spacing: 0) {
            VStack(spacing: 0) {
                aisle.dotColor.frame(height: 11)
                Scallops(pitch: 26).fill(aisle.dotColor).frame(height: 10)
            }
            .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline) {
                Text(aisle.label)
                    .font(Theme.display(21, .bold, relativeTo: .title3))
                    .tracking(-0.4)
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                Text("\(items.filter(\.isChecked).count) sur \(items.count)")
                    .font(Theme.text(.footnote)).foregroundStyle(Theme.muted).monospacedDigit()
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 2)
            VStack(spacing: 0) {
                ForEach(sorted) { item in
                    ShoppingRow(item: item, hacks: hacks, toggle: { toggle(item, $0) }, showActions: { showActions(item) })
                    if item.persistentModelID != sorted.last?.persistentModelID {
                        Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 58)
                    }
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 14)
            .padding(.bottom, 8)
        }
        .background(Theme.card)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .marketShadow()
    }
}

/// Cadre d'un dessin à l'écran, relu au toucher sans redessiner la ligne à chaque défilement.
@MainActor
final class FrameBox {
    var frame = CGRect.zero
}

struct ShoppingRow: View {
    let item: ShoppingItem
    /// Achats malins du planning (spec 027, FR-2718).
    var hacks: [String: PlanHacks.Use] = [:]
    /// Cadre du dessin, d'où l'article s'envole.
    let toggle: (CGRect) -> Void
    let showActions: () -> Void
    /// Foyer : riz des restes prévus en quantités du foyer.
    @Query private var members: [HouseholdMember]
    @State private var isOpen = false
    @State private var art = FrameBox()
    /// Appui long : le relâchement ne coche pas l'article.
    @State private var isHeld = false

    var body: some View {
        let packing = item.packing
        let notes = notes(packing)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                Button {
                    if isHeld { isHeld = false } else { toggle(art.frame) }
                } label: { label(packing, notes: notes) }
                    .buttonStyle(PressableStyle())
                    .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                        isHeld = true
                        showActions()
                        Task {
                            try? await Task.sleep(for: .seconds(1))
                            isHeld = false
                        }
                    })
                    .accessibilityAddTraits(item.isChecked ? .isSelected : [])
                    .accessibilityAction(named: "Autres actions", showActions)
                    .accessibilityIdentifier("shopping-\(item.key)")
                if notes.contains(where: { $0.detail != nil }) {
                    Button { withAnimation(Motion.snappy) { isOpen.toggle() } } label: {
                        Ico("down", size: 18)
                            .foregroundStyle(Theme.muted)
                            .rotationEffect(.degrees(isOpen ? 180 : 0))
                            .frame(width: 40, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressableStyle())
                    .padding(.trailing, -12)
                    .accessibilityLabel(isOpen ? "Replier le conseil" : "Lire le conseil")
                    .accessibilityIdentifier("shoppingTip-\(item.key)")
                }
            }
            if isOpen {
                ForEach(notes.compactMap(\.detail), id: \.self) { detail in
                    Text(verbatim: detail)
                        .font(Theme.text(.footnote))
                        .foregroundStyle(Theme.budget.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.budget.soft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .padding(.leading, 58)
                        .padding(.bottom, 10)
                }
                .transition(.opacity)
                .accessibilityIdentifier("shoppingTipText")
            }
        }
        .sensoryFeedback(.selection, trigger: item.isChecked)
    }

    private func label(_ packing: Packing, notes: [ShoppingNote]) -> some View {
        HStack(alignment: .top, spacing: 12) {
            FoodImage(FoodArt.art(for: item.name), size: 46)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { art.frame = $0 }
                .overlay(alignment: .bottomTrailing) { CheckCircle(isOn: item.isChecked, side: 24).offset(x: 7, y: 5) }
            VStack(alignment: .leading, spacing: 1) {
                // Ligne 1 : produit et prix ; ligne 2 : paquets et reste, sur toute la largeur.
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(FoodNames.label(item.name))
                        .font(Theme.text(.body, .semibold))
                        .strikethrough(item.isChecked)
                        .foregroundStyle(Theme.ink)
                    Spacer(minLength: 0)
                    Text(item.totalQuantity > 0 ? Format.cost(item.costEUR) : String(localized: "Déjà chez toi"))
                        .font(Theme.text(.subheadline, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                }
                if item.totalQuantity > 0 {
                    Text(Format.packing(packing, quantity: item.totalQuantity, unit: item.unit))
                        .foregroundStyle(Theme.muted).monospacedDigit()
                }
                ForEach(notes) { note in
                    Text(verbatim: note.text).foregroundStyle(note.isUrgent ? Theme.tomatoInk : Theme.muted)
                }
            }
            .font(Theme.text(.footnote))
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .opacity(item.isChecked ? 0.55 : 1)
        }
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
        .contentShape(Rectangle())
    }

    /// Conseils de la ligne : une phrase courte, le détail à dérouler.
    private func notes(_ packing: Packing) -> [ShoppingNote] {
        var notes: [ShoppingNote] = []
        let isBought = item.totalQuantity > 0
        if isBought, let smartBuy = item.smartBuy(hacks) {
            let prep = SmartBuyText.prep(smartBuy)
            notes.append(item.replacesOriginal(hacks)
                ? ShoppingNote(
                    text: String(localized: "Au lieu de : \(FoodNames.label(smartBuy.original.label))"), detail: prep.isEmpty ? nil : prep
                )
                : ShoppingNote(text: prep))
        }
        let tip = isBought ? breadTip(packing) : nil
        if packing.leftover >= (item.unit == .piece ? 1 : 10) {
            let rest = item.unit == .piece
                ? Format.number(packing.leftover, digits: 1) : Format.quantity(packing.leftover, unit: item.unit)
            // Conservation du produit une fois entamé (spec 027, FR-2723).
            notes.append(ShoppingNote(
                text: !packing.perishable
                    ? String(localized: "Reste \(rest) pour la suite")
                    : packing.keepsDays <= 1
                    ? String(localized: "Reste \(rest), à finir le lendemain de son ouverture")
                    : String(localized: "Reste \(rest), se garde \(packing.keepsDays) jours"),
                isUrgent: packing.perishable
            ))
        }
        // Pain à la semaine (spec 033, FR-3308).
        if let tip {
            notes.append(tip == .baguette
                ? ShoppingNote(
                    text: String(localized: "Congèle le reste en morceaux"),
                    detail: String(localized: "Congèle le reste en morceaux : 5 min au four chaud, elle redevient croustillante.")
                )
                : ShoppingNote(
                    text: String(localized: "Congèle le reste en tranches"),
                    detail: String(localized: "Congèle le reste : les tranches passent directement du congélateur au grille-pain.")
                ))
        }
        // Restes de riz prévus (spec 033, FR-3312) : une ligne par paire de repas.
        let rice = isBought ? riceLeftovers : []
        if !rice.isEmpty {
            notes.append(ShoppingNote(
                text: String(localized: "Cuis-le une fois pour deux repas"),
                detail: ([RiceLeftoverText.shoppingAdvice] + rice).joined(separator: "\n")
            ))
        }
        return notes
    }

    /// Astuce de congélation d'une ligne de pain ; jours du planning lus seulement pour le pain.
    private func breadTip(_ packing: Packing) -> BreadTip? {
        guard RigidStarch.isBreadLine(key: item.key), let plan = item.plan else { return nil }
        return RigidStarch.freezeTip(
            lineKey: item.key, leftover: packing.leftover, keepsDays: packing.keepsDays, days: plan.sortedDays.map(\.dto),
            accepted: PlanHacks.accepted(planId: plan.id)
        )
    }

    /// Jours du planning lus seulement pour le riz.
    private var riceLeftovers: [String] {
        guard RigidStarch.isRiceLine(key: item.key), let plan = item.plan else { return [] }
        return RiceLeftoverText.shopping(lineKey: item.key, plan: plan, portions: Household.portions(members))
    }
}

struct ShoppingNote: Identifiable {
    let text: String
    var detail: String?
    var isUrgent = false
    var id: String { text }
}

extension ShoppingItem {
    var productID: String? { key.split(separator: "|").first.map(String.init) }

    /// Achat malin du planning : équivalent moins cher acheté à la place du produit de la recette.
    func smartBuy(_ hacks: [String: PlanHacks.Use]) -> SmartBuy? {
        guard let productID, let use = hacks[productID], use != .declined else { return nil }
        return PriceCatalog.shared.smartBuy(productId: productID)
    }

    /// Accepté sur la carte : la ligne dit ce qu'elle remplace ; appliqué d'office, les recettes le nomment déjà.
    func replacesOriginal(_ hacks: [String: PlanHacks.Use]) -> Bool {
        productID.map { hacks[$0] == .accepted } ?? false
    }
}
