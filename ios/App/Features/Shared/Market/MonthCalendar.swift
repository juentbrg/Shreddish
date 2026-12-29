import ShreddishCore
import SwiftUI

/// Mois à feuilleter : un jour à choisir, points sous les jours marqués (déjà pesés).
struct MonthCalendar: View {
    @Binding var selection: LocalDay
    let marked: Set<Int>
    let range: ClosedRange<LocalDay>
    /// Premier jour du mois montré.
    @State private var month: LocalDay

    private let calendar = Calendar.autoupdatingCurrent

    init(selection: Binding<LocalDay>, marked: Set<Int>, range: ClosedRange<LocalDay>) {
        _selection = selection
        self.marked = marked
        self.range = range
        let day = selection.wrappedValue
        _month = State(initialValue: LocalDay(year: day.year, month: day.month, day: 1))
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                RoundButton("Mois précédent", icon: "left", kind: .clear, tint: canGoBack ? Theme.ink : Theme.muted.opacity(0.35)) { move(-1) }
                    .disabled(!canGoBack)
                    .accessibilityIdentifier("previousMonth")
                Text(verbatim: title)
                    .font(Theme.display(21, .bold, relativeTo: .title3)).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity)
                    .contentTransition(.opacity)
                    .accessibilityAddTraits(.isHeader)
                RoundButton("Mois suivant", icon: "right", kind: .clear, tint: canGoOn ? Theme.ink : Theme.muted.opacity(0.35)) { move(1) }
                    .disabled(!canGoOn)
                    .accessibilityIdentifier("nextMonth")
            }
            VStack(spacing: 4) {
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { index in
                        Text(verbatim: symbols[index]).font(Theme.text(.footnote)).foregroundStyle(Theme.muted).frame(maxWidth: .infinity)
                    }
                }
                .padding(.bottom, 4)
                .accessibilityHidden(true)
                ForEach(0..<weeks, id: \.self) { week in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in cell(week * 7 + column - offset + 1) }
                    }
                }
            }
            .marketCard(padding: 12)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sensoryFeedback(.selection, trigger: selection.key)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("monthCalendar")
    }

    private var title: String {
        month.startDate(calendar: calendar)
            .formatted(Date.FormatStyle(date: .omitted, time: .omitted).month(.wide).year().locale(Format.locale)).capitalizedFirst
    }

    private var symbols: [String] {
        var localized = calendar
        localized.locale = Format.locale
        let names = localized.shortStandaloneWeekdaySymbols
        return (0..<7).map { String(names[($0 + calendar.firstWeekday - 1) % 7].prefix(2)).capitalizedFirst }
    }

    private var length: Int { calendar.range(of: .day, in: .month, for: month.startDate(calendar: calendar))?.count ?? 30 }

    /// Cases vides avant le 1er.
    private var offset: Int {
        (calendar.component(.weekday, from: month.startDate(calendar: calendar)) - calendar.firstWeekday + 7) % 7
    }

    private var weeks: Int { (length + offset + 6) / 7 }
    private var canGoBack: Bool { month > range.lowerBound }
    private var canGoOn: Bool { month.adding(days: length) <= range.upperBound }

    private func move(_ delta: Int) {
        let next = delta > 0 ? month.adding(days: length) : month.adding(days: -1)
        withAnimation(Motion.snappy) { month = LocalDay(year: next.year, month: next.month, day: 1) }
    }

    @ViewBuilder private func cell(_ number: Int) -> some View {
        if (1...length).contains(number) {
            let day = month.adding(days: number - 1), isOn = day == selection, isOpen = range.contains(day)
            Button { withAnimation(Motion.snappy) { selection = day } } label: {
                VStack(spacing: 3) {
                    Text(verbatim: "\(number)").font(Theme.display(18, .bold, relativeTo: .headline))
                    Circle().fill(isOn ? Theme.onAccent : Theme.leaf.bar).frame(width: 5, height: 5).opacity(marked.contains(day.key) ? 1 : 0)
                }
                .foregroundStyle(isOn ? Theme.onAccent : isOpen ? Theme.ink : Theme.muted.opacity(0.4))
                .frame(maxWidth: .infinity, minHeight: 46)
                .background { if isOn { RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.accent) } }
                .contentShape(Rectangle())
            }
            .buttonStyle(SpringPressStyle())
            .disabled(!isOpen)
            .accessibilityLabel(Format.weekdayLong(day))
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityIdentifier("month-\(day.key)")
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
        }
    }
}
