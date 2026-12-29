import ShreddishCore
import SwiftUI

/// Ajout ou correction d'un article du stock : produit du catalogue (recherche), puis quantité : bocal à remplir au doigt,
/// pièces comptées ou poids exact.
struct StockEditSheet: View {
    let row: StockRow?
    /// Déclarer le produit épuisé (correction seulement).
    var remove: () -> Void = {}
    /// Produit cherché d'emblée (démo).
    var start: String?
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

    var body: some View {
        Group {
            if let product { quantitySheet(product) } else { searchSheet }
        }
        .onAppear(perform: prefill)
    }

    // MARK: Chercher

    private var searchSheet: some View {
        MarketSheet("Ajouter au stock", closeLabel: "Annuler", isTall: true) {
            FieldBox(icon: "search") {
                TextField("Riz, lentilles, huile…", text: $query)
                    .focused($typing)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel("Produit en stock")
                    .accessibilityIdentifier("stockProductField")
            }
            .task {
                try? await Task.sleep(for: .milliseconds(350))
                typing = true
            }
            let found = suggestions
            if !found.isEmpty {
                RowCard {
                    ForEach(found, id: \.id) { candidate in
                        Button { withAnimation(Motion.snappy) { choose(candidate) } } label: {
                            MarketRow(title: Text(FoodNames.label(candidate.label)), detail: candidate.aisle.label) {
                                FoodImage(FoodArt.art(for: candidate.label), size: 40)
                            } trailing: { Ico("plus", size: 20).foregroundStyle(Theme.muted) }
                        }
                        .buttonStyle(PressableStyle())
                        .accessibilityIdentifier("stockProduct-\(candidate.id)")
                    }
                }
            } else if query.count > 1 {
                NoteText("Aucun produit à ce nom.").frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Quantité

    private func quantitySheet(_ product: PurchaseProduct) -> some View {
        MarketSheet(
            verbatim: FoodNames.label(product.label),
            subtitle: row.map { $0.manual == nil ? String(localized: "Reste de tes courses") : String(localized: "Ajouté à la main") },
            closeLabel: "Annuler"
        ) {
            if ManualStock.canFreeze(product) {
                // Viande à la coupe : congelée à la maison, pas achetée surgelée (FR-2726).
                SegmentBar(options: [
                    .init(false, "Frais"), .init(true, product.weighed ? "Congelé" : "Surgelé", id: "stockFrozen"),
                ], selection: Binding(get: { frozen }, set: { setFrozen($0, product) }))
            }
            SegmentBar(options: [.init(true, "Estimée"), .init(false, "Exacte", id: "stockExact")], selection: $estimated)
            if !estimated {
                exactField(product)
            } else if let pieceG = pieceWeight(product) {
                piecesCard(product, pieceG: pieceG)
            } else {
                packCard(product)
            }
            if row == nil {
                Button("Changer de produit") {
                    withAnimation(Motion.snappy) {
                        self.product = nil
                        query = ""
                    }
                }
                .font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.muted)
                .frame(maxWidth: .infinity, minHeight: 44)
                .buttonStyle(PressableStyle())
            }
        } footer: {
            Button("Enregistrer") { store(product) }
                .buttonStyle(.market)
                .disabled(quantity(product) == nil)
                .accessibilityIdentifier("saveStock")
            if row != nil {
                Button("Je n'en ai plus") {
                    dismiss()
                    remove()
                }
                .buttonStyle(.market(.danger))
                .accessibilityIdentifier("removeStock")
            }
        }
    }

    private func exactField(_ product: PurchaseProduct) -> some View {
        VStack(spacing: 14) {
            FoodImage(FoodArt.art(for: product.label), size: 110).modifier(Sway())
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                TextField("0", value: $exact, format: .number.precision(.fractionLength(0...1)).locale(Format.locale))
                    .keyboardType(.decimalPad)
                    .focused($typing)
                    .font(Theme.display(56, .heavy, relativeTo: .largeTitle))
                    .foregroundStyle(Theme.ink)
                    .fixedSize()
                    .frame(minWidth: 60)
                    .accessibilityLabel("Quantité")
                    .accessibilityIdentifier("stockExactQuantity")
                Text(unitLabel(product.unit)).font(Theme.display(24, .bold, relativeTo: .title2)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { typing = true }
            NoteText("Emballage entamé difficile à peser : une estimation suffit.").multilineTextAlignment(.center)
        }
        .padding(.vertical, 8)
    }

    private func piecesCard(_ product: PurchaseProduct, pieceG: Double) -> some View {
        let art = FoodArt.art(for: product.label)
        return VStack(spacing: 18) {
            HStack(spacing: pieces > 3 ? -22 : 4) {
                ForEach(0..<min(pieces, 6), id: \.self) { _ in
                    FoodImage(art, size: pieces > 2 ? 72 : 96).transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .frame(height: 96)
            HStack {
                RoundButton("Moins", icon: "minus", side: 58) { step(-1) }.disabled(pieces <= 1)
                VStack(spacing: 2) {
                    Text(pieces == 1 ? String(localized: "1 pièce") : String(localized: "\(pieces) pièces"))
                        .font(Theme.display(34, .heavy, relativeTo: .largeTitle)).tracking(-0.8).foregroundStyle(Theme.ink)
                        .contentTransition(.numericText(value: Double(pieces)))
                        .lineLimit(1).minimumScaleFactor(0.6)
                    if product.unit != .piece {
                        Text("Environ \(Format.quantity(Double(pieces) * pieceG, unit: product.unit))")
                            .font(Theme.text(.subheadline)).foregroundStyle(Theme.fat.ink)
                    }
                }
                .frame(maxWidth: .infinity)
                RoundButton("Plus", icon: "plus", side: 58) { step(1) }.disabled(pieces >= 60)
            }
        }
        .softCard(Theme.fat)
        .sensoryFeedback(.selection, trigger: pieces)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pièces")
        .accessibilityValue(Text(verbatim: "\(pieces)"))
        .accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
    }

    private func step(_ delta: Int) {
        withAnimation(Motion.snappy) { pieces = min(max(pieces + delta, 1), 60) }
    }

    private func packCard(_ product: PurchaseProduct) -> some View {
        VStack(spacing: 18) {
            FillJar(fill: $fill, isLiquid: product.unit == .ml, quantity: "~" + Format.quantity((packSize * fill).rounded(), unit: product.unit))
            VStack(alignment: .leading, spacing: 8) {
                Text("Paquet").font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.ink)
                WrapLayout(spacing: 8) {
                    ForEach(packSizes(product), id: \.self) { size in
                        ChipButton(verbatim: Format.quantity(size, unit: product.unit), isOn: packSize == size) {
                            withAnimation(Motion.snappy) { packSize = size }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            NoteText("Emballage entamé difficile à peser : une estimation suffit.").frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Données

    private func store(_ product: PurchaseProduct) {
        guard let quantity = quantity(product) else { return }
        let kept = prefilled.map { $0.estimated && exact == $0.exact } ?? false
        save(ManualStockItem(
            productId: product.id, quantity: quantity, addedDay: 0, estimated: estimated || kept,
            frozen: frozen && ManualStock.canFreeze(product)
        ))
        dismiss()
    }

    private var suggestions: [PurchaseProduct] {
        let typed = TextNormalizer.basic(query)
        guard !typed.isEmpty else { return [] }
        return PriceCatalog.shared.products
            // Nom français ou nom affiché (traduit) : la recherche marche dans la langue de l'app.
            .map { ($0, TextNormalizer.basic(FoodNames.label($0.label))) }
            .filter { $0.1.contains(typed) || TextNormalizer.basic($0.0.label).contains(typed) }
            .sorted { ($0.1.hasPrefix(typed) ? 0 : 1, $0.1) < ($1.1.hasPrefix(typed) ? 0 : 1, $1.1) }
            .prefix(8)
            .map(\.0)
    }

    private func choose(_ candidate: PurchaseProduct) {
        product = candidate
        frozen = false
        packSize = packSizes(candidate).last ?? 500
        fill = 0.5
        estimated = true
    }

    /// Surgelé : formats des sachets surgelés ; frais : ceux du catalogue.
    private func setFrozen(_ on: Bool, _ product: PurchaseProduct) {
        frozen = on
        if !packSizes(product).contains(packSize) { packSize = packSizes(product).last ?? 500 }
    }

    private func prefill() {
        if let start {
            query = start
            suggestions.first.map(choose)
        }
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

/// Bocal à remplir : le niveau suit le doigt, cinq crans.
struct FillJar: View {
    /// Remplissage d'un paquet entamé : plein, ¾, ½, ¼, un fond.
    static let fills: [Double] = [1, 0.75, 0.5, 0.25, 0.1]

    @Binding var fill: Double
    var isLiquid = false
    let quantity: String
    private let height: CGFloat = 236

    var body: some View {
        HStack(spacing: 22) {
            jar
                .gesture(DragGesture(minimumDistance: 0).onChanged { set(1 - ($0.location.y - 34) / (height - 40)) })
                .accessibilityElement()
                .accessibilityLabel("Remplissage du paquet")
                .accessibilityValue(Text(StockEditSheet.fillLabel(fill)))
                .accessibilityAdjustableAction { direction in
                    guard let index = Self.fills.firstIndex(of: fill) else { return }
                    let next = index + (direction == .increment ? -1 : 1)
                    if Self.fills.indices.contains(next) { fill = Self.fills[next] }
                }
                .accessibilityIdentifier("stockJar")
            VStack(alignment: .leading, spacing: 6) {
                Text(quantity)
                    .font(Theme.display(32, .heavy, relativeTo: .largeTitle)).tracking(-0.8).foregroundStyle(Theme.ink)
                    .contentTransition(.numericText(value: fill))
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text(StockEditSheet.fillLabel(fill)).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                NoteText("Glisse dans le bocal pour régler le niveau.").padding(.top, 4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: fill)
    }

    private var jar: some View {
        let glass = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return VStack(spacing: -4) {
            RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent).frame(width: 118, height: 28)
            ZStack(alignment: .bottom) {
                glass.fill(Theme.card)
                Content(level: fill, isLiquid: isLiquid)
                    .clipShape(glass)
                glass.strokeBorder(Theme.well, lineWidth: 5)
            }
            .frame(width: 152, height: height - 24)
            .overlay(alignment: .topLeading) {
                Capsule().fill(.white.opacity(0.55)).frame(width: 7, height: 70).padding(.top, 24).padding(.leading, 16)
            }
        }
        .contentShape(Rectangle())
        .motion(.spring(duration: 0.45, bounce: 0.35), value: fill)
    }

    private func set(_ value: Double) {
        let nearest = Self.fills.min { abs($0 - value) < abs($1 - value) } ?? 1
        if nearest != fill { fill = nearest }
    }

    /// Grains ou liquide, surface ondulée.
    private struct Content: View, @MainActor Animatable {
        var level: Double
        let isLiquid: Bool

        var animatableData: Double {
            get { level }
            set { level = newValue }
        }

        var body: some View {
            Canvas { context, size in
                let top = size.height * (1 - level * 0.88) + 6
                var surface = Path()
                surface.move(to: CGPoint(x: 0, y: top))
                let step = size.width / 4
                for index in 0..<4 {
                    surface.addQuadCurve(
                        to: CGPoint(x: step * CGFloat(index + 1), y: top),
                        control: CGPoint(x: step * (CGFloat(index) + 0.5), y: top + (index.isMultiple(of: 2) ? -14 : 14))
                    )
                }
                surface.addLine(to: CGPoint(x: size.width, y: size.height))
                surface.addLine(to: CGPoint(x: 0, y: size.height))
                surface.closeSubpath()
                context.fill(surface, with: .color(isLiquid ? Color(hex: 0xEFC03C) : Color(hex: 0xE7C989)))
                guard !isLiquid else { return }
                for index in 0..<34 {
                    let x = CGFloat((index * 103 + (index / 6) * 17) % Int(size.width - 24)) + 12
                    let y = CGFloat((index * 37 + (index / 5) * 9) % Int(size.height - 20)) + top + 16
                    guard y < size.height - 8 else { continue }
                    var grain = context
                    grain.translateBy(x: x, y: y)
                    grain.rotate(by: .degrees(Double(index * 47 % 180)))
                    grain.fill(Path(roundedRect: CGRect(x: -5, y: -2, width: 10, height: 4), cornerRadius: 2), with: .color(.white.opacity(0.75)))
                }
            }
        }
    }
}
