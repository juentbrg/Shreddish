import ShreddishCore
import SwiftUI

/// Âge, taille, poids : trois règles à glisser, valeurs aussi tapées au clavier.
struct BodyStep: View {
    @Binding var draft: ProfileDraft
    let clock: any AppClock
    @State private var picksDate = false
    /// Taille et poids laissés tels quels : suivent le genre choisi.
    @State private var isUntouched = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SegmentBar(options: Sex.allCases.map { .init($0, verbatim: $0.label, id: "sex-\($0.rawValue)") }, selection: $draft.sex)
            RulerCard(
                title: "Âge", unit: String(localized: "ans"), value: age, range: 18...90, tick: 1, palette: Theme.carbs, id: nil, text: nil
            )
            RulerCard(
                title: "Taille", unit: "cm", value: number($draft.height, 180), range: NutritionCalculator.heightRange, tick: 1, palette: Theme.leaf,
                id: "height", text: typed($draft.height)
            )
            RulerCard(
                title: "Poids", unit: "kg", value: number($draft.weight, 80), range: NutritionCalculator.weightRange, tick: 0.5, palette: Theme.action,
                id: "weight", text: typed($draft.weight)
            )
            if picksDate {
                RowCard { ControlRow(title: "Date de naissance") { DatePill(label: "Date de naissance", date: $draft.birthDate) } }
                    .transition(.opacity)
            } else {
                Button("Saisir ma date de naissance") { withAnimation(Motion.snappy) { picksDate = true } }
                    .font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("pickBirthDate")
            }
            ProfileErrors(errors: draft.fieldErrors(clock: clock))
        }
        .onAppear {
            if draft.height.isEmpty, draft.weight.isEmpty { prefill() } else { isUntouched = false }
        }
        .onChange(of: draft.sex) { if isUntouched { prefill() } }
    }

    private func prefill() {
        draft.height = draft.sex == .male ? "180" : "165"
        draft.weight = draft.sex == .male ? "80" : "65"
    }

    private var age: Binding<Double> {
        Binding(
            get: { Double(clock.calendar.dateComponents([.year], from: draft.birthDate, to: clock.now).year ?? 30) },
            set: { draft.birthDate = clock.calendar.date(byAdding: .year, value: -Int($0), to: clock.now) ?? draft.birthDate }
        )
    }

    private func number(_ text: Binding<String>, _ fallback: Double) -> Binding<Double> {
        Binding(get: { Format.parse(text.wrappedValue) ?? fallback }, set: {
            isUntouched = false
            text.wrappedValue = Format.number($0)
        })
    }

    private func typed(_ text: Binding<String>) -> Binding<String> {
        Binding(get: { text.wrappedValue }, set: {
            if $0 != text.wrappedValue { isUntouched = false }
            text.wrappedValue = $0
        })
    }
}

private struct RulerCard: View {
    let title: LocalizedStringKey
    let unit: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let tick: Double
    let palette: MacroPalette
    let id: String?
    /// Texte à taper ; `nil` : réglage par la règle seule.
    let text: Binding<String>?
    @FocusState private var isTyping: Bool
    /// Valeur d'avant la saisie, reprise si le champ reste vide.
    @State private var previous = ""

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(title).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                Group {
                    if let text {
                        TextField(previous, text: text)
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($isTyping).fixedSize()
                            .accessibilityLabel(Text(title))
                            .modifier(OptionalIdentifier(id: id))
                    } else {
                        Text(verbatim: Format.number(value)).contentTransition(.numericText())
                    }
                }
                .font(Theme.display(32, .heavy, relativeTo: .title)).tracking(-0.8).foregroundStyle(Theme.ink)
                Text(verbatim: unit).font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 18)
            .padding(.top, 10)
            .contentShape(Rectangle())
            .onTapGesture { isTyping = text != nil }
            MarketRuler(label: title, value: $value, range: range, tick: tick, palette: palette, format: { "\(Format.number($0)) \(unit)" }) {
                isTyping = false
            }
            .frame(height: 68)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .background { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.card).marketShadow() }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .onChange(of: isTyping) { _, typing in
            guard let text else { return }
            if typing {
                previous = text.wrappedValue
                text.wrappedValue = ""
            } else if text.wrappedValue.isEmpty { text.wrappedValue = previous }
        }
    }
}

/// Séances de la semaine, réparties du lundi au dimanche.
struct WeekBars: View {
    let training: TrainingLoad

