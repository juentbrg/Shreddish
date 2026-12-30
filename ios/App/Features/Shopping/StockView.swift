import ShreddishCore
import SwiftData
import SwiftUI

/// « Ton stock » (spec 027, FR-2725), design « Marché » des courses : stock au début du planning affiché (restes
/// des courses cochées, articles ajoutés), déduit de la liste et proposé à l'IA. Ajouter ce qu'on a déjà, corriger une
/// quantité, déclarer un produit épuisé.
struct StockView: View {
    /// Planning affiché dans les courses ; `nil` : semaine qui commence aujourd'hui.
    let plan: WeeklyPlan?
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var model
    /// Relu après chaque changement (réglages de l'appareil, pas de requête observée).
    @State private var revision = 0
    @State private var adding = false
    @State private var editing: StockRow?

    var body: some View {
        let incoming = self.incoming
        let rows = rows(incoming)
        // Articles du stock entrant, épuisés par les repas mangés compris : jamais « trop courts ».
        let short = tooShort(excluding: Set(incoming.compactMap(\.manualID)))
        SubPage("Ton stock", subtitle: rows.isEmpty ? nil : String(localized: "\(rows.count) articles déjà chez toi"), spacing: 26) {
            if rows.isEmpty {
                empty
            } else {
                Text("Déduit de la liste de courses et proposé à l'IA en priorité. « ~ » : quantité estimée.")
                    .font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                addButton
                ForEach(groups(rows), id: \.aisle) { group in
                    VStack(alignment: .leading, spacing: 20) {
                        SectionHead(verbatim: group.aisle.label) { NoteText("\(group.rows.count)") }
                        StockShelves(rows: group.rows, today: today) { editing = $0 }
                    }
                }
            }
            if !short.isEmpty { tooShortCard(short) }
        }
        .toolbar {
            if !rows.isEmpty {
                // Euros France : `Format.cost` convertit dans la devise de l'utilisateur.
                ToolbarItem(placement: .topBarTrailing) {
                    Text(Format.cost(rows.reduce(0) { $0 + $1.valueEur }))
                        .font(Theme.display(20, .heavy, relativeTo: .title3))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .fixedSize()
                        .accessibilityLabel("Valeur du stock : \(Format.cost(rows.reduce(0) { $0 + $1.valueEur }))")
                        .accessibilityIdentifier("stockValue")
                }
                .sharedBackgroundVisibility(.hidden)
            }
        }
        .sheet(isPresented: $adding) {
            StockEditSheet(row: nil) { item in save(item, replacing: nil) }
        }
        .sheet(item: $editing) { row in
            StockEditSheet(row: row, remove: { remove(row) }, save: { item in save(item, replacing: row) })
        }
    }

    private var addButton: some View {
        Button { adding = true } label: { IconText("Ajouter au stock", icon: "plus") }
            .buttonStyle(.market)
            .accessibilityIdentifier("addStock")
    }

    private var empty: some View {
        VStack(spacing: 0) {
            HStack {
                ForEach(["riz", "bocal", "huile"], id: \.self) { FoodImage($0, size: 82).frame(maxWidth: .infinity) }
            }
            .opacity(0.28)
            .padding(.bottom, -8)
            Plank()
            Text("Étagère vide").font(Theme.display(32, .heavy, relativeTo: .title)).tracking(-0.8).foregroundStyle(Theme.ink)
                .padding(.top, 46)
                .accessibilityAddTraits(.isHeader)
            Text("Ajoute ce que tu as déjà, ou coche tes courses : les restes s'y ajoutent.")
                .font(Theme.text(.body)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8).padding(.bottom, 24).padding(.horizontal, 12)
            addButton
        }
        .padding(.top, 44)
    }

