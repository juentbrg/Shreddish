import ShreddishCore
import SwiftData
import SwiftUI

/// Ticket réel (spec 017, FR-1718) : montant payé en caisse, comparé au ticket estimé, partageable. Facultatif.
struct ReceiptButton: View {
    @Environment(\.modelContext) private var context
    @Query private var receipts: [ShoppingReceipt]
    let plan: WeeklyPlan
    let budget: Double
    let open: () -> Void

    init(plan: WeeklyPlan, budget: Double, open: @escaping () -> Void) {
        self.plan = plan
        self.budget = budget
        self.open = open
        let planID = plan.id
        _receipts = Query(filter: #Predicate<ShoppingReceipt> { $0.planID == planID }, sort: \.recordedAt, order: .reverse)
    }

    var body: some View {
        let comparison = ReceiptComparison.make(receipts.first, plan: plan, budget: budget, context: context)
        Button(action: open) {
            MarketRow(
                title: comparison.map { Text("Ticket réel : \(Format.money($0.paidEUR))") } ?? Text("Saisir le ticket réel"),
                detail: comparison?.verdict ?? String(localized: "Facultatif, pour ajuster les prix"),
                detailColor: comparison.map { $0.difference < 0.5 ? Theme.success : Theme.tomatoInk } ?? Theme.muted
            ) { FoodImage("ticket", size: 44) } trailing: { RowChevron() }
                .marketCard(padding: 10, radius: 26)
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("openReceipt")
    }
}

/// Saisie du ticket sur un pavé de caisse : le montant s'imprime, l'écart avec l'estimation se lit aussitôt.
struct ReceiptSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var receipts: [ShoppingReceipt]
    @Query private var members: [HouseholdMember]
    let plan: WeeklyPlan
    let budget: Double
    /// Centimes tapés, sans séparateur.
    @State private var digits = ""
    @State private var isEditing = false
    @State private var isSharing = false
    @State private var saved = 0

    private static let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "00", "0", "⌫"]

    init(plan: WeeklyPlan, budget: Double) {
        self.plan = plan
        self.budget = budget
        let planID = plan.id
        _receipts = Query(filter: #Predicate<ShoppingReceipt> { $0.planID == planID }, sort: \.recordedAt, order: .reverse)
    }

    private var typed: Double { (Double(digits) ?? 0) / 100 }
    private var isValid: Bool { ShoppingReceipt.amountRange.contains(typed) }

    var body: some View {
        let recorded = ReceiptComparison.make(receipts.first, plan: plan, budget: budget, context: context)
        let isTyping = recorded == nil || isEditing
        MarketSheet("Ticket réel") {
            paper(recorded, isTyping: isTyping)
            if isTyping {
                keypad
            } else {
                NoteText("Les prix de l'app s'ajustent à ce ticket.").frame(maxWidth: .infinity)
            }
        } footer: {
            if isTyping {
                Button("Enregistrer", action: save)
                    .buttonStyle(.market)
                    .disabled(!isValid)
                    .accessibilityIdentifier("saveReceipt")
            } else {
                Button { isSharing = true } label: { IconText("Partager mon ticket", icon: "share") }
                    .buttonStyle(.market)
                    .accessibilityIdentifier("shareReceipt")
                Button("Corriger le montant") {
                    withAnimation(Motion.snappy) {
                        digits = ""
                        isEditing = true
                    }
                }
                .buttonStyle(.market(.calm))
                .accessibilityIdentifier("editReceipt")
            }
        }
        .sensoryFeedback(.success, trigger: saved)
        .sheet(isPresented: $isSharing) {
            if let recorded {
                ShareCardSheet(title: String(localized: "Mon ticket"), card: ReceiptShareCard(
                    comparison: recorded, meals: plan.days.reduce(0) { $0 + $1.meals.count }, portions: Household.portions(members),
                    dates: Format.shortRange(plan)
                ))
            }
        }
    }

    private func paper(_ recorded: ReceiptComparison?, isTyping: Bool) -> some View {
        let estimate = ReceiptComparison.estimate(plan, context: context)
        let shown = isTyping ? typed : recorded?.paidEUR ?? 0
        let comparison = ReceiptComparison(estimatedEUR: estimate, paidEUR: shown, budgetEUR: budget)
        return VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack { Text("Payé en caisse"); Spacer(minLength: 8); Text("Estimé \(Format.money(estimate))") }
                VStack(alignment: .leading, spacing: 2) { Text("Payé en caisse"); Text("Estimé \(Format.money(estimate))") }
            }
            .font(Theme.text(.subheadline))
            .foregroundStyle(Theme.muted)
            Text(Format.money(shown))
                .font(Theme.display(56, .heavy, relativeTo: .largeTitle))
                .tracking(-1.5)
                .foregroundStyle(isTyping && digits.isEmpty ? Theme.muted.opacity(0.5) : Theme.ink)
                .monospacedDigit()
                .contentTransition(.numericText(value: shown))
                .motion(value: shown)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.top, 16)
                .padding(.bottom, 8)
                .accessibilityIdentifier("receiptAmount")
            Text(shown > 0 ? comparison.verdict : String(localized: "Tape le total de ton ticket"))
                .font(Theme.text(.body, .bold))
                .foregroundStyle(shown == 0 ? Theme.muted : comparison.difference < 0.5 ? Theme.success : Theme.tomatoInk)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .receiptPaper(padding: 20)
    }

    private var keypad: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(Self.keys, id: \.self) { key in
                Button { press(key) } label: {
                    Group {
                        if key == "⌫" { Ico("left", size: 24) } else { Text(verbatim: key).font(Theme.display(25, .bold, relativeTo: .title2)) }
                    }
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .marketShadow()
                }
                .buttonStyle(SpringPressStyle())
                .buttonRepeatBehavior(key == "⌫" ? .enabled : .disabled)
                .accessibilityLabel(key == "⌫" ? Text("Effacer") : Text(verbatim: key))
                .accessibilityIdentifier(key == "⌫" ? "key-delete" : "key-\(key)")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .sensoryFeedback(.selection, trigger: digits)
    }

    private func press(_ key: String) {
        if key == "⌫" {
            digits = String(digits.dropLast())
        } else {
            digits = String((digits + key).drop { $0 == "0" }.prefix(6))
        }
    }

    private func save() {
        guard isValid else { return }
        ShoppingReceipt.record(typed, planID: plan.id, at: model.clock.now, in: context)
        try? context.save()
        Prices.shared.refresh(in: context)
        saved += 1
        withAnimation(Motion.snappy) { isEditing = false }
    }
}

extension ReceiptComparison {
    /// Estimation dans la devise locale, recalée sur les autres tickets seulement (spec 024).
    @MainActor
    static func estimate(_ plan: WeeklyPlan, context: ModelContext) -> Double {
        Prices.shared.level(excluding: plan.id, in: context).local(plan.shoppingSummary.checkoutEur)
    }

    @MainActor
    static func make(_ receipt: ShoppingReceipt?, plan: WeeklyPlan, budget: Double, context: ModelContext) -> ReceiptComparison? {
        receipt.map { ReceiptComparison(estimatedEUR: estimate(plan, context: context), paidEUR: $0.amountEUR, budgetEUR: budget) }
    }

    @MainActor
    var verdict: String {
        let gap = Format.money(abs(difference))
        if abs(difference) < 0.5 { return String(localized: "Pile l'estimation.") }
        return difference < 0 ? String(localized: "\(gap) de moins que prévu.") : String(localized: "\(gap) de plus que prévu.")
    }
}
