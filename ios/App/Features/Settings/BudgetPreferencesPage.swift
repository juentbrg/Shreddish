import ShreddishCore
import SwiftData
import SwiftUI

/// Budget : montant par semaine et par portion, plafond (FR-201, FR-202), magasin et gamme (spec 024), astuces (spec 027).
struct BudgetPreferencesPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var allPreferences: [Preferences]
    @Query private var profiles: [Profile]
    @Query private var members: [HouseholdMember]
    @AppStorage(ShoppingHabits.storeKey) private var store = ShoppingHabits.Store.supermarket
    @AppStorage(ShoppingHabits.rangeKey) private var range = ShoppingHabits.Range.mixed

    var body: some View {
        SubPage("Budget", spacing: 28) {
            if let preferences = allPreferences.first {
                VStack(alignment: .leading, spacing: 14) {
                    BudgetAmountCard(preferences: preferences)
                    floorNote(preferences)
                    tolerance(preferences)
                }
                section("Magasin") {
                    RowCard {
                        option("Hyper ou supermarché", String(localized: "prix moyens"), store == .supermarket, id: "store-supermarket") { store = .supermarket }
                        option("Proximité, centre-ville", String(localized: "environ +8 %"), store == .convenience, id: "store-convenience") {
                            store = .convenience
                        }
                    }
                }
                section("Gamme") {
                    RowCard {
                        option("Premier prix, marque du magasin", String(localized: "environ −9 %"), range == .budget, id: "range-budget") { range = .budget }
                        option("Un peu de tout", String(localized: "prix moyens"), range == .mixed, id: "range-mixed") { range = .mixed }
                        option("Grandes marques", String(localized: "environ +28 %"), range == .brands, id: "range-brands") { range = .brands }
                    }
                }
                HacksCard()
                prices
            }
        }
        .keyboardDoneButton()
        .onChange(of: store) { Prices.shared.refresh(in: context) }
        .onChange(of: range) { Prices.shared.refresh(in: context) }
        .onAppear { if allPreferences.isEmpty { context.insert(Prices.shared.newPreferences()) } }
    }

    private func section(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead(title)
            content()
        }
    }

    private func option(_ title: LocalizedStringKey, _ detail: String, _ isOn: Bool, id: String, action: @escaping () -> Void) -> some View {
        OptionRow(title: Text(title), detail: detail, isOn: isOn) { withAnimation(Motion.snappy) { action() } }.accessibilityIdentifier(id)
    }

    // MARK: Plafond

    /// Minimum du foyer comparé au plafond du foyer, montré par portion comme le budget saisi.
    @ViewBuilder private func floorNote(_ preferences: Preferences) -> some View {
        let portions = Household.portions(members)
        if let minimum = BudgetFloor.minimum(
            days: 7, profile: profiles.first, preferences: preferences, clock: model.clock, in: context, basis: .eaten
        ), preferences.budgetCeiling(days: 7, portions: portions) < minimum {
            NoticeCard(palette: Theme.action, icon: "alert", message: String(localized: """
                Minimum estimé pour tes cibles : environ \(Format.money(minimum / max(portions, 1), whole: true)) par semaine et par \
                portion. En dessous, les courses dépasseront probablement le plafond.
                """))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("budgetFloorNote")
        }
    }

    private func tolerance(_ preferences: Preferences) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Dépassement toléré").font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
            SegmentBar(options: Preferences.toleranceOptions.map { option in
                .init(option, verbatim: option == 0 ? "=" : "+\(Format.percent(option))", id: "tolerance-\(Int((option * 100).rounded()))")
            }, selection: Binding(get: { preferences.tolerance }, set: { preferences.tolerance = $0 }))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("budgetTolerance")
            VStack(alignment: .leading, spacing: 6) {
                household(preferences).accessibilityIdentifier("budgetHouseholdNote")
                NoteText("Paquets entiers : une semaine peut dépasser, la réserve allège les suivantes.")
            }
        }
        .marketCard()
    }

    /// Budget du foyer : le montant saisi vaut pour une portion, le total suit le nombre de portions (2026-12-15).
    private func household(_ preferences: Preferences) -> NoteText {
        let portions = Household.portions(members)
        guard portions > 1 else {
            return NoteText("Montant pour une personne : si ton foyer compte plusieurs portions, le budget de la semaine est multiplié d'autant.")
        }
        let total = Format.money(preferences.budget(days: 7, portions: portions))
        let ceiling = Format.money(preferences.budgetCeiling(days: 7, portions: portions))
        return NoteText("Pour ton foyer de \(Format.portion(portions)) : budget de \(total) par semaine, plafond \(ceiling).")
    }

    // MARK: Origine des prix

    /// Moyennes France, niveau de la région, ou recalage sur les tickets (automatique, discret ; spec 024).
    @ViewBuilder private var prices: some View {
        let level = Prices.shared.level
        if level.isCalibrated {
            let percent = Format.percent(Double(level.adjustmentPercent) / 100, signed: true)
            VStack(alignment: .leading, spacing: 12) {
                Text("Prix ajustés à tes \(level.receiptCount) derniers tickets de caisse : \(percent).")
                    .font(Theme.text(.body, .semibold)).foregroundStyle(Theme.leaf.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Revenir aux prix moyens") {
                    withAnimation(Motion.snappy) { Prices.shared.resetCalibration(at: model.clock.now, in: context) }
                }
                .buttonStyle(.market(.card, small: true, hugging: true))
                .accessibilityIdentifier("resetPriceCalibration")
            }
            .softCard(Theme.leaf)
        } else {
            // Aucune incitation à saisir des tickets : recalage silencieux, seulement s'ils ont été saisis.
            NoteText(level.region.baseFactor != 1
                ? LocalizedStringKey("Prix moyens relevés en France (Open Prices), ajustés au niveau de ta région.")
                : LocalizedStringKey("Prix moyens relevés en France (Open Prices)."))
                .padding(.horizontal, 4)
        }
    }
}

