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

    /// Repas prévus ce jour-là, semaines passées comprises.
    private var plannedMeals: [Meal] {
        let plans = (try? context.fetch(FetchDescriptor<WeeklyPlan>())) ?? []
        let weeks = PlanStore.browsableWeeks(active: plans.filter(\.isCurrent), history: plans.filter { !$0.isCurrent })
        return weeks.flatMap(\.days).first { $0.day == shownDay }?.sortedMeals ?? []
    }

    var body: some View {
        let plannedMeals = plannedMeals
        return SubPage(verbatim: String(localized: "Journal de \(member.name)"), palette: Theme.leaf, spacing: 24) {
            dayPicker
            total(member.targets(clock: model.clock)?.targetKcal)
            if !plannedMeals.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHead("Repas du planning")
                    ForEach(plannedMeals) { meal in mealCard(meal) }
                    NoteText("À sa portion : \(Format.portion(member.portion)).").padding(.horizontal, 4)
                }
            }
            extras(planned: plannedMeals)
        }
        .sheet(isPresented: $addingExtra) {
            MemberExtraSheet(member: member.name) { name, macros in
                withAnimation(Motion.snappy) {
                    context.insert(MemberIntake(memberID: member.id, day: shownDay, name: name, macros: macros, loggedAt: model.clock.now))
                }
                try? context.save()
            }
        }
    }

    private var dayPicker: some View {
        HStack {
            RoundButton("Jour précédent", icon: "left") { withAnimation(Motion.snappy) { day = shownDay.adding(days: -1) } }
            Text(shownDay == model.today ? String(localized: "Aujourd'hui") : Format.weekdayName(shownDay).capitalizedFirst)
                .font(Theme.display(20, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                .contentTransition(.opacity)
                .frame(maxWidth: .infinity)
            RoundButton("Jour suivant", icon: "right") { withAnimation(Motion.snappy) { day = shownDay.adding(days: 1) } }
                .disabled(shownDay >= model.today)
                .opacity(shownDay >= model.today ? 0.4 : 1)
        }
    }

    private func total(_ target: Int?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(verbatim: Format.number(total.kcal, digits: 0)).font(Theme.display(40, .heavy, relativeTo: .largeTitle)).tracking(-1.2)
                    .foregroundStyle(Theme.ink).rollingNumber(total.kcal)
                Text(verbatim: target.map { String(localized: "sur \(Format.kcal(Double($0)))") } ?? "kcal")
                    .font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
            }
            if let target { MarketBar(value: total.kcal / Double(max(target, 1))) }
            MacroLine(macros: total)
        }
        .marketCard()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("memberTotal")
    }

    /// Non, la moitié ou mangé : un toucher par repas.
    private func mealCard(_ meal: Meal) -> some View {
        let logged = dayEntries.first { $0.mealOrder == meal.order }, full = meal.dto.kcal * member.portion
        let share = logged.map { $0.kcal > full * 0.75 ? 1.0 : 0.5 } ?? 0
        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                MealArtTile(type: meal.type, arts: meal.arts(2), size: 48)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: meal.name).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                    NoteText(meal.type.label)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                NoteText(Format.kcal(logged?.kcal ?? full))
            }
            .accessibilityElement(children: .combine)
            SegmentBar(options: [
                .init(0.0, "Non", id: "memberMeal-\(meal.order)-none"), .init(0.5, verbatim: "½", id: "memberMeal-\(meal.order)-half"),
                .init(1.0, "Mangé", id: "memberMeal-\(meal.order)-full"),
            ], selection: Binding(get: { share }, set: { set(meal, fraction: $0, logged: logged) }))
        }
        .marketCard(padding: 14)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("memberMeal-\(meal.order)")
    }

    private func extras(planned: [Meal]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Écarts")
            // Repas noté puis retiré du planning : montré ici, son total reste expliqué.
            let extras = dayEntries.filter { entry in entry.mealOrder == nil || !planned.contains { $0.order == entry.mealOrder } }
            if !extras.isEmpty {
                RowCard {
                    ForEach(extras) { entry in
                        HStack(spacing: 12) {
                            FoodImage(FoodArt.art(for: entry.name), size: 38)
                            Text(verbatim: entry.name).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(verbatim: Format.kcal(entry.kcal)).font(Theme.text(.subheadline, .bold)).foregroundStyle(Theme.ink)
                            RoundButton("Supprimer", icon: "trash", kind: .clear, tint: Theme.radishInk) {
                                withAnimation(Motion.snappy) { context.delete(entry) }
                                try? context.save()
                            }
                            .padding(.trailing, -10)
                        }
                        .frame(minHeight: 58)
                    }
                }
            }
            Button { addingExtra = true } label: { IconText("Ajouter un écart", icon: "plus") }
                .buttonStyle(.market(.card))
                .accessibilityIdentifier("addMemberExtra")
        }
    }

    private func set(_ meal: Meal, fraction: Double, logged: MemberIntake?) {
        withAnimation(Motion.snappy) {
            if fraction > 0 { log(meal, fraction: fraction) } else if let logged {
                context.delete(logged)
                try? context.save()
            }
        }
    }

    private func log(_ meal: Meal, fraction: Double) {
        MemberIntake.logMeal(
            meal.dto, order: meal.order, member: member, day: shownDay, fraction: fraction, at: model.clock.now, in: context
        )
        try? context.save()
    }
}

/// Écart d'un membre : nom et valeurs saisies.
private struct MemberExtraSheet: View {
    @Environment(\.dismiss) private var dismiss
    let member: String
    let onAdd: (String, MacroTotals) -> Void
    @State private var name = ""
    @State private var kcal = ""
    @State private var protein = ""

    var body: some View {
        MarketSheet(verbatim: String(localized: "Écart de \(member)"), closeLabel: "Annuler") {
            FieldBox(label: "Nom") {
                TextField("Ex. part de gâteau", text: $name).accessibilityIdentifier("memberExtraName")
            }
            HStack(spacing: 12) {
                FieldBox(label: "Calories", unit: "kcal") {
                    TextField("250", text: $kcal).keyboardType(.numberPad).accessibilityIdentifier("memberExtraKcal")
                }
                FieldBox(label: "Protéines", unit: "g") {
                    TextField("0", text: $protein).keyboardType(.decimalPad).accessibilityIdentifier("memberExtraProtein")
                }
            }
        } footer: {
            Button("Ajouter") {
                onAdd(name.trimmingCharacters(in: .whitespaces), MacroTotals(
                    kcal: Format.parse(kcal) ?? 0, proteinG: Format.parse(protein) ?? 0, carbsG: 0, fatG: 0
                ))
                dismiss()
            }
            .buttonStyle(.market)
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || Format.parse(kcal) == nil)
            .accessibilityIdentifier("saveMemberExtra")
        }
    }
}
