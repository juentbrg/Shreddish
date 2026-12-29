import AVFoundation
import ShreddishCore
import SwiftData
import SwiftUI
import VisionKit

/// Journal rapide (spec 017, FR-1716) : favoris et récents en un toucher, recherche Ciqual, code-barres,
/// saisie libre en dernier recours.
struct QuickAddView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let day: DayPlan

    @State private var query = ""
    @State private var shown: Shown?
    @State private var lookingUp = false
    @State private var suggestions: [QuickFood] = []
    @FocusState private var searching: Bool

    /// Feuille ouverte par-dessus la recherche.
    private enum Shown: Identifiable {
        case portion(PortionChoice), scanner, manual, cameraDenied, scanFailed(ScanFailure)

        var id: String {
            switch self {
            case let .portion(choice): "portion-\(choice.id)"
            case .scanner: "scanner"
            case .manual: "manual"
            case .cameraDenied: "camera"
            case let .scanFailed(failure): "failed-\(failure)"
            }
        }
    }

    var body: some View {
        MarketSheet("Ajouter un écart", isTall: !query.isEmpty || searching) {
            FieldBox(icon: "search") {
                TextField("Chercher un aliment", text: $query)
                    .focused($searching)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .accessibilityIdentifier("foodSearch")
                if !query.isEmpty { RoundButton("Effacer", icon: "x", kind: .clear, tint: Theme.muted) { query = "" }.padding(.trailing, -12) }
            }
            if query.count < 2 { starters } else { results }
        } footer: {}
        .keyboardDoneButton()
        .onAppear { suggestions = QuickLog.suggestions(in: context) }
        .sheet(item: $shown) { sheet($0) }
    }

    @ViewBuilder private var starters: some View {
        HStack(spacing: 12) {
            if DataScannerViewController.isSupported {
                EntryTile(title: "Scanner un code-barres", icon: "scan", palette: Theme.action) { Task { await scan() } }
                    .accessibilityIdentifier("scanBarcode")
            }
            EntryTile(title: "Saisie libre", icon: "pen", palette: Theme.fat) { shown = .manual }
                .accessibilityIdentifier("manualExtra")
        }
        .fixedSize(horizontal: false, vertical: true)
        if lookingUp {
            HStack(spacing: 12) {
                ProgressView().tint(Theme.accent)
                Text("Recherche du produit…").font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        if suggestions.isEmpty {
            // Rien encore ajouté : ce que la recherche couvre et ce qui reviendra ici.
            NoteText("Cherche parmi plus de 3\u{00A0}000 aliments (table Ciqual). Ceux que tu ajoutes reviennent ici, en favoris et récents.")
                .accessibilityIdentifier("quickAddHint")
        } else {
            SectionHead("Favoris et récents")
            RowCard {
                ForEach(suggestions) { food in
                    HStack(spacing: 4) {
                        Button { shown = .portion(PortionChoice(food: food)) } label: { FoodRow(name: food.name, per100g: food.per100g) }
                            .buttonStyle(PressableStyle())
                            .accessibilityIdentifier("quick-\(food.name)")
                        FavoriteStar(isOn: food.isFavorite) {
                            food.isFavorite.toggle()
                            try? context.save()
                        }
                        .padding(.trailing, -10)
                    }
                }
            }
        }
    }

    @ViewBuilder private var results: some View {
        let foods = FoodSearch.search(query)
        SectionHead("Table Ciqual", note: String(localized: "\(foods.count) résultats"))
        if foods.isEmpty {
            EmptyPlate(title: "Rien trouvé", message: Text("Essaie un autre mot, ou saisis-le à la main.")) {
                Button("Saisie libre") { shown = .manual }.buttonStyle(.market(.card))
            }
        } else {
            RowCard {
                ForEach(foods, id: \.code) { food in
                    Button { shown = .portion(PortionChoice(food: food)) } label: {
                        FoodRow(name: food.name, per100g: food.per100g, highlight: query, isCompact: true)
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("food-\(food.code)")
                }
            }
            NoteText("Pour 100 g. Plus de 3\u{00A0}000 aliments, valeurs ANSES.")
        }
    }

    @ViewBuilder private func sheet(_ shown: Shown) -> some View {
        switch shown {
        case let .portion(choice): PortionView(choice: choice) { add(choice, grams: $0, favorite: $1) }
        case .manual: AddExtraView(day: day)
        case .scanner:
            ScannerScreen { code in
                self.shown = nil
                Task { await lookUp(code) }
            } search: {
                self.shown = nil
                searching = true
            } manual: { self.shown = .manual }
        case .cameraDenied:
            ConfirmSheet(
                glyph: .icon("cam"), palette: Theme.fat, title: Text("Caméra non autorisée"),
                message: Text("Autorise la caméra dans les réglages pour scanner un code-barres."), confirm: "Ouvrir les réglages"
            ) {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
        case let .scanFailed(failure):
            ConfirmSheet(
                glyph: .icon(failure.icon), palette: failure == .offline ? Theme.fat : Theme.carbs, title: failure.title,
                message: failure.message, confirm: failure == .incomplete ? "Saisir l'étiquette" : "Chercher dans la table",
                cancel: failure == .unknown ? "Saisie libre" : "Annuler"
            ) {
                if failure == .incomplete { reopen(.manual) } else { searching = true }
            } onCancel: { if failure == .unknown { reopen(.manual) } }
        }
    }

    /// Saisie libre après la feuille d'échec, une fois celle-ci fermée.
    private func reopen(_ next: Shown) {
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            shown = next
        }
    }

    private func add(_ choice: PortionChoice, grams: Double, favorite: Bool) {
        let extra = QuickLog.log(
            name: choice.name, per100g: choice.per100g, grams: grams, barcode: choice.barcode,
            foodCode: choice.foodCode, allergens: choice.allergens, traces: choice.traces,
            to: day, at: model.clock.now, in: context
        )
        if let food = QuickLog.find(name: extra.name, barcode: choice.barcode, foodCode: choice.foodCode, in: context) {
            food.isFavorite = favorite
            try? context.save()
        }
        model.toast = String(localized: "Écart noté, \(Format.kcal(extra.macros.kcal))")
        dismiss()
    }

    /// Caméra demandée avant d'ouvrir le lecteur : refusée, il resterait un écran vide.
    private func scan() async {
        if await AVCaptureDevice.requestAccess(for: .video) { shown = .scanner } else { shown = .cameraDenied }
    }

    private func lookUp(_ barcode: String) async {
        if let known = QuickLog.find(name: "", barcode: barcode, foodCode: nil, in: context) {
            shown = .portion(PortionChoice(food: known))
            return
        }
        lookingUp = true
        defer { lookingUp = false }
        do {
            let product = try await model.packagedFoods.product(barcode: barcode)
            shown = .portion(PortionChoice(product: product))
        } catch .notFound {
            shown = .scanFailed(.unknown)
        } catch .incomplete {
            shown = .scanFailed(.incomplete)
        } catch {
            shown = .scanFailed(.offline)
        }
    }
}

/// Code-barres lu mais produit inutilisable.
private enum ScanFailure {
    case unknown, incomplete, offline

    var icon: String {
        switch self {
        case .unknown: "search"
        case .incomplete: "info"
        case .offline: "wifi"
        }
    }

    var title: Text {
        switch self {
        case .unknown: Text("Produit inconnu")
        case .incomplete: Text("Valeurs manquantes")
        case .offline: Text("Pas de connexion")
        }
    }

    var message: Text {
        switch self {
        case .unknown: Text("Produit inconnu d'Open Food Facts. Cherche-le dans la table ou saisis-le.")
        case .incomplete: Text("Ce produit n'a pas de valeurs nutritionnelles. Recopie celles de l'étiquette.")
        case .offline: Text("Pas de connexion : cherche l'aliment dans la table Ciqual.")
        }
    }
}

/// Grande entrée colorée : scanner, saisie libre.
private struct EntryTile: View {
    let title: LocalizedStringKey
    let icon: String
    let palette: MacroPalette
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                Ico(icon, size: 22).foregroundStyle(palette.soft)
                    .frame(width: 44, height: 44).background(palette.ink, in: Circle())
                Spacer(minLength: 0)
                Text(title).font(Theme.text(.body, .bold)).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 124, maxHeight: .infinity, alignment: .topLeading)
            .background(palette.soft, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .buttonStyle(SpringPressStyle())
    }
}

/// Étoile des favoris : pleine et dorée une fois choisie.
struct FavoriteStar: View {
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: isOn ? "star.fill" : "star")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(isOn ? Theme.carbs.bar : Theme.muted)
                .symbolEffect(.bounce, value: isOn)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityLabel("Favori")
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Aliment choisi, en attente de sa portion.
struct PortionChoice: Identifiable {
    let id = UUID()
    let name: String
    let per100g: MacroTotals
    let grams: Double
    let barcode: String?
    let foodCode: Int?
    let isFavorite: Bool
    /// Produit emballé : allergènes et traces déclarés.
    var allergens: Set<Allergen> = []
    var traces: Set<Allergen> = []

    init(food: QuickFood) {
        name = food.name
        per100g = food.per100g
        grams = food.lastGrams
        barcode = food.barcode
        foodCode = food.foodCode
        isFavorite = food.isFavorite
        // Produit déjà scanné : allergènes et traces gardés avec l'aliment (SchemaV16).
        allergens = food.allergens
        traces = food.traces
    }

    init(food: Food) {
        name = food.name
        per100g = food.per100g
        grams = 100
        barcode = nil
        foodCode = food.code
        isFavorite = false
    }

    init(product: PackagedFood) {
        name = product.name
        per100g = product.per100g
        grams = product.servingG ?? 100
        barcode = product.barcode
        foodCode = nil
        isFavorite = false
        allergens = product.allergens
        traces = product.traces
    }
}

/// Portion en grammes, macros calculées, favori.
struct PortionView: View {
    @Environment(\.dismiss) private var dismiss
    @Query private var allPreferences: [Preferences]
    let choice: PortionChoice
    let onAdd: (Double, Bool) -> Void
    @State private var grams: Double
    @State private var favorite: Bool

    init(choice: PortionChoice, onAdd: @escaping (Double, Bool) -> Void) {
        self.choice = choice
        self.onAdd = onAdd
        _grams = State(initialValue: choice.grams)
        _favorite = State(initialValue: choice.isFavorite)
    }

    private var macros: MacroTotals {
        let factor = grams / 100
        return MacroTotals(
            kcal: choice.per100g.kcal * factor, proteinG: choice.per100g.proteinG * factor,
            carbsG: choice.per100g.carbsG * factor, fatG: choice.per100g.fatG * factor
        )
    }

    /// Allergène du foyer : déclaré ou en traces sur l'emballage, sinon dans le nom de l'aliment.
    private var allergyConflict: AllergyConflict? {
        let allergies = allPreferences.first?.householdAllergies ?? []
        return AllergyGuard.conflict(product: choice.name, allergens: choice.allergens, traces: choice.traces, allergies: allergies)
    }

    /// Raccourcis : portion habituelle ou de l'emballage d'abord.
    private var presets: [Double] {
        let common: [Double] = [10, 30, 50, 100]
        return Array((common.contains(choice.grams) ? common : [choice.grams] + common).prefix(4)).sorted()
    }

    /// Pas des boutons : 5 g sous 100 g, puis 10 g.
    private func nudge(_ sign: Double) {
        let step: Double = grams + (sign < 0 ? -1 : 0) < 100 ? 5 : 10
        withAnimation(Motion.snappy) { grams = max(0, ((grams + sign * step) / step).rounded(sign > 0 ? .down : .up) * step) }
    }

    var body: some View {
        MarketSheet(title: Text(verbatim: choice.name), closeLabel: "Annuler") {
            FoodImage(FoodArt.art(for: choice.name), size: 104)
                .phaseAnimator([1.0, 1.12, 1.0], trigger: grams) { view, scale in view.scaleEffect(scale) } animation: { _ in Motion.snappy }
                .frame(maxWidth: .infinity, minHeight: 170)
                .background(Theme.protein.soft, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            HStack {
                RoundButton("Moins", icon: "minus", kind: .card, side: 58) { nudge(-1) }.disabled(grams <= 0)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    TextField("100", value: $grams, format: .number.precision(.fractionLength(0)))
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.center)
                        .font(Theme.display(64, .heavy, relativeTo: .largeTitle))
                        .foregroundStyle(Theme.ink)
                        .fixedSize()
                        .accessibilityLabel("Quantité")
                        .accessibilityIdentifier("portionGrams")
                    Text("g").font(Theme.display(26, .bold, relativeTo: .title2)).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                RoundButton("Plus", icon: "plus", kind: .card, side: 58) { nudge(1) }
            }
            HStack(spacing: 8) {
                ForEach(presets, id: \.self) { value in
                    ChipButton(verbatim: Format.grams(value), isOn: value == grams) { withAnimation(Motion.snappy) { grams = value } }
                }
            }
            .frame(maxWidth: .infinity)
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Format.kcal(macros.kcal)).font(Theme.display(28, .heavy, relativeTo: .title2)).foregroundStyle(Theme.ink)
                        .rollingNumber(macros.kcal)
                    Text("P \(Format.grams(macros.proteinG)) · G \(Format.grams(macros.carbsG)) · L \(Format.grams(macros.fatG))")
                        .font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Toggle("Favori", isOn: $favorite).font(Theme.text(.subheadline, .semibold)).tint(Theme.leaf.bar).fixedSize()
            }
            .marketCard()
            if let conflict = allergyConflict { AllergyWarning(conflict: conflict) }
        } footer: {
            Button("Ajouter au journal") {
                onAdd(grams, favorite)
                dismiss()
            }
            .buttonStyle(.market)
            .disabled(grams <= 0)
            .accessibilityIdentifier("addPortion")
        }
        .sensoryFeedback(.selection, trigger: grams)
        .keyboardDoneButton()
    }
}

