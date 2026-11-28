import ShreddishCore
import SwiftData
import SwiftUI

/// Préférences de génération (FR-007, FR-008, FR-014 ; spec 003 : budget, magasin, allergies).
struct PreferencesView: View {
    @Environment(\.modelContext) private var context
    @Query var allPreferences: [Preferences]

    var body: some View {
        Form {
            if let preferences = allPreferences.first {
                MealsSection(preferences: preferences)
                DayStructureSection(preferences: preferences)
                FastingSection(preferences: preferences)
                DietSection(preferences: preferences)
                BudgetSection(preferences: preferences)
                StoreSection(preferences: preferences)
                FoodsSections(preferences: preferences)
            }
        }
        .themedList()
        .navigationTitle("Préférences repas")
        .keyboardDoneButton()
        .onAppear {
            if allPreferences.isEmpty { context.insert(Prices.shared.newPreferences()) }
        }
    }
}

private struct MealsSection: View {
    @Bindable var preferences: Preferences
    /// Structure de la journée enregistrée (observée) : nombre de repas fixé par ses cases.
    @AppStorage(DayStructure.storageKey) private var structureData: Data?

    var body: some View {
        Section {
            // Structure de la journée choisie : nombre de repas donné par ses cases (spec 026).
            Stepper(
                "\(preferences.mealsPerDay) repas par jour", value: $preferences.mealsPerDay,
                in: Preferences.mealsPerDayRange
            )
            .disabled(structureData != nil)
            Stepper(
                "\(preferences.maxPrepMinutes) min max par repas", value: $preferences.maxPrepMinutes,
                in: Preferences.maxPrepMinutesRange, step: 5
            )
            Toggle("Batch cooking", isOn: $preferences.batchCooking)
                .accessibilityIdentifier("batchCookingToggle")
        } header: {
            ListHeader {
                Text("Repas")
            }
        } footer: {
            ListFooter {
                Text(
                    "Collations incluses : 4 = 3 repas + 1 collation."
                )
            }
        }
    }
}

/// Structure de la journée (spec 026) : automatique, ou repas choisis dans l'ordre, chacun à son heure.
private struct DayStructureSection: View {
    @Bindable var preferences: Preferences
    /// Copie observée de la structure (gardée dans les réglages de l'appareil).
    @State private var slots: [DaySlot] = DayStructure.stored() ?? []