    private func tooShortCard(_ rows: [StockRow]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Ne tient pas jusqu'à la fin du planning")
                .font(Theme.display(21, .bold, relativeTo: .title3)).tracking(-0.4).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Pas déduit des courses : à manger avant, ou à congeler.")
                .font(Theme.text(.subheadline)).foregroundStyle(Theme.action.ink)
                .padding(.bottom, 4)
            ForEach(rows) { row in
                HStack(spacing: 12) {
                    FoodImage(FoodArt.art(for: row.entry.ingredient.name), size: 40)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: "\(row.name), \(row.quantity)").font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                        Text(StockText.until(row.entry.lastDay, today: today)).font(Theme.text(.footnote)).foregroundStyle(Theme.action.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    RoundButton("Supprimer \(row.name)", icon: "trash", kind: .clear, tint: Theme.action.ink) { remove(row) }
                        .padding(.trailing, -10)
                        .accessibilityIdentifier("removeStock")
                }
                .frame(minHeight: 54)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .softCard(Theme.action)
    }

    private var today: LocalDay { LocalDay(date: model.clock.now, calendar: model.clock.calendar) }

    /// Fin de la période dont le stock est montré.
    private var endDay: LocalDay { plan?.endDay ?? today.adding(days: 6) }

    /// Stock entrant de la période.
    private var incoming: [StockEntry] {
        _ = revision
        return plan.map { PlanStore.stockEntries(for: $0, in: context) }
            ?? PlanStore.stockEntries(before: today, through: endDay, declared: [], in: context)
    }

    /// Stock montré : entrant moins ce qu'ont pris les repas mangés du planning (FR-2728).
    private func rows(_ incoming: [StockEntry]) -> [StockRow] {
        let entries = plan.map { PlanStore.shownStock(incoming, for: $0, in: context) } ?? incoming
        let manual = Dictionary(uniqueKeysWithValues: ManualStock.items().map { ($0.id, $0) })
        return entries.enumerated().map { index, entry in
            StockRow(entry: entry, manual: entry.manualID.flatMap { manual[$0] }, index: index)
        }
    }

    /// Lignes par rayon, dans l'ordre des courses.
    private func groups(_ rows: [StockRow]) -> [(aisle: Aisle, rows: [StockRow])] {
        Dictionary(grouping: rows, by: \.entry.ingredient.aisle)
            .map { aisle, rows in
                (aisle: aisle, rows: rows.sorted {
                    $0.entry.ingredient.name.localizedStandardCompare($1.entry.ingredient.name) == .orderedAscending
                })
            }
            .sorted { $0.aisle.sortIndex < $1.aisle.sortIndex }
    }

    /// Articles ajoutés encore là et bons au début de la période (repas d'avant déduits), mais pas jusqu'à sa fin :
    /// ni ceux déjà mangés, ni ceux qui tiennent (montrés plus haut).
    private func tooShort(excluding shown: Set<UUID>) -> [StockRow] {
        _ = revision
        let start = max(today, plan?.startDay ?? today)
        let entries = plan.map { PlanStore.stockEntries(for: $0, goodOn: start, in: context) }
            ?? PlanStore.stockEntries(before: today, through: endDay, declared: [], goodOn: start, in: context)
        let manual = Dictionary(uniqueKeysWithValues: ManualStock.items().map { ($0.id, $0) })
        return entries.enumerated().compactMap { index, entry in
            guard let id = entry.manualID, !shown.contains(id), let item = manual[id] else { return nil }
            return StockRow(entry: entry, manual: item, index: 1000 + index)
        }
    }

    /// Reste d'un planning pas encore commencé : épuisé à partir de son premier jour, pas d'aujourd'hui (sans effet sinon).
    private var removalDay: Int {
        let source = plan.flatMap { PlanStore.previousPlan(before: $0, in: context)?.startDay } ?? today
        return max(today, source).julianDayNumber
    }

    /// Article ajouté supprimé ; reste calculé déclaré épuisé aujourd'hui.
    private func remove(_ row: StockRow) {
        if let manual = row.manual {
            ManualStock.save(ManualStock.items().filter { $0.id != manual.id })
        } else if let key = row.key {
            ManualStock.remove(key: key, on: removalDay)
        }
        refresh()
    }

    /// Article ajouté ou corrigé : un reste calculé corrigé devient un article ajouté aujourd'hui.
    private func save(_ item: ManualStockItem, replacing row: StockRow?) {
        var items = ManualStock.items()
        if let manual = row?.manual {
            items.removeAll { $0.id == manual.id }
        } else if let key = row?.key {
            ManualStock.remove(key: key, on: removalDay)
        }
        var item = item
        // Quantité saisie = quantité montrée : la part déjà prise par les repas mangés, retirée à l'affichage, est
        // rajoutée pour ne pas la retirer deux fois (FR-2728).
        if let row { item.quantity += row.purchasedEaten }
        // Correction : entre au début du planning montré, sans repasser par les repas d'avant (FR-2725).
        item.addedDay = ManualStock.entryDay(
            today: today.julianDayNumber, planStart: plan?.startDay.julianDayNumber, correcting: row != nil
        )
        items.append(item)
        ManualStock.save(items)
        refresh()
    }

    /// Courses non validées recalculées (coches gardées), page relue.
    private func refresh() {
        withAnimation(Motion.snappy) {
            PlanStore.rebuildActiveShoppingLists(in: context)
            revision += 1
        }
    }
}

/// Ligne du stock : produit, quantité achetée, dernier jour où il reste bon.
struct StockRow: Identifiable {
    let entry: StockEntry
    let manual: ManualStockItem?
    let index: Int

    var id: String { entry.manualID?.uuidString ?? "\(index)-\(entry.ingredient.name)" }
    var key: String? { ShoppingListBuilder.lineKey(of: entry.ingredient) }
    var productId: String? { key.map { ShoppingListBuilder.product(ofKey: $0).id } }
    /// Version surgelée d'un produit frais, ou viande à la coupe congelée (même ligne que le frais, FR-2726).
    var frozen: Bool { manual?.frozen ?? key.map { ShoppingListBuilder.product(ofKey: $0).frozen } ?? false }
    var unit: MeasureUnit { entry.ingredient.measureUnit ?? .g }
    @MainActor var name: String {
        FoodNames.label(ManualStock.shelfName(entry.ingredient.name, aisle: entry.ingredient.aisle))
    }
    /// « ~500 g » si la quantité est estimée.
    @MainActor var quantity: String { (manual?.estimated == true ? "~" : "") + Format.quantity(purchased, unit: unit) }