/// Aliment : dessin, nom (recherche surlignée), kcal pour 100 g.
private struct FoodRow: View {
    let name: String
    let per100g: MacroTotals
    var highlight = ""
    var isCompact = false

    private var title: Text {
        var text = AttributedString(name)
        if !highlight.isEmpty, let range = text.range(of: highlight, options: [.caseInsensitive, .diacriticInsensitive]) {
            text[range].backgroundColor = Theme.wheat
        }
        return Text(text)
    }

    var body: some View {
        MarketRow(
            title: title, detail: isCompact ? nil : String(localized: "\(Format.kcal(per100g.kcal)) · P \(Format.grams(per100g.proteinG)) pour 100 g")
        ) {
            FoodImage(FoodArt.art(for: name), size: 36)
        } trailing: {
            if isCompact { Text(Format.kcal(per100g.kcal)).font(Theme.text(.footnote)).foregroundStyle(Theme.muted) }
        }
        .contentShape(Rectangle())
    }
}

/// Lecteur plein écran : cadre animé, sorties vers la recherche et la saisie.
private struct ScannerScreen: View {
    let onCode: (String) -> Void
    let search: () -> Void
    let manual: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color(hex: 0x131514).ignoresSafeArea()
            BarcodeScanner(onCode: onCode).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Text("Vise le code-barres").font(Theme.display(24, .heavy, relativeTo: .title2)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    RoundButton("Fermer", icon: "x", kind: .well) { dismiss() }
                }
                .padding(20)
                .background(.black.opacity(0.35))
                Spacer()
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .strokeBorder(.white, lineWidth: 4)
                    .frame(maxWidth: 330, maxHeight: 190)
                    .overlay {
                        Capsule().fill(Theme.accent).frame(height: 3).padding(.horizontal, 22)
                            .phaseAnimator(reduceMotion ? [0.0] : [-70.0, 70.0]) { view, y in view.offset(y: y) } animation: { _ in
                                .easeInOut(duration: 1.3)
                            }
                    }
                    .accessibilityHidden(true)
                Spacer()
                HStack(spacing: 10) {
                    Button("Chercher", action: search).buttonStyle(.market(.card))
                    Button("Saisir", action: manual).buttonStyle(.market(.card))
                }
                .padding(20)
            }
        }
        .presentationDetents([.large])
    }
}

/// Lecteur de code-barres (VisionKit), appareil réel seulement.
private struct BarcodeScanner: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce])],
            qualityLevel: .balanced, isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onCode: (String) -> Void
        private var done = false

        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for case let .barcode(code) in items {
                guard let value = code.payloadStringValue else { continue }
                done = true
                scanner.stopScanning()
                onCode(value)
                return
            }
        }
    }
}