    var body: some View {
        let count = training.sessionsPerWeek, order = [0, 2, 4, 1, 5, 3, 6]
        let letters = Self.letters
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(0..<7, id: \.self) { day in
                let sessions = order.enumerated().filter { $0.element == day && $0.offset < count }.count
                    + order.enumerated().filter { $0.element == day && $0.offset + 7 < count }.count
                Text(verbatim: letters[day]).font(Theme.text(.subheadline, .bold))
                    .foregroundStyle(sessions > 0 ? Theme.onAccent : Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: .bottom)
                    .frame(height: sessions > 0 ? 44 + CGFloat(training.minutesPerSession) / 240 * 80 + CGFloat(sessions - 1) * 16 : 42, alignment: .bottom)
                    .padding(.bottom, 0)
                    .background(sessions > 0 ? Theme.accent : Theme.well, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
            }
        }
        .frame(height: 142, alignment: .bottom)
        .marketCard()
        .animation(.spring(duration: 0.45, bounce: 0.35), value: training)
        .accessibilityHidden(true)
    }

    /// Lundi en premier.
    private static var letters: [String] {
        var calendar = Calendar.current
        calendar.locale = Format.locale
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { symbols[($0 + 1) % 7] }
    }
}

/// Budget : cagette qui se remplit, magasin, façon de manger.
struct ShoppingStep: View {
    @Bindable var preferences: Preferences
    @Environment(\.modelContext) private var context
    @AppStorage(ShoppingHabits.storeKey) private var store = ShoppingHabits.Store.supermarket

    var body: some View {
        let range = Prices.shared.budgetRange(portions: 1)
        let budget = Binding(
            get: { preferences.weeklyBudget },
            set: { preferences.weeklyBudget = min(max($0.rounded(), range.lowerBound), range.upperBound) }
        )
        VStack(spacing: 18) {
            VStack(spacing: 4) {
                Crate(share: (preferences.weeklyBudget - range.lowerBound) / max(range.upperBound - range.lowerBound, 1))
                BudgetField(budget: budget, size: 44)
                NoteText("environ \(Format.money(preferences.weeklyBudget / Double(max(preferences.mealsPerDay, 1) * 7))) par repas")
            }
            Slider(value: budget, in: range) { Text("Budget") }
                .tint(Theme.accent)
                .accessibilityValue(Format.money(preferences.weeklyBudget))
            SegmentBar(options: [
                .init(.supermarket, "Hyper, supermarché", id: "store-supermarket"), .init(.convenience, "Centre-ville", id: "store-convenience"),
            ], selection: $store)
            VStack(alignment: .leading, spacing: 8) {
                Text("Variété des plats").font(Theme.text(.footnote, .semibold)).foregroundStyle(Theme.muted).padding(.leading, 6)
                VarietyCard(isCompact: true)
            }
        }
        .onChange(of: store) { Prices.shared.refresh(in: context) }
    }
}

/// Cagette de marché : plus le budget monte, plus elle déborde.
private struct Crate: View {
    let share: Double

    private static let foods = [
        "patate", "pates", "oeufs", "brocoli", "carotte", "tomate", "poulet", "banane", "fromage", "saumon", "avocat", "fraise",
    ]

    var body: some View {
        let count = 4 + Int((min(max(share, 0), 1) * 8).rounded())
        ZStack(alignment: .bottom) {
            ForEach(Array(Self.foods.prefix(count).enumerated()), id: \.element) { index, food in
                let row = index / 4, column = index % 4
                FoodImage(food, size: 56)
                    .offset(x: CGFloat(column) * 52 - 78 + (row.isMultiple(of: 2) ? 0 : 22), y: -58 - CGFloat(row) * 34)
                    .zIndex(Double(-row))
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            ZStack {
                UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20, style: .continuous).fill(Color(hex: 0xD9A45B))
                    .frame(width: 210, height: 80)
                VStack(spacing: 14) {
                    ForEach(0..<3, id: \.self) { row in Capsule().fill(Color(hex: 0xB27A38)).frame(width: 178 - CGFloat(row) * 8, height: 7) }
                }
                .padding(.top, 12)
            }
            .overlay(alignment: .top) { RoundedRectangle(cornerRadius: 5).fill(Color(hex: 0xC48B45)).frame(width: 232, height: 16) }
            .zIndex(2)
        }
        .frame(height: 186, alignment: .bottom)
        .frame(maxWidth: .infinity)
        .animation(.spring(duration: 0.5, bounce: 0.4), value: count)
        .sensoryFeedback(.impact(weight: .light), trigger: count)
        .accessibilityHidden(true)
    }
}