    var body: some View {
        Section {
            Picker("Structure de la journée", selection: Binding(
                get: { !slots.isEmpty },
                set: { custom in save(custom ? Self.starting(preferences.mealsPerDay) : []) }
            )) {
                Text("Automatique").tag(false)
                Text("Personnalisée").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("dayStructureMode")
            if !slots.isEmpty {
                HStack(spacing: 8) {
                    preset("Classique", DayStructure.classic)
                    preset("1 repas, 1 collation", DayStructure.mealSnack)
                }
                ForEach(Array(slots.enumerated()), id: \.offset) { index, slot in
                    HStack {
                        Picker("Repas", selection: Binding(
                            get: { slot.type },
                            set: { type in update(index) { $0.type = type } }
                        )) {
                            ForEach(MealType.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                        Spacer()
                        DatePicker("Heure", selection: Binding(
                            get: {
                                Calendar.current.date(
                                    bySettingHour: slot.minutes / 60, minute: slot.minutes % 60, second: 0, of: .now
                                ) ?? .now
                            },
                            set: { date in
                                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                                update(index) { $0.minutes = (parts.hour ?? 0) * 60 + (parts.minute ?? 0) }
                            }
                        ), displayedComponents: .hourAndMinute)
                        .labelsHidden()
                    }
                    .accessibilityIdentifier("daySlot-\(index)")
                }
                .onDelete { offsets in
                    guard slots.count - offsets.count >= Preferences.mealsPerDayRange.lowerBound else { return }
                    var next = slots
                    next.remove(atOffsets: offsets)
                    save(next)
                }
                if slots.count < Preferences.mealsPerDayRange.upperBound {
                    Button("Ajouter un repas", systemImage: "plus") {
                        let last = slots.last?.minutes ?? 12 * 60
                        save(slots + [DaySlot(type: .snack, minutes: min(last + 120, 23 * 60))])
                    }
                    .accessibilityIdentifier("addDaySlot")
                }
            }
        } header: {
            ListHeader { Text("Structure de la journée") }
        } footer: {
            ListFooter {
                Text(slots.isEmpty
                    ? LocalizedStringKey("L'IA choisit les repas et leurs heures selon le nombre de repas par jour.")
                    : Self.customFooter)
            }
        }
    }

    private static let customFooter = LocalizedStringKey(
        "Chaque jour suit ces repas dans cet ordre, à ces heures (avant la fenêtre de jeûne). S'applique aux prochains plannings."
    )

    private func preset(_ title: LocalizedStringKey, _ value: [DaySlot]) -> some View {
        Button(title) { save(value) }
            .font(Theme.text(.caption, .semibold))
            .foregroundStyle(slots == value ? Theme.onAccent : Theme.ink)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(slots == value ? Theme.accent : Theme.paper, in: Capsule())
            .buttonStyle(.borderless)
    }

    private func update(_ index: Int, _ change: (inout DaySlot) -> Void) {
        guard slots.indices.contains(index) else { return }
        var next = slots
        change(&next[index])
        save(next)
    }

    /// Enregistre la structure triée par heure ; vide : automatique.
    private func save(_ value: [DaySlot]) {
        let sorted = DayStructure.sorted(value)
        preferences.dayStructure = sorted.isEmpty ? nil : sorted
        slots = sorted
    }

    /// Départ d'une structure personnalisée : modèle classique ajusté au nombre de repas actuel.
    private static func starting(_ count: Int) -> [DaySlot] {
        switch count {
        case 2: [DaySlot(type: .lunch, minutes: 12 * 60 + 30), DaySlot(type: .dinner, minutes: 19 * 60 + 30)]
        case 3: Array(DayStructure.classic.filter { $0.type != .snack })
        case 5: DayStructure.classic + [DaySlot(type: .snack, minutes: 10 * 60 + 30)]
        default: DayStructure.classic
        }
    }
}

/// Régimes cumulables (spec 017, FR-1703).
private struct DietSection: View {
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            ForEach(Diet.allCases, id: \.self) { diet in
                Toggle(diet.label, isOn: Binding(
                    get: { preferences.diets.contains(diet) },
                    set: { on in
                        var diets = preferences.diets.filter { $0 != diet }
                        if on { diets.append(diet) }
                        preferences.diets = Diet.allCases.filter(diets.contains)
                    }
                ))
                .accessibilityIdentifier("diet-\(diet.rawValue)")
            }
        } header: {
            ListHeader {
                Text("Régime")
            }
        } footer: {
            ListFooter {
                Text("Cumulables. Respectés dans chaque ingrédient, comme les allergies.")
            }
        }
    }
}

/// Jeûne intermittent (spec 015) : heures du premier et du dernier repas.
private struct FastingSection: View {
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            Toggle("Jeûne intermittent", isOn: Binding(
                get: { preferences.eatingWindow != nil },
                set: { preferences.eatingWindow = $0 ? .default : nil }
            ))
            .accessibilityIdentifier("fastingToggle")
            if let window = preferences.eatingWindow {
                DatePicker("Premier repas", selection: time(window.startMinutes) { minutes in
                    EatingWindow(startMinutes: minutes, endMinutes: window.endMinutes)
                }, displayedComponents: .hourAndMinute)
                .accessibilityIdentifier("fastingStart")
                DatePicker("Dernier repas", selection: time(window.endMinutes) { minutes in
                    EatingWindow(startMinutes: window.startMinutes, endMinutes: minutes)
                }, displayedComponents: .hourAndMinute)
                .accessibilityIdentifier("fastingEnd")
            }
        } header: {
            ListHeader {
                Text("Jeûne")
            }
        } footer: {
            ListFooter {
                if let window = preferences.eatingWindow {
                    Text("""
                        Repas entre \(Format.clock(window.startMinutes)) et \(Format.clock(window.endMinutes)), \
                        \(Format.duration(window.fastingMinutes)) de jeûne. S'applique aux prochains plannings.
                        """)
                } else {
                    Text("Tous les repas dans une fenêtre horaire, par exemple de 12:00 à 19:30.")
                }
            }
        }
    }

    private func time(_ minutes: Int, update: @escaping (Int) -> EatingWindow) -> Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                preferences.eatingWindow = update((parts.hour ?? 0) * 60 + (parts.minute ?? 0))
            }
        )
    }
}

