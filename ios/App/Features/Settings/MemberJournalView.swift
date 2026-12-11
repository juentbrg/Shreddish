import ShreddishCore
import SwiftData
import SwiftUI

/// Journal d'un membre du foyer (spec 017, FR-1704) : repas du planning mangés à sa portion, écarts libres,
/// total face à ses cibles quand son profil est rempli.
struct MemberJournalView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    let member: HouseholdMember
    @Query private var entries: [MemberIntake]
    @State private var day: LocalDay?
    @State private var addingExtra = false

    init(member: HouseholdMember) {
        self.member = member
        let id = member.id
        _entries = Query(filter: #Predicate<MemberIntake> { $0.memberID == id }, sort: \.loggedAt)
    }

    private var shownDay: LocalDay { day ?? model.today }
    private var dayEntries: [MemberIntake] { entries.filter { $0.dayKey == shownDay.key } }
    private var total: MacroTotals { dayEntries.reduce(.zero) { $0 + $1.macros } }

    /// Repas prévus ce jour-là dans un planning actif.
    private var plannedMeals: [Meal] {
        PlanStore.activePlans(in: context).flatMap(\.days).first { $0.day == shownDay }?.sortedMeals ?? []
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Button("Jour précédent", systemImage: "chevron.left") { day = shownDay.adding(days: -1) }
                        .labelStyle(.iconOnly)
                    Spacer()
                    Text(shownDay == model.today ? String(localized: "Aujourd'hui") : Format.weekdayName(shownDay))
                        .font(Theme.text(.headline))
                    Spacer()
                    Button("Jour suivant", systemImage: "chevron.right") { day = shownDay.adding(days: 1) }
                        .labelStyle(.iconOnly)
                        .disabled(shownDay >= model.today)
                }
                .buttonStyle(.borderless)
                LabeledContent("Mangé", value: Format.kcal(total.kcal))
                    .accessibilityIdentifier("memberTotal")
                if let target = member.targets(clock: model.clock) {
                    LabeledContent("Sa cible", value: Format.kcal(Double(target.targetKcal)))
                }
                MacroLine(macros: total)
            }
            if !plannedMeals.isEmpty {
                Section {
                    ForEach(plannedMeals) { meal in mealRow(meal) }
                } header: {
                    ListHeader { Text("Repas du planning") }
                } footer: {
                    ListFooter { Text("À sa portion : \(Format.portion(member.portion)).") }
                }
            }
            Section {
                ForEach(dayEntries.filter { $0.mealOrder == nil }) { entry in
                    LabeledContent(entry.name, value: Format.kcal(entry.kcal))
                }
                .onDelete { offsets in
                    let extras = dayEntries.filter { $0.mealOrder == nil }
                    offsets.map { extras[$0] }.forEach(context.delete)
                    try? context.save()
                }
                Button("Ajouter un écart", systemImage: "plus") { addingExtra = true }
                    .accessibilityIdentifier("addMemberExtra")
            } header: {
                ListHeader { Text("Écarts") }
            }
        }
        .themedList()
        .navigationTitle(String(localized: "Journal de \(member.name)"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $addingExtra) {
            MemberExtraForm { name, macros in
                context.insert(MemberIntake(memberID: member.id, day: shownDay, name: name, macros: macros, loggedAt: model.clock.now))
                try? context.save()
            }
        }
    }

    private func mealRow(_ meal: Meal) -> some View {
        let logged = dayEntries.first { $0.mealOrder == meal.order }
        return Menu {
            Button("Mangé", systemImage: "checkmark.circle") { log(meal, fraction: 1) }
            Button("La moitié", systemImage: "circle.lefthalf.filled") { log(meal, fraction: 0.5) }
            if let logged {
                Button("Pas mangé", systemImage: "xmark.circle", role: .destructive) {
                    context.delete(logged)
                    try? context.save()
                }
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(meal.name).foregroundStyle(Theme.ink)
                    Text(meal.type.label).font(Theme.text(.caption)).foregroundStyle(Theme.muted)
                }
                Spacer()
                if let logged {
                    Text(Format.kcal(logged.kcal)).foregroundStyle(Theme.muted)
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success)
                } else {
                    Image(systemName: "circle").foregroundStyle(Theme.muted)
                }
            }
        }
        .accessibilityIdentifier("memberMeal-\(meal.order)")
    }

    private func log(_ meal: Meal, fraction: Double) {
        MemberIntake.logMeal(
            meal.dto, order: meal.order, member: member, day: shownDay, fraction: fraction, at: model.clock.now, in: context
        )
        try? context.save()
    }
}

/// Écart d'un membre : nom et valeurs saisies.
private struct MemberExtraForm: View {
    @Environment(\.dismiss) private var dismiss
    let onAdd: (String, MacroTotals) -> Void
    @State private var name = ""
    @State private var kcal = ""
    @State private var protein = ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Ex. part de gâteau", text: $name)
                    .accessibilityIdentifier("memberExtraName")
                LabeledContent("Calories") {
                    TextField("250", text: $kcal).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("memberExtraKcal")
                }
                LabeledContent("Protéines (g)") {
                    TextField("0", text: $protein).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                }
            }
            .themedList()
            .navigationTitle("Écart")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDoneButton()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { SheetCancelButton { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        let macros = MacroTotals(
                            kcal: Format.parse(kcal) ?? 0, proteinG: Format.parse(protein) ?? 0, carbsG: 0, fatG: 0
                        )
                        onAdd(name.trimmingCharacters(in: .whitespaces), macros)
                        dismiss()
                    } label: { SheetConfirmLabel(title: "Ajouter") }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || Format.parse(kcal) == nil)
                    .accessibilityIdentifier("saveMemberExtra")
                }
            }
        }
    }
}