    /// Quantité telle qu'achetée (avant part comestible), comme on la pèse.
    var purchased: Double {
        guard unit != .piece, let id = productId, let food = PriceCatalog.shared.purchasedFood(productId: id),
              food.edibleYield > 0 else { return entry.ingredient.quantity }
        return (entry.ingredient.quantity / food.edibleYield).rounded()
    }

    /// Part prise par les repas mangés du planning montré (FR-2728), dans la même unité que `purchased`.
    var purchasedEaten: Double {
        guard entry.eaten > 0 else { return 0 }
        guard unit != .piece, let id = productId, let food = PriceCatalog.shared.purchasedFood(productId: id),
              food.edibleYield > 0 else { return entry.eaten }
        return (entry.eaten / food.edibleYield).rounded()
    }

    /// Valeur au prix du catalogue (euros France) ; 0 si inconnue.
    var valueEur: Double {
        productId.flatMap { PriceCatalog.shared.product(id: $0)?.cost(of: purchased) } ?? 0
    }
}

/// Planche d'étagère.
struct Plank: View {
    var body: some View {
        VStack(spacing: 0) {
            Color(light: 0xB98444, dark: 0x8A6233).frame(height: 13)
            Color(light: 0x9A6A33, dark: 0x6B4B26).frame(height: 6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .marketShadow()
        .accessibilityHidden(true)
    }
}

/// Étagères de cuisine : trois produits par planche, quantité et conservation dessous ; toucher pour corriger.
private struct StockShelves: View {
    let rows: [StockRow]
    let today: LocalDay
    let edit: (StockRow) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 350

    private var perShelf: Int { typeSize.isAccessibilitySize ? 2 : max(3, Int(width / 130)) }

    private var shelves: [(id: String, rows: [StockRow])] {
        stride(from: 0, to: rows.count, by: perShelf).map { start in
            let slice = Array(rows[start..<min(start + perShelf, rows.count)])
            return (slice.map(\.id).joined(), slice)
        }
    }

    var body: some View {
        VStack(spacing: 24) {
            ForEach(shelves, id: \.id) { shelf in
                // Deux rangées alignées : dessins posés sur la planche, textes dessous ; un seul bouton par produit.
                HStack(alignment: .top, spacing: 8) {
                    ForEach(shelf.rows) { row in
                        Button { edit(row) } label: { StockJar(row: row, today: today) }
                            .buttonStyle(SpringPressStyle())
                            .accessibilityIdentifier("stockRow")
                    }
                    ForEach(shelf.rows.count..<max(perShelf, shelf.rows.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                }
                .background(alignment: .top) { Plank().padding(.top, StockJar.artSide - 7) }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }
}

/// Produit sur l'étagère.
private struct StockJar: View {
    static let artSide: CGFloat = 78
    let row: StockRow
    let today: LocalDay

    /// Jours restants, dits en pastille quand ça presse.
    private var daysLeft: Int { row.entry.lastDay.days(since: today) }

    var body: some View {
        VStack(spacing: 3) {
            FoodImage(FoodArt.art(for: row.entry.ingredient.name), size: Self.artSide)
                .overlay(alignment: .topTrailing) { badge.offset(x: 12, y: -4) }
                .padding(.bottom, 24)
            Text(row.name).font(Theme.text(.subheadline, .semibold)).lineLimit(3)
            Text(row.quantity).font(Theme.display(18, .heavy, relativeTo: .headline)).monospacedDigit()
            Text(StockText.shelf(row.entry.lastDay, today: today)).font(Theme.text(.footnote))
                .foregroundStyle(daysLeft < 0 ? Theme.radishInk : Theme.muted)
        }
        .foregroundStyle(Theme.ink)
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .top)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(row.name), \(row.quantity)"))
        .accessibilityValue(Text(StockText.until(row.entry.lastDay, today: today)))
        .accessibilityHint("Corriger la quantité")
    }

    @ViewBuilder private var badge: some View {
        if row.frozen {
            Ico("snow", size: 15).foregroundStyle(Theme.fat.ink).frame(width: 26, height: 26).background(Theme.fat.soft, in: Circle())
        } else if (0...4).contains(daysLeft) {
            Text("\(daysLeft) j").font(Theme.text(.caption, .bold)).foregroundStyle(Theme.action.ink)
                .padding(.horizontal, 8).frame(minHeight: 24).background(Theme.action.soft, in: Capsule())
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }
}

/// Textes de conservation du stock.
enum StockText {
    /// Au-delà, « se garde encore longtemps » plutôt qu'une date lointaine.
    static let longKeepDays = 60

    static func until(_ day: LocalDay, today: LocalDay) -> String {
        day.days(since: today) > longKeepDays
            ? String(localized: "Se garde encore longtemps")
            : String(localized: "Bon jusqu'au \(Format.shortDate(day))")
    }

    /// Sous un produit de l'étagère.
    static func shelf(_ day: LocalDay, today: LocalDay) -> String {
        day.days(since: today) > longKeepDays ? String(localized: "des mois") : Format.shortDate(day)
    }
}