/// Budget courses de la semaine et dépassement toléré (FR-201, FR-202).
private struct BudgetSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Bindable var preferences: Preferences

    var body: some View {
        let budget = Binding(
            get: { preferences.weeklyBudget },
            set: { value in
                let range = Prices.shared.budgetRange
                preferences.weeklyBudget = min(max(value, range.lowerBound), range.upperBound)
            }
        )
        Section {
            HStack {
                Text("Par semaine")
                Spacer()
                TextField("56", value: budget, format: .number.precision(.fractionLength(0...2)).locale(Format.locale))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 90)
                    .font(Theme.display(20, .bold, relativeTo: .title3).monospacedDigit())
                    .accessibilityIdentifier("weeklyBudget")
                Text(Format.currencySymbol)
            }
            Slider(value: budget, in: Prices.shared.budgetRange, step: 1) {
                Text("Budget")
            } minimumValueLabel: {
                Text(Format.money(Prices.shared.budgetRange.lowerBound, whole: true)).font(Theme.text(.caption))
            } maximumValueLabel: {
                Text(Format.money(Prices.shared.budgetRange.upperBound, whole: true)).font(Theme.text(.caption))
            }
            .accessibilityValue(Format.money(preferences.weeklyBudget))
            HStack(spacing: 6) {
                ForEach(Prices.shared.budgetPresets, id: \.self) { preset in
                    let isSelected = preferences.weeklyBudget == preset
                    Button(Format.money(preset, whole: true)) { budget.wrappedValue = preset }
                        .font(Theme.text(.subheadline, .semibold))
                        .foregroundStyle(isSelected ? Theme.onAccent : Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(isSelected ? Theme.accent : Theme.paper, in: Capsule())
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("budgetPreset-\(Int(preset))")
                }
            }
            Picker("Dépassement toléré", selection: Binding(get: { preferences.tolerance }, set: { preferences.tolerance = $0 })) {
                ForEach(Preferences.toleranceOptions, id: \.self) { option in
                    Text(option == 0 ? String(localized: "Aucun") : "+\(Format.percent(option))").tag(option)
                }
            }
            .accessibilityIdentifier("budgetTolerance")
        } header: {
            ListHeader {
                Text("Budget courses")
            }
        } footer: {
            ListFooter {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Plafond \(Format.money(preferences.budgetCeiling)).")
                    Text(Self.priceNote(Prices.shared.level))
                    if Prices.shared.level.isCalibrated {
                        Button("Revenir aux prix moyens") {
                            Prices.shared.resetCalibration(at: model.clock.now, in: context)
                        }
                        .font(Theme.text(.footnote, .semibold))
                        .accessibilityIdentifier("resetPriceCalibration")
                    }
                }
            }
        }
    }

    /// Origine des prix (spec 024) : moyennes France, niveau de la région, ou recalage sur les tickets
    /// (automatique, discret).
    private static func priceNote(_ level: PriceLevel) -> String {
        if level.isCalibrated {
            let percent = Format.percent(Double(level.adjustmentPercent) / 100, signed: true)
            return String(localized: "Prix ajustés à tes \(level.receiptCount) derniers tickets de caisse : \(percent).")
        }
        // Aucune incitation à saisir des tickets : recalage silencieux, seulement s'ils ont été saisis.
        if level.region.baseFactor != 1 {
            return String(localized: "Prix moyens relevés en France (Open Prices), ajustés au niveau de ta région.")
        }
        return String(localized: "Prix moyens relevés en France (Open Prices).")
    }
}

/// Disponibilité des ingrédients (FR-205).
private struct StoreSection: View {
    @Bindable var preferences: Preferences

