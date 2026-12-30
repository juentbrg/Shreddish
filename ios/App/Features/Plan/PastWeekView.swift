import ShreddishCore
import SwiftData
import SwiftUI

/// Un planning ouvert depuis l'historique : jours, assiette, menu et chiffres, en lecture seule.
struct WeekPlanList: View {
    @Environment(AppModel.self) private var model
    @Query private var allPreferences: [Preferences]
    @Query private var members: [HouseholdMember]
    let plan: WeeklyPlan
    @State private var selectedKey: Int?
    @State private var logger = DayLogger()
    @Namespace private var zoom

    private var selectedDay: DayPlan? {
        let days = plan.sortedDays
        return days.first { $0.dayKey == selectedKey ?? model.today.key } ?? days.first
    }

    var body: some View {
        let day = selectedDay
        let palette = day.flatMap { logger.servedMeal(in: $0, today: model.today)?.type.palette } ?? Theme.budget
        let allergies = Household.allergies(user: allPreferences.first?.allergyList ?? [], members: members)
        SubPage(
            verbatim: day.map { Format.weekdayLong($0.day).capitalizedFirst } ?? Format.shortRange(plan),
            subtitle: "\(status) · \(Format.shortRange(plan))", palette: palette
        ) {
            JournalDayStrip(days: plan.sortedDays, selected: day?.dayKey, today: model.today) { key in
                withAnimation(Motion.snappy) { selectedKey = key }
            }
            if let day {
                VStack(spacing: 12) {
                    DayPlate(day: day, logger: logger, targets: plan.targets).id(day.dayKey)
                        .frame(maxWidth: .infinity).padding(.bottom, 12)
                    if let meal = logger.servedMeal(in: day, today: model.today) {
                        ServedMealCard(
                            meal: meal, logger: logger, access: DayAccess(), allergies: allergies, zoom: zoom, replace: { _ in }, choosePart: { _ in }
                        )
                    }
                    DayMacros(day: day, targets: plan.targets).padding(.top, 2)
                }
                if !day.meals.isEmpty {
                    DayMenu(
                        day: day, logger: logger, access: DayAccess(), allergies: allergies, zoom: zoom,
                        cost: Format.cost(day.plannedCostEUR * (members.isEmpty ? 1 : Household.portions(members))),
                        replace: { _ in }, choosePart: { _ in }, regenerate: {}
                    )
                }
            }
            WeekCard(plan: plan, opensShopping: false)
        }
    }

    private var status: String {
        plan.contains(model.today)
            ? String(localized: "Semaine en cours")
            : plan.startDay > model.today ? String(localized: "Semaine à venir") : String(localized: "Semaine passée")
    }
}