/// Montant de la semaine : à taper, à glisser, ou en raccourcis ; la pile de pièces suit.
struct BudgetAmountCard: View {
    @Bindable var preferences: Preferences

    var body: some View {
        // Budget saisi pour une portion (2026-12-15) : bornes et raccourcis d'une portion, quel que soit le foyer.
        let range = Prices.shared.budgetRange(portions: 1)
        let budget = Binding(
            get: { preferences.weeklyBudget },
            set: { preferences.weeklyBudget = min(max($0.rounded(), range.lowerBound), range.upperBound) }
        )
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 0) {
                        NoteText("Par semaine et par portion")
                        BudgetField(budget: budget)
                        NoteText("Plafond \(Format.money(preferences.budgetCeilingPerPortion))")
                    }
                    Spacer(minLength: 0)
                    CoinStack(share: (preferences.weeklyBudget - range.lowerBound) / max(range.upperBound - range.lowerBound, 1))
                }
                Slider(value: budget, in: range) { Text("Budget") }
                    .tint(Theme.accent)
                    .accessibilityValue(Format.money(preferences.weeklyBudget))
                HStack {
                    NoteText(Format.money(range.lowerBound, whole: true))
                    Spacer()
                    NoteText(Format.money(range.upperBound, whole: true))
                }
                .accessibilityHidden(true)
            }
            .marketCard()
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) { presets(budget) }
                WrapLayout(spacing: 8) { presets(budget) }
            }
        }
        // Budget sous le minimum du pays (ancien réglage, foyer agrandi) : remonté au minimum (FR-2409).
        .onAppear { if preferences.weeklyBudget < range.lowerBound { preferences.weeklyBudget = range.lowerBound } }
    }
}

extension BudgetAmountCard {
    private func presets(_ budget: Binding<Double>) -> some View {
        ForEach(Prices.shared.budgetPresets(portions: 1), id: \.self) { preset in
            let isOn = preferences.weeklyBudget == preset
            Button { withAnimation(Motion.snappy) { budget.wrappedValue = preset } } label: {
                Text(verbatim: Format.money(preset, whole: true)).font(Theme.text(.subheadline, .bold)).lineLimit(1).fixedSize()
                    .foregroundStyle(isOn ? Theme.paper : Theme.ink)
                    .padding(.horizontal, 11)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(isOn ? Theme.ink : Theme.card, in: Capsule())
                    .marketShadow()
            }
            .buttonStyle(SpringPressStyle())
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityIdentifier("budgetPreset-\(Int(preset))")
        }
    }
}

/// Grand montant à taper, symbole placé comme dans les montants de la langue (« €60 », « 60 € »).
struct BudgetField: View {
    @Binding var budget: Double
    var size: CGFloat = 46

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if Format.currencyLeads { Text(Format.currencySymbol) }
            TextField("60", value: $budget, format: .number.precision(.fractionLength(0...2)).locale(Format.locale))
                .keyboardType(.decimalPad)
                .fixedSize()
                .accessibilityIdentifier("weeklyBudget")
            if !Format.currencyLeads { Text(Format.currencySymbol) }
        }
        .font(Theme.display(size, .heavy, relativeTo: .largeTitle)).tracking(-1.5)
        .foregroundStyle(Theme.ink)
        .sensoryFeedback(.selection, trigger: budget)
    }
}

/// Pièces empilées, une de plus à chaque cran du budget.
private struct CoinStack: View {
    let share: Double

    var body: some View {
        let count = 5 + Int((min(max(share, 0), 1) * 7).rounded())
        ZStack(alignment: .bottom) {
            ForEach(0..<count, id: \.self) { index in
                Capsule().fill(Color(hex: 0xE0A020)).overlay { Capsule().strokeBorder(Color(hex: 0xB57A10), lineWidth: 2) }
                    .frame(width: 62, height: 16)
                    .offset(x: index.isMultiple(of: 2) ? -2 : 2, y: CGFloat(-index) * 9)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(width: 76, height: 118, alignment: .bottom)
        .animation(.spring(duration: 0.35, bounce: 0.4), value: count)
        .accessibilityHidden(true)
    }
}

/// Astuces d'achat activées ou non (spec 027, FR-2715) : mêmes réponses que la carte des courses.
private struct HacksCard: View {
    @State private var choices = SmartBuyChoices.all()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Astuces pour payer moins")
            RowCard {
                ForEach(BudgetHack.available()) { hack in
                    let isOn = choices[hack.id] == true
                    OptionRow(title: Text(verbatim: HackText.title(hack)), detail: HackText.detail(hack), isOn: isOn) {
                        SmartBuyChoices.set(!isOn, for: hack.id)
                        withAnimation(Motion.snappy) { choices = SmartBuyChoices.all() }
                    } leading: { FoodImage(FoodArt.art(for: hack.label), size: 42) }
                        .accessibilityIdentifier("hack-\(hack.id)")
                }
            }
            .sensoryFeedback(.selection, trigger: choices)
            NoteText("""
                Proposées, jamais imposées : les repas n'en utilisent que si tu les actives. Poulet entier et rôti \
                de porc ne s'appliquent d'office que si ton budget est serré ; sinon ils te sont proposés \
                dans les courses.
                """)
                .padding(.horizontal, 4)
        }
    }
}