    var body: some View {
        Section {
            Picker("Ingrédients", selection: Binding(get: { preferences.availability }, set: { preferences.availability = $0 })) {
                ForEach(IngredientAvailability.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .accessibilityIdentifier("availability")
        } header: {
            ListHeader {
                Text("Ingrédients")
            }
        } footer: {
            ListFooter {
                Text(preferences.availability.detail)
            }
        }
    }
}

private struct FoodsSections: View {
    @Bindable var preferences: Preferences

    var body: some View {
        EditableListSection(
            title: "Allergies", placeholder: "ex. arachide",
            items: Binding(get: { preferences.allergyList }, set: { preferences.allergyList = $0 }),
            footer: "Jamais proposées, même en trace.",
            suggestions: Suggestions.allergens
        )
        EditableListSection(
            title: "Aliments bannis", placeholder: "ex. baguette", items: $preferences.excludedFoods,
            footer: "Jamais proposés. Ajoute-en aussi par appui long sur un ingrédient ou un article de courses.",
            suggestions: Suggestions.foods
        )
        EditableListSection(title: "Aliments appréciés", placeholder: "ex. poulet", items: $preferences.likedFoods, footer: nil,
            suggestions: Suggestions.foods
        )
        EditableListSection(
            title: "Équipement", placeholder: "ex. airfryer", items: $preferences.equipment,
            footer: "Plaques, casserole, poêle et four inclus.",
            suggestions: Suggestions.equipment
        )
        SupplementsSection(preferences: preferences)
    }
}

extension SupplementsSection {
    /// Résumé sous le nom du complément.
    /// « Chocolat · Dose de 30 g · … ».
    static func summary(_ info: SupplementInfo, name: String) -> String {
        let values = values(info, name: name)
        guard let flavor = info.flavor, !flavor.isEmpty else { return values }
        return flavor.capitalizedFirst + " · " + values
    }

    private static func values(_ info: SupplementInfo, name: String) -> String {
        switch info.resolvedKind(for: name) {
        case .macro:
            guard let serving = info.servingG else {
                return info.proteinPerServingG.map { "\(Format.number($0)) g de protéines par dose" }
                    ?? String(localized: "Préciser les valeurs par dose")
            }
            var parts = ["Dose de \(Format.number(serving)) g"]
            if let kcal = info.kcalPerServing { parts.append("\(Format.number(kcal, digits: 0)) kcal") }
            if let protein = info.proteinPerServingG { parts.append("P \(Format.number(protein)) g") }
            if let carbs = info.carbsPerServingG { parts.append("G \(Format.number(carbs)) g") }
            if let fat = info.fatPerServingG { parts.append("L \(Format.number(fat)) g") }
            return parts.joined(separator: " · ")
        case .dose:
            guard let amount = info.doseAmount else { return String(localized: "Préciser la dose") }
            let perDay = info.dosesPerDay ?? 1
            return String(localized: "\(Format.number(amount)) \((info.doseUnit ?? .g).label) par prise, \(perDay) fois par jour")
        }
    }
}

extension SupplementUnit {
    var label: String {
        switch self {
        case .g: "g"
        case .mg: "mg"
        case .µg: "µg"
        case .ml: "ml"
        case .gelule: String(localized: "gélule(s)")
        case .comprime: String(localized: "comprimé(s)")
        case .sachet: "sachet(s)"
        }
    }
}

/// Détail d'un complément selon sa nature (spec 007), enregistré à la saisie.
private struct SupplementInfoView: View {
    let name: String
    let preferences: Preferences
    @State private var info = SupplementInfo()

    var body: some View {
        let kind = info.resolvedKind(for: name)
        Form {
            Section {
                Picker("Type", selection: Binding(get: { kind }, set: { info.kind = $0 })) {
                    Text("Apporte des macros").tag(SupplementKind.macro)
                    Text("Dose simple").tag(SupplementKind.dose)
                }
                .accessibilityIdentifier("supplementKind")
                TextField("Goût (ex. chocolat, vanille)", text: Binding(
                    get: { info.flavor ?? "" },
                    set: { info.flavor = $0.isEmpty ? nil : $0 }
                ))
                .accessibilityIdentifier("supplementFlavor")
            } footer: {
                ListFooter {
                    Text(kind == .macro
                        ? String(localized: "Calories et macros comptées. Goût respecté dans les recettes.")
                        : String(localized: "Aucune calorie, prise placée dans un repas."))
                }
            }
            if kind == .macro {
                Section {
                    field("Taille d'une dose", value: $info.servingG, unit: "g", identifier: "servingSize")
                    field("Calories", value: $info.kcalPerServing, unit: "kcal", identifier: "kcalPerServing")
                    field("Protéines", value: $info.proteinPerServingG, unit: "g", identifier: "proteinPerServing")
                    field("Glucides", value: $info.carbsPerServingG, unit: "g", identifier: "carbsPerServing")
                    field("Lipides", value: $info.fatPerServingG, unit: "g", identifier: "fatPerServing")
                } header: {
                    ListHeader {
                        Text("Par dose")
                    }
                } footer: {
                    ListFooter {
                        Text("Valeurs de l'étiquette.")
                    }
                }
            } else {
                Section {
                    HStack {
                        Text("Par prise")
                        Spacer()
                        TextField("0", value: $info.doseAmount, format: .number.precision(.fractionLength(0...2)).locale(Format.locale))
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 70)
                            .accessibilityIdentifier("doseAmount")
                        Picker("Unité", selection: Binding(get: { info.doseUnit ?? .g }, set: { info.doseUnit = $0 })) {
                            ForEach(SupplementUnit.allCases, id: \.self) { Text($0.label).tag($0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    Stepper(
                        String(localized: "\(info.dosesPerDay ?? 1) prise(s) par jour"),
                        value: Binding(get: { info.dosesPerDay ?? 1 }, set: { info.dosesPerDay = $0 }),
                        in: 1...4
                    )
                } header: {
                    ListHeader {
                        Text("Dose")
                    }
                }
            }
        }
        .themedList()
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneButton()
        .onAppear { info = preferences.supplementInfo(for: name) }
        .onChange(of: info) { _, value in preferences.setSupplementInfo(value, for: name) }
    }

    private func field(_ title: String, value: Binding<Double?>, unit: String, identifier: String) -> some View {
        HStack {
            Text(LocalizedStringKey(title))
            Spacer()
            TextField("0", value: value, format: .number.precision(.fractionLength(0...1)).locale(Format.locale))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 80)
                .accessibilityIdentifier(identifier)
            Text(unit).foregroundStyle(Theme.muted)
        }
    }
}

/// Compléments possédés et heure d'entraînement (spec 004, FR-301).
private struct SupplementsSection: View {
    @Bindable var preferences: Preferences

    var body: some View {
        EditableListSection(
            title: "Compléments possédés", placeholder: "ex. whey",
            items: Binding(get: { preferences.supplementList }, set: { preferences.supplementList = $0 }),
            footer: "Touche pour préciser. Comptés à 0 €, hors liste de courses.",
            suggestions: Suggestions.supplements,
            detail: { name in Self.summary(preferences.supplementInfo(for: name), name: name) },
            destination: { name in AnyView(SupplementInfoView(name: name, preferences: preferences)) }
        )
        Section {
            Toggle("Heure fixe", isOn: Binding(
                get: { preferences.trainingTimeMinutes != nil },
                set: { preferences.trainingTimeMinutes = $0 ? 18 * 60 : nil }
            ))
            .accessibilityIdentifier("trainingTimeToggle")
            if let minutes = preferences.trainingTimeMinutes {
                DatePicker("Séance vers", selection: Binding(
                    get: { Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now },
                    set: {
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                        preferences.trainingTimeMinutes = (parts.hour ?? 18) * 60 + (parts.minute ?? 0)
                    }
                ), displayedComponents: .hourAndMinute)
            }
        } header: {
            ListHeader {
                Text("Entraînement")
            }
        } footer: {
            ListFooter {
                Text("Pour placer la collation protéinée.")
            }
        }
    }
}

extension IngredientAvailability {
    var label: String {
        switch self {
        case .everywhere: String(localized: "Trouvables partout")
        case .supermarket: String(localized: "Grand supermarché")
        case .specialty: String(localized: "Magasins spécialisés OK")
        }
    }

    var detail: String {
        switch self {
        case .everywhere: String(localized: "Basiques, dispo même en hard discount.")
        case .supermarket: String(localized: "Rayon d'un grand supermarché.")
        case .specialty: String(localized: "Bio et spécialisé acceptés.")
        }
    }
}
