import ShreddishCore
import SwiftData
import SwiftUI

/// Étal d'un rayon : bande de sa couleur aux festons ronds, articles à toucher.
struct AisleStall: View, Equatable {
    let aisle: Aisle
    let items: [ShoppingItem]
    let hacks: [String: PlanHacks.Use]
    /// Courses validées : liste figée.
    let isLocked: Bool
    /// Parts du foyer : riz des restes prévus en quantités du foyer.
    let portions: Double
    let toggle: (ShoppingItem, CGRect) -> Void
    let showActions: (ShoppingItem) -> Void

    /// Actions hors comparaison : elles ne dépendent que de ce qui est comparé. Coches et quantités : suivies par chaque ligne.
    nonisolated static func == (a: AisleStall, b: AisleStall) -> Bool {
        a.aisle == b.aisle && a.items.elementsEqual(b.items, by: ===) && a.hacks == b.hacks && a.isLocked == b.isLocked && a.portions == b.portions
    }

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
                    ShoppingRow(item: item, hacks: hacks, portions: portions, toggle: { toggle(item, $0) }, showActions: { showActions(item) })
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .background { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.card).marketShadow() }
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
    let portions: Double
    /// Cadre du dessin, d'où l'article s'envole.
    let toggle: (CGRect) -> Void
    let showActions: () -> Void
    @State private var isOpen = false
    @State private var art = FrameBox()
    /// Appui long : le relâchement ne coche pas l'article.
    @State private var isHeld = false

    var body: some View {
        let packing = item.packing
        let notes = notes(packing)
        VStack(alignment: .leading, spacing: 0) {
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
                .overlay(alignment: .trailing) {
                    if !notes.isEmpty { tipButton.padding(.trailing, 32) }
                }
            if isOpen, !notes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(notes) { note in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: note.text).font(Theme.text(.footnote, .bold))
                            if let detail = note.detail { Text(verbatim: detail).font(Theme.text(.footnote)) }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("shoppingTipText")
                    }
                }
                .foregroundStyle(Theme.budget.ink)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.budget.soft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.leading, 56)
                .padding(.bottom, 8)
                .transition(.opacity)
            }
        }
        .sensoryFeedback(.selection, trigger: item.isChecked)
    }

    /// Reste du paquet, conservation, conseils : dépliés à la demande.
    private var tipButton: some View {
        Button { withAnimation(Motion.snappy) { isOpen.toggle() } } label: {
            Ico("down", size: 18)
                .foregroundStyle(Theme.muted)
                .rotationEffect(.degrees(isOpen ? 180 : 0))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityLabel(isOpen ? "Replier le conseil" : "Lire le conseil")
        .accessibilityIdentifier("shoppingTip-\(item.key)")
    }

    /// Dessin, nom, quantité et prix, rond à cocher : la même ligne que le menu du jour.
    private func label(_ packing: Packing, notes: [ShoppingNote]) -> some View {
        HStack(spacing: 12) {
            FoodImage(FoodArt.art(for: item.name), size: 44)
                .opacity(item.isChecked ? 0.55 : 1)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { art.frame = $0 }
            VStack(alignment: .leading, spacing: 1) {
                Text(FoodNames.label(item.name))
                    .font(Theme.text(.body, .semibold))
                    .strikethrough(item.isChecked)
                    .foregroundStyle(Theme.ink)
                Group {
                    Text(verbatim: item.totalQuantity > 0
                        ? "\(Format.packing(packing, quantity: item.totalQuantity, unit: item.unit)) · \(Format.cost(item.costEUR))"
                        : String(localized: "Déjà chez toi"))
                        .foregroundStyle(Theme.muted).monospacedDigit()
                    if let urgent = notes.compactMap(\.urgent).first { Text(verbatim: urgent).foregroundStyle(Theme.tomatoInk) }
                }
                .font(Theme.text(.footnote))
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, notes.isEmpty ? 0 : 30)
            .opacity(item.isChecked ? 0.55 : 1)
            CheckCircle(isOn: item.isChecked)
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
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
                urgent: !packing.perishable
                    ? nil
                    : packing.keepsDays <= 1
                    ? String(localized: "Reste à finir le lendemain") : String(localized: "Reste à finir sous \(packing.keepsDays) jours")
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
        return RiceLeftoverText.shopping(lineKey: item.key, plan: plan, portions: portions)
    }
}

struct ShoppingNote: Identifiable {
    let text: String
    var detail: String?
    /// Denrée fragile : dit sur la ligne, sans déplier.
    var urgent: String?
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
