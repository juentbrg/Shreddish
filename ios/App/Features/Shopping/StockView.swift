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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StockSummaryCard(rows: rows)
                Button {
                    adding = true
                } label: {
                    Label("Ajouter au stock", systemImage: "plus")
                }
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("addStock")
                if rows.isEmpty {
                    Text("Rien en stock pour l'instant. Ajoute ce que tu as déjà, ou coche tes courses : les restes s'y ajoutent.")
                        .font(Theme.text(.subheadline))
                        .foregroundStyle(Theme.muted)
                        .card()
                }
                ForEach(groups(rows), id: \.aisle) { group in
                    StockAisleCard(aisle: group.aisle, rows: group.rows, today: today, edit: { editing = $0 }, remove: remove)
                }
                if !short.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Ne tient pas jusqu'à la fin du planning", systemImage: "clock.badge.exclamationmark")
                            .font(Theme.text(.subheadline, .bold))
                            .foregroundStyle(Theme.tomatoInk)
                        Text("Pas déduit des courses : à manger avant, ou à congeler.")
                            .font(Theme.text(.footnote))
                            .foregroundStyle(Theme.muted)
                        ForEach(short) { row in
                            StockRowView(row: row, today: today, edit: nil, remove: { remove(row) })
                        }
                    }
                    .card()
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
        }
        .id(revision)
        .paperBackground()
        .navigationTitle("Ton stock")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $adding) {
            StockEditSheet(row: nil) { item in save(item, replacing: nil) }
        }
        .sheet(item: $editing) { row in
            StockEditSheet(row: row) { item in save(item, replacing: row) }
        }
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

    /// Article ajouté supprimé ; reste calculé déclaré épuisé aujourd'hui.
    private func remove(_ row: StockRow) {
        if let manual = row.manual {
            ManualStock.save(ManualStock.items().filter { $0.id != manual.id })
        } else if let key = row.key {
            ManualStock.remove(key: key, on: today.julianDayNumber)
        }
        refresh()
    }

    /// Article ajouté ou corrigé : un reste calculé corrigé devient un article ajouté aujourd'hui.
    private func save(_ item: ManualStockItem, replacing row: StockRow?) {
        var items = ManualStock.items()
        if let manual = row?.manual {
            items.removeAll { $0.id == manual.id }
        } else if let key = row?.key {
            ManualStock.remove(key: key, on: today.julianDayNumber)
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
        withAnimation(.snappy) {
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

/// Carte de tête : valeur et nombre d'articles déjà chez soi, comme le ticket des courses.
private struct StockSummaryCard: View {
    let rows: [StockRow]

    var body: some View {
        // Euros France : `Format.cost` convertit dans la devise de l'utilisateur.
        let value = rows.reduce(0) { $0 + $1.valueEur }
        VStack(alignment: .leading, spacing: 8) {
            Text("Ton stock")
                .font(Theme.text(.footnote, .medium))
                .foregroundStyle(Theme.muted)
            Text(Format.cost(value))
                .font(Theme.display(38, .heavy, relativeTo: .largeTitle))
                .monospacedDigit()
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("stockValue")
            // Pluriel du catalogue : « 0 article » et « 1 article » au singulier en français.
            Text("\(rows.count) articles déjà chez toi")
                .font(Theme.text(.caption, .semibold))
                .foregroundStyle(Theme.ink)
            Text("Déduit de la liste de courses et proposé à l'IA en priorité. Poids achetés, estimés marqués « ~ ».")
                .font(Theme.text(.caption))
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 18, radius: 26)
    }
}

/// Carte d'un rayon : pastille de couleur, nom, articles.
private struct StockAisleCard: View {
    let aisle: Aisle
    let rows: [StockRow]
    let today: LocalDay
    let edit: (StockRow) -> Void
    let remove: (StockRow) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Circle().fill(aisle.dotColor).frame(width: 10, height: 10)
                Text(aisle.label)
                    .font(Theme.text(.subheadline, .bold))
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Text("\(rows.count)").font(Theme.text(.caption)).foregroundStyle(Theme.muted)
            }
            .padding(.vertical, 8)
            ForEach(rows) { row in
                StockRowView(row: row, today: today, edit: { edit(row) }, remove: { remove(row) })
                if row.id != rows.last?.id { Divider().overlay(Theme.line) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

/// Article : nom, origine, quantité, conservation ; appui pour corriger, menu « … » pour retirer.
private struct StockRowView: View {
    let row: StockRow
    let today: LocalDay
    /// `nil` : pas de correction (article qui ne tient pas jusqu'au bout).
    let edit: (() -> Void)?
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button {
                edit?()
            } label: {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(FoodNames.label(ManualStock.shelfName(row.entry.ingredient.name, aisle: row.entry.ingredient.aisle))).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                        Text(row.manual == nil ? String(localized: "Reste de tes courses") : String(localized: "Ajouté à la main"))
                            .font(Theme.text(.caption))
                            .foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 8)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text((row.manual?.estimated == true ? "~" : "") + Format.quantity(row.purchased, unit: row.unit))
                            .font(Theme.text(.body, .semibold).monospacedDigit())
                            .foregroundStyle(Theme.ink)
                        Text(StockText.until(row.entry.lastDay, today: today))
                            .font(Theme.text(.caption))
                            .foregroundStyle(row.entry.lastDay < today ? Theme.tomato : Theme.muted)
                    }
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(edit == nil)
            .accessibilityIdentifier("stockRow")
            Menu {
                if let edit { Button("Modifier", systemImage: "pencil", action: edit) }
                Button(edit == nil ? "Supprimer" : "Je n'en ai plus", systemImage: "trash", role: .destructive, action: remove)
            } label: {
                Image(systemName: "ellipsis")
                    .font(Theme.text(.body, .semibold))
                    .foregroundStyle(Theme.muted)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Actions")
            .accessibilityIdentifier("stockRowMenu")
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
}

/// Ajout ou correction d'un article : produit du catalogue (autocomplétion), quantité exacte ou estimée, en pastilles.
struct StockEditSheet: View {
    let row: StockRow?
    let save: (ManualStockItem) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var product: PurchaseProduct?
    @State private var estimated = true
    @State private var frozen = false
    @State private var exact: Double?
    /// Correction d'un article estimé : quantité préremplie ; gardée telle quelle, l'article reste « ~ ».
    @State private var prefilled: (exact: Double, estimated: Bool)?
    @State private var packSize: Double = 0
    @State private var fill = 1.0
    @State private var pieces = 1
    @FocusState private var typing: Bool

    /// Remplissage d'un paquet entamé : plein, ¾, ½, ¼, un fond.
    static let fills: [Double] = [1, 0.75, 0.5, 0.25, 0.1]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    productCard
                    if let product { quantityCard(product) }
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .paperBackground()
            .sheetTitle(row == nil ? LocalizedStringKey("Ajouter au stock") : LocalizedStringKey("Corriger la quantité"))
            .navigationBarTitleDisplayMode(.inline)
            // Feuille presque vide : mi-hauteur d'abord, plein écran en tirant (QA 2026-12-14).
            .presentationDetents([.medium, .large])
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCancelButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        guard let product, let quantity = quantity(product) else { return }
                        let kept = prefilled.map { $0.estimated && exact == $0.exact } ?? false
                        save(ManualStockItem(
                            productId: product.id, quantity: quantity, addedDay: 0, estimated: estimated || kept,
                            frozen: frozen && ManualStock.canFreeze(product)
                        ))
                        dismiss()
                    } label: { SheetConfirmLabel(title: "Enregistrer") }
                    .disabled(product.flatMap(quantity) == nil)
                    .accessibilityIdentifier("saveStock")
                }
            }
            .onAppear(perform: prefill)
        }
    }

    private var productCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Produit en stock").font(Theme.text(.footnote, .medium)).foregroundStyle(Theme.muted)
            if let product {
                HStack {
                    Text(FoodNames.label(product.label)).font(Theme.display(22, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink)
                    Spacer()
                    if row == nil {
                        Button("Changer") {
                            self.product = nil
                            query = ""
                            typing = true
                        }
                        .buttonStyle(CompactButtonStyle(prominent: false))
                    }
                }
            } else {
                TextField("Riz, lentilles, huile…", text: $query)
                    .focused($typing)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(12)
                    .background(Theme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityIdentifier("stockProductField")
                ForEach(suggestions, id: \.id) { candidate in
                    Button { choose(candidate) } label: {
                        HStack(spacing: 8) {
                            Circle().fill(candidate.aisle.dotColor).frame(width: 8, height: 8)
                            Text(FoodNames.label(candidate.label)).font(Theme.text(.body)).foregroundStyle(Theme.ink)
                            Spacer()
                        }
                        .frame(minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("stockProduct-\(candidate.id)")
                }
            }
        }
        .card()
        .onAppear { if row == nil { typing = true } }
    }

    private func quantityCard(_ product: PurchaseProduct) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if ManualStock.canFreeze(product) {
                HStack(spacing: 6) {
                    ChoicePill(title: String(localized: "Frais"), selected: !frozen) { setFrozen(false, product) }
                    // Viande à la coupe : congelée à la maison, pas achetée surgelée (FR-2726).
                    ChoicePill(
                        title: product.weighed ? String(localized: "Congelé") : String(localized: "Surgelé"), selected: frozen
                    ) { setFrozen(true, product) }
                        .accessibilityIdentifier("stockFrozen")
                }
            }
            HStack(spacing: 6) {
                ChoicePill(title: String(localized: "Estimée"), selected: estimated) { estimated = true }
                ChoicePill(title: String(localized: "Exacte"), selected: !estimated) { estimated = false }
            }
            if estimated {
                if let pieceG = pieceWeight(product) {
                    Stepper(value: $pieces, in: 1...60) {
                        Text(pieces == 1 ? String(localized: "1 pièce") : String(localized: "\(pieces) pièces"))
                            .font(Theme.text(.body, .semibold))
                    }
                    if product.unit != .piece {
                        Text("Environ \(Format.quantity(Double(pieces) * pieceG, unit: product.unit))")
                            .font(Theme.text(.footnote))
                            .foregroundStyle(Theme.muted)
                    }
                } else {
                    Text("Paquet").font(Theme.text(.footnote, .medium)).foregroundStyle(Theme.muted)
                    HStack(spacing: 6) {
                        ForEach(packSizes(product), id: \.self) { size in
                            ChoicePill(title: Format.quantity(size, unit: product.unit), selected: packSize == size) { packSize = size }
                        }
                    }
                    Text("Rempli").font(Theme.text(.footnote, .medium)).foregroundStyle(Theme.muted)
                    FillPills(items: Self.fills, selected: fill, title: Self.fillLabel) { fill = $0 }
                }
            } else {
                HStack {
                    TextField("Quantité", value: $exact, format: .number.precision(.fractionLength(0...1)).locale(Format.locale))
                        .keyboardType(.decimalPad)
                        .font(Theme.display(22, .bold, relativeTo: .title3).monospacedDigit())
                        .accessibilityIdentifier("stockExactQuantity")
                    Text(unitLabel(product.unit)).foregroundStyle(Theme.muted)
                }
                .padding(12)
                .background(Theme.paper, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            Text("Emballage entamé difficile à peser : une estimation suffit.")
                .font(Theme.text(.caption))
                .foregroundStyle(Theme.muted)
        }
        .card()
    }

    private var suggestions: [PurchaseProduct] {
        let typed = TextNormalizer.basic(query)
        guard !typed.isEmpty else { return [] }
        return PriceCatalog.shared.products
            // Nom français ou nom affiché (traduit) : la recherche marche dans la langue de l'app.
            .map { ($0, TextNormalizer.basic(FoodNames.label($0.label))) }
            .filter { $0.1.contains(typed) || TextNormalizer.basic($0.0.label).contains(typed) }
            .sorted { ($0.1.hasPrefix(typed) ? 0 : 1, $0.1) < ($1.1.hasPrefix(typed) ? 0 : 1, $1.1) }
            .prefix(6)
            .map(\.0)
    }

    private func choose(_ candidate: PurchaseProduct) {
        product = candidate
        frozen = false
        packSize = packSizes(candidate).last ?? 500
        estimated = true
        typing = false
    }

    /// Surgelé : formats des sachets surgelés ; frais : ceux du catalogue.
    private func setFrozen(_ on: Bool, _ product: PurchaseProduct) {
        frozen = on
        if !packSizes(product).contains(packSize) { packSize = packSizes(product).last ?? 500 }
    }

    private func prefill() {
        guard let row, let id = row.productId, let found = PriceCatalog.shared.product(id: id) else { return }
        choose(found)
        frozen = row.frozen
        estimated = false
        exact = row.purchased
        prefilled = (row.purchased, row.manual?.estimated ?? false)
    }

    /// Pièce entière : produit à la pièce ou vendu en vrac (FR-2724).
    private func pieceWeight(_ product: PurchaseProduct) -> Double? {
        product.unit == .piece ? product.pieceG ?? 1 : product.loose?.pieceG
    }

    /// Formats du catalogue, sinon formats courants.
    private func packSizes(_ product: PurchaseProduct) -> [Double] {
        if frozen, !product.weighed { return ShoppingListBuilder.frozenPacks }
        return product.packs.isEmpty ? [250, 500, 1000] : product.packs
    }

    private func quantity(_ product: PurchaseProduct) -> Double? {
        if !estimated { return exact.flatMap { $0 > 0 ? $0 : nil } }
        if let pieceG = pieceWeight(product) { return product.unit == .piece ? Double(pieces) : Double(pieces) * pieceG }
        return packSize > 0 ? (packSize * fill).rounded() : nil
    }

    private func unitLabel(_ unit: MeasureUnit) -> String {
        switch unit {
        case .g: "g"
        case .ml: "ml"
        case .piece: String(localized: "pièces")
        }
    }

    static func fillLabel(_ fill: Double) -> String {
        switch fill {
        case 1: String(localized: "Plein")
        case 0.75: String(localized: "Aux trois quarts")
        case 0.5: String(localized: "À moitié")
        case 0.25: String(localized: "Au quart")
        default: String(localized: "Un fond")
        }
    }
}

/// Pastille de choix, comme les raccourcis de budget.
private struct ChoicePill: View {
    let title: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.text(.subheadline, .semibold))
                .foregroundStyle(selected ? Theme.onAccent : Theme.ink)
                .padding(.horizontal, 14)
                .frame(minHeight: 40)
                .background(selected ? Theme.accent : Theme.paper, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Pastilles sur deux lignes si elles ne tiennent pas sur une.
private struct FillPills: View {
    let items: [Double]
    let selected: Double
    let title: (Double) -> String
    let select: (Double) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { ForEach(items, id: \.self, content: pill) }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) { ForEach(Array(items.prefix(3)), id: \.self, content: pill) }
                HStack(spacing: 6) { ForEach(Array(items.dropFirst(3)), id: \.self, content: pill) }
            }
        }
    }

    private func pill(_ item: Double) -> some View {
        ChoicePill(title: title(item), selected: selected == item) { select(item) }
    }
}
