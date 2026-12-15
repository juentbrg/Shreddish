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
                Section {
                    PageHero(
                        symbol: "fork.knife", tint: Theme.accent,
                        title: String(localized: "\(preferences.mealsPerDay) repas par jour"),
                        message: String(localized: "Budget, régimes, allergies, structure : l'IA les respecte à chaque génération.")
                    )
                }
                MealsSection(preferences: preferences)
                VarietySection()
                DayStructureSection(preferences: preferences)
                FastingSection(preferences: preferences)
                DietSection(preferences: preferences)
                BudgetSection(preferences: preferences)
                ShoppingHabitsSection()
                BudgetHacksSection()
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

    var body: some View {
        Section {
            FittingStepper(
                label: Text("\(preferences.mealsPerDay) repas par jour"), value: $preferences.mealsPerDay,
                range: Preferences.mealsPerDayRange
            )
            FittingStepper(
                label: Text("\(preferences.maxPrepMinutes) min max par repas"), value: $preferences.maxPrepMinutes,
                range: Preferences.maxPrepMinutesRange, step: 5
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

/// Façon de manger (spec 027, FR-2719, FR-2720) : automatique selon le budget, routine, équilibré, varié.
struct VarietySection: View {
    @Environment(AppModel.self) private var model
    @Query private var profiles: [Profile]
    @AppStorage(Variety.storageKey) private var choice = Variety.autoRawValue

    var body: some View {
        let manual = Variety(rawValue: choice)
        let adapted = profiles.first?.adaptedVariety(clock: model.clock)
        Section {
            FittingPicker(title: "Variété", selection: $choice) {
                Text("Auto").tag(Variety.autoRawValue)
                Text("Routine").tag(Variety.routine.rawValue)
                Text("Équilibré").tag(Variety.balanced.rawValue)
                Text("Varié").tag(Variety.varied.rawValue)
            }
            .accessibilityIdentifier("varietyPicker")
        } header: {
            ListHeader {
                Text("Comment tu veux manger ?")
            }
        } footer: {
            ListFooter {
                VStack(alignment: .leading, spacing: 6) {
                    Text(Self.description(manual ?? adapted ?? .balanced, auto: manual == nil))
                    Text("Plus tu manges varié, plus le panier coûte cher.")
                    // Choix plus varié que ce que permet le budget : prévenu, comme pour les protéines.
                    if let manual, let adapted, manual.rank > adapted.rank {
                        Text("Avec ce réglage, ton budget risque de ne pas suffire : le panier coûtera plus cher.")
                            .foregroundStyle(Theme.tomato)
                    }
                }
            }
        }
    }

    private static func description(_ variety: Variety, auto: Bool) -> LocalizedStringKey {
        switch (variety, auto) {
        case (.routine, true): "Selon ton budget, serré pour l'instant : mêmes petits-déjeuners, repas qui reviennent, le moins cher."
        case (.balanced, true): "Selon ton budget : quelques repas qui reviennent, des protéines qui changent au fil de la semaine."
        case (.varied, true): "Selon ton budget, confortable : des repas toujours différents et des protéines variées."
        case (.routine, false):
            "Manger souvent la même chose ne te dérange pas : mêmes petits-déjeuners, repas qui reviennent, le moins cher."
        case (.balanced, false): "Quelques repas qui reviennent, des protéines qui changent au fil de la semaine."
        case (.varied, false): "Des repas toujours différents et plus de protéines variées."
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
                    Text("Tous les repas dans une fenêtre horaire, par exemple de 12 h à 19 h 30.")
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
struct BudgetSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Bindable var preferences: Preferences
    @Query private var profiles: [Profile]
    @Query private var members: [HouseholdMember]

    var body: some View {
        // Budget saisi pour une portion (2026-12-15) : bornes et raccourcis d'une portion, quel que soit le foyer.
        let range = Prices.shared.budgetRange(portions: 1)
        let portions = Household.portions(members)
        let budget = Binding(
            get: { preferences.weeklyBudget },
            set: { value in
                preferences.weeklyBudget = min(max(value, range.lowerBound), range.upperBound)
            }
        )
        Section {
            HStack {
                Text("Par semaine et par portion")
                Spacer()
                // Symbole placé comme dans les montants de la langue (« €60 », « 60 € »).
                if Format.currencyLeads { Text(Format.currencySymbol) }
                TextField("60", value: budget, format: .number.precision(.fractionLength(0...2)).locale(Format.locale))
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 90)
                    .font(Theme.display(20, .bold, relativeTo: .title3).monospacedDigit())
                    .accessibilityIdentifier("weeklyBudget")
                if !Format.currencyLeads { Text(Format.currencySymbol) }
            }
            Slider(value: budget, in: range, step: 1) {
                Text("Budget")
            } minimumValueLabel: {
                Text(Format.money(range.lowerBound, whole: true)).font(Theme.text(.caption))
            } maximumValueLabel: {
                Text(Format.money(range.upperBound, whole: true)).font(Theme.text(.caption))
            }
            .accessibilityValue(Format.money(preferences.weeklyBudget))
            HStack(spacing: 6) {
                ForEach(Prices.shared.budgetPresets(portions: 1), id: \.self) { preset in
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
            Picker("Plafond", selection: Binding(get: { preferences.tolerance }, set: { preferences.tolerance = $0 })) {
                ForEach(Preferences.toleranceOptions, id: \.self) { option in
                    Text(option == 0 ? String(localized: "Égal au budget") : "+\(Format.percent(option))").tag(option)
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
                    let floor = Format.money(range.lowerBound, whole: true)
                    Text("Plafond \(Format.money(preferences.budgetCeilingPerPortion)) par portion · minimum \(floor) pour tes protéines.")
                    Self.householdNote(preferences: preferences, portions: portions)
                        .accessibilityIdentifier("budgetHouseholdNote")
                    // Minimum du foyer comparé au plafond du foyer, montré par portion comme le budget saisi.
                    if let minimum = BudgetFloor.minimum(
                        days: 7, profile: profiles.first, preferences: preferences, clock: model.clock, in: context, basis: .eaten
                    ), preferences.budgetCeiling(days: 7, portions: portions) < minimum {
                        let amount = Format.money(minimum / max(portions, 1), whole: true)
                        Text("""
                        Minimum estimé pour tes cibles : environ \(amount) par semaine et par portion. En dessous, \
                        les courses dépasseront probablement le plafond.
                        """)
                            .foregroundStyle(Theme.tomato)
                            .accessibilityIdentifier("budgetFloorNote")
                    }
                    Text("Paquets entiers : une semaine peut dépasser, la réserve allège les suivantes.")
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
        // Budget sous le minimum du pays (ancien réglage, foyer agrandi) : remonté au minimum (FR-2409).
        .onAppear { if preferences.weeklyBudget < range.lowerBound { preferences.weeklyBudget = range.lowerBound } }
    }

    /// Budget du foyer : le montant saisi vaut pour une portion, le total suit le nombre de portions (2026-12-15).
    private static func householdNote(preferences: Preferences, portions: Double) -> Text {
        guard portions > 1 else {
            return Text("Montant pour une personne : si ton foyer compte plusieurs portions, le budget de la semaine est multiplié d'autant.")
        }
        let total = Format.money(preferences.budget(days: 7, portions: portions))
        let ceiling = Format.money(preferences.budgetCeiling(days: 7, portions: portions))
        return Text("Pour ton foyer de \(Format.portion(portions)) : budget de \(total) par semaine, plafond \(ceiling).")
    }

    /// Limite de l'estimation, visible sous le budget (spec 027).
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
            footer: "Vérifiées sur chaque repas : ingrédients, recette, produits scannés. Vérifie toujours les étiquettes.",
            suggestions: Suggestions.allergens, label: Suggestions.label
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
            suggestions: Suggestions.equipment, label: Suggestions.label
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
                return info.proteinPerServingG.map { String(localized: "\(Format.number($0)) g de protéines par dose") }
                    ?? String(localized: "Préciser les valeurs par dose")
            }
            // Abréviations traduites (P · G · L en français, P · C · F en anglais).
            var parts = [String(localized: "Dose de \(Format.number(serving)) g")]
            if let kcal = info.kcalPerServing { parts.append("\(Format.number(kcal, digits: 0)) kcal") }
            let grams = { (value: Double) in "\(Format.number(value)) g" }
            if let protein = info.proteinPerServingG { parts.append(String(localized: "P \(grams(protein))")) }
            if let carbs = info.carbsPerServingG { parts.append(String(localized: "G \(grams(carbs))")) }
            if let fat = info.fatPerServingG { parts.append(String(localized: "L \(grams(fat))")) }
            return parts.joined(separator: " · ")
        case .dose:
            guard let amount = info.doseAmount else { return String(localized: "Préciser la dose") }
            let perDay = info.dosesPerDay ?? 1
            let dose = (info.doseUnit ?? .g).amount(amount)
            return String(localized: "\(dose) par prise") + ", " + String(localized: "\(perDay) fois par jour")
        }
    }
}

extension SupplementUnit {
    /// Quantité avec son unité, accordée au nombre (« 1 gélule », « 2 gélules », « 30 g »).
    func amount(_ value: Double) -> String {
        let count = Int(value)
        guard Double(count) == value else { return "\(Format.number(value)) \(label)" }
        switch self {
        case .gelule: return String(localized: "\(count) gélules")
        case .comprime: return String(localized: "\(count) comprimés")
        case .sachet: return String(localized: "\(count) sachets")
        default: return "\(Format.number(value)) \(label)"
        }
    }

    var label: String {
        switch self {
        case .g: "g"
        case .mg: "mg"
        case .µg: "µg"
        case .ml: "ml"
        case .gelule: String(localized: "gélules")
        case .comprime: String(localized: "comprimés")
        case .sachet: String(localized: "sachets")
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
                        String(localized: "\(info.dosesPerDay ?? 1) prises par jour"),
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
        .navigationTitle(FoodNames.label(name))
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
        case .specialty: String(localized: "Magasins spécialisés acceptés")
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
