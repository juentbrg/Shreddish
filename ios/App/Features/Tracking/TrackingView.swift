import Charts
import ShreddishCore
import SwiftData
import SwiftUI

/// Onglet Suivi (2026-12-27, FR-018g ; spec 035) : cadran de balance relié à la courbe, semaine, cible (son calcul, macros,
/// calibration), corps (30 derniers jours, mensurations, photos). Fiche et réglages : Profil.
struct TrackingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query private var profiles: [Profile]
    @Query private var plans: [WeeklyPlan]
    @Query(sort: \WeightEntry.dayKey) private var weights: [WeightEntry]
    @Query private var measurements: [BodyMeasurement]
    @Query(sort: \ProgressPhoto.dayKey) private var photos: [ProgressPhoto]
    @State private var isWeighing = false
    /// Pesée montrée du doigt sur la courbe.
    @State private var pointed: Date?

    /// Première ouverture : cadran d'abord, courbe et suite juste après, l'onglet répond sans attendre toute la page.
    @State private var isSettled = false

    var body: some View {
        NavigationStack {
            Group {
                if let profile = profiles.first, let targets = profile.targets(clock: model.clock) {
                    page(profile: profile, targets: targets)
                } else {
                    incomplete
                }
            }
            .sheet(isPresented: $isWeighing) { WeighInSheet() }
            .onAppear(perform: openDeepLink)
            .onChange(of: model.deepLink) { openDeepLink() }
        }
    }

    /// Rappel de pesée touché : balance prête.
    private func openDeepLink() {
        guard model.deepLink == .weighIn else { return }
        model.deepLink = nil
        isWeighing = true
    }

    private var incomplete: some View {
        RootPage(tab: .tracking, palette: Theme.neutral) {
            VStack(spacing: 8) {
                RootTitle(title: Text("Suivi")) {}
                ScaleDial(center: 78, value: nil, caption: "")
            }
        } content: {
            VStack(spacing: 8) {
                Text("Profil incomplet").font(Theme.display(32, .heavy, relativeTo: .title)).tracking(-0.8).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text("Taille, poids et date de naissance donnent ta cible du jour.")
                    .font(Theme.text(.body)).foregroundStyle(Theme.muted).padding(.bottom, 16)
                NavigationLink("Compléter mon profil") { ProfileEditView() }.buttonStyle(.market)
            }
            .multilineTextAlignment(.center)
            .padding(.top, ScaleDial.overhang + 12)
        }
    }

    // MARK: Page

    private func page(profile: Profile, targets: NutritionTargets) -> some View {
        let recent = weights.filter { $0.day >= model.today.adding(days: -30) }
        let current = weights.last?.weightKg ?? profile.weightKg
        let shown = pointed.flatMap { date in nearest(date, in: recent) }
        let axis = DialAxis(values: recent.map(\.weightKg) + [current], current: current)
        return RootPage(tab: .tracking, palette: Theme.leaf, columns: true) {
            VStack(spacing: 8) {
                RootTitle(title: Text("Suivi")) {}
                ScaleDial(center: axis.center, step: axis.step, value: shown?.weightKg ?? current, caption: caption(shown ?? weights.last))
            }
        } content: {
            // Grande fenêtre : poids et bilan à gauche, cible et corps à droite.
            SideColumns(spacing: 28) {
                weight(recent, current: current)
                if isSettled {
                    if let week = reviewedWeek { WeekReview(plan: week) }
                    TargetSection(profile: profile, targets: targets).sideColumn(.trailing)
                    BodySection(
                        report: .make(today: model.today, weights: weights, measurements: measurements, plans: plans), photos: photos
                    )
                    .sideColumn(.trailing)
                }
            }
            .settles($isSettled)
            .padding(.top, ScaleDial.overhang - 4)
        }
        .sensoryFeedback(.selection, trigger: shown?.dayKey) { _, new in new != nil }
    }

    private func caption(_ entry: WeightEntry?) -> String {
        guard let entry else { return String(localized: "Ton profil") }
        if entry.day == model.today { return String(localized: "Aujourd'hui") }
        return entry.day == model.today.adding(days: -1) ? String(localized: "Hier") : Format.shortDate(entry.day)
    }

    private func nearest(_ date: Date, in entries: [WeightEntry]) -> WeightEntry? {
        let calendar = model.clock.calendar
        let distance = { (entry: WeightEntry) in abs(entry.day.startDate(calendar: calendar).timeIntervalSince(date)) }
        return entries.min { distance($0) < distance($1) }
    }

    @ViewBuilder private func weight(_ recent: [WeightEntry], current: Double) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            let isLarge = typeSize.isAccessibilitySize
            let layout = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                HStack(spacing: 0) { change(current); Spacer(minLength: 0) }
                Button { isWeighing = true } label: { IconText("Me peser", icon: "plus", size: 19) }
                    .buttonStyle(.market(.primary, small: true, hugging: !isLarge))
                    .accessibilityIdentifier("weighIn")
            }
            RecalcProposal()
            if recent.count > 1 {
                VStack(spacing: 2) {
                    Group { if isSettled { WeightCurve(entries: recent, pointed: $pointed) } else { Color.clear } }.frame(height: 134)
                    let first = Text(Format.shortDate(recent[0].day)), last = Text(Format.shortDate(recent[recent.count - 1].day))
                    Group {
                        if isLarge {
                            HStack { first; Spacer(minLength: 8); last }
                            historyLink
                        } else {
                            HStack { first; Spacer(minLength: 0); historyLink; Spacer(minLength: 0); last }
                        }
                    }
                    .font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                    .padding(.horizontal, 16)
                }
                .padding(.top, 14)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .background { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.card).marketShadow() }
            } else {
                let empty = isLarge ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                empty {
                    NoteText("Deux pesées, et ta courbe se dessine ici.").frame(maxWidth: .infinity, alignment: .leading)
                    historyLink
                }
                    .marketCard(padding: 16)
            }
        }
    }

    private var historyLink: some View {
        NavigationLink { WeightView() } label: {
            HStack(spacing: 3) { Text("Toutes les pesées"); Ico("right", size: 15) }
                .font(Theme.text(.footnote, .semibold))
                .foregroundStyle(Theme.accent)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("weightHistory")
    }

    /// Évolution sur 4 semaines.
    @ViewBuilder private func change(_ current: Double) -> some View {
        let month = weights.filter { $0.day >= model.today.adding(days: -28) }
        if let first = month.first, month.count > 1 {
            let delta = current - first.weightKg, days = max(1, model.today.days(since: first.day))
            let span = days >= 7 ? String(localized: "\(days / 7) sem.") : String(localized: "\(days) j")
            Tag(String(localized: "\(Format.signed(delta, digits: 1)) kg en \(span)"), palette: (profiles.first?.goal).palette(forChange: delta))
        } else if weights.last?.day != model.today {
            Tag("Pas de pesée aujourd'hui", palette: Theme.neutral)
        }
    }

    /// Semaine d'aujourd'hui, sinon la dernière commencée ; aucune avant le premier planning. Rien de terminé dans celle-ci :
    /// la précédente, plus parlante.
    private var reviewedWeek: WeeklyPlan? {
        let active = plans.filter(\.isCurrent).sorted { $0.startDay < $1.startDay }
        let weeks = PlanStore.browsableWeeks(active: active, history: plans.filter { !$0.isCurrent })
        guard let week = PlanStore.week(of: model.today, in: weeks), week.startDay <= model.today else { return nil }
        let isEmpty = Totals.weeklySummary(days: week.sortedDays.map(\.log), clock: model.clock).adherenceRate == nil
        return isEmpty ? weeks.last { $0.endDay < week.startDay } ?? week : week
    }
}

/// Milieu et pas du cadran : toutes les pesées du mois tiennent entre les bords.
struct DialAxis {
    let center: Double
    let step: Double

    init(values: [Double], current: Double) {
        let low = values.min() ?? current, high = values.max() ?? current
        center = ((low + high) / 2).rounded()
        let reach = max(high - center, center - low)
        step = [1, 2, 5, 10].first { $0 * 4 >= reach } ?? 20
    }
}

/// Courbe du mois : glisser le doigt déplace l'aiguille du cadran.
private struct WeightCurve: View {
    @Environment(AppModel.self) private var model
    let entries: [WeightEntry]
    @Binding var pointed: Date?

    var body: some View {
        let calendar = model.clock.calendar
        let values = entries.map(\.weightKg), low = values.min() ?? 0, high = values.max() ?? 1
        let pad = max((high - low) * 0.18, 0.3)
        let marked = pointed.flatMap { date in
            entries.min { abs($0.day.startDate(calendar: calendar).timeIntervalSince(date)) < abs($1.day.startDate(calendar: calendar).timeIntervalSince(date)) }
        } ?? entries[entries.count - 1]
        Chart {
            ForEach(entries) { entry in
                let date = entry.day.startDate(calendar: calendar)
                AreaMark(x: .value("Date", date), yStart: .value("Bas", low - pad), yEnd: .value("Poids", entry.weightKg))
                    .foregroundStyle(Theme.leaf.bar.opacity(0.13))
                LineMark(x: .value("Date", date), y: .value("Poids", entry.weightKg))
                    .foregroundStyle(Theme.leaf.bar)
                    .lineStyle(StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            .interpolationMethod(.monotone)
            RuleMark(x: .value("Date", marked.day.startDate(calendar: calendar))).foregroundStyle(Theme.line).lineStyle(StrokeStyle(lineWidth: 2))
            PointMark(x: .value("Date", marked.day.startDate(calendar: calendar)), y: .value("Poids", marked.weightKg))
                .symbol {
                    Circle().fill(Theme.card).overlay(Circle().strokeBorder(Theme.accent, lineWidth: 5)).frame(width: 22, height: 22)
                }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartYScale(domain: (low - pad)...(high + pad))
        .chartXSelection(value: $pointed)
        .padding(.horizontal, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Courbe de poids, \(entries.count) pesées")
        .accessibilityValue(Text(verbatim: "\(Format.number(values[0])) → \(Format.number(values[values.count - 1])) kg"))
    }
}

/// Repas mangés jour par jour et moyenne face à la cible, vers le bilan complet (FR-018b).
private struct WeekReview: View {
    @Environment(AppModel.self) private var model
    let plan: WeeklyPlan

    var body: some View {
        let summary = Totals.weeklySummary(days: plan.sortedDays.map(\.log), clock: model.clock)
        NavigationLink { WeeklySummaryView(plan: plan) } label: {
            VStack(alignment: .leading, spacing: 8) {
                SectionHead(plan.contains(model.today) ? "Cette semaine" : "Semaine dernière") {
                    HStack(spacing: 3) { Text("Bilan"); Ico("right", size: 16) }
                        .font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.accent)
                }
                VStack(alignment: .leading, spacing: 14) {
                    days
                    Rectangle().fill(Theme.line).frame(height: 1)
                    if let rate = summary.adherenceRate {
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .top, spacing: 16) { eaten(summary, rate: rate); average(summary) }
                            VStack(alignment: .leading, spacing: 12) { eaten(summary, rate: rate); average(summary) }
                        }
                    } else {
                        NoteText("Aucun jour terminé. Le jour compte à partir de 21 h.")
                    }
                }
                .marketCard()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("weekReview")
    }

    private var days: some View {
        HStack(spacing: 0) {
            ForEach(plan.sortedDays.suffix(7)) { day in
                let meals = day.sortedMeals, eaten = meals.filter { $0.status == .eaten }.count
                VStack(spacing: 6) {
                    DayTally(eaten: eaten, planned: meals.count, isPast: day.day <= model.today)
                    Text(Format.weekdayShort(day.day)).font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Format.weekdayLong(day.day)), \(eaten) sur \(meals.count) repas")
            }
        }
    }

    private func eaten(_ summary: WeeklySummary, rate: Double) -> some View {
        figure("Repas suivis", value: "\(summary.eatenCount)", unit: "/ \(summary.plannedCount)")
    }

    private func average(_ summary: WeeklySummary) -> some View {
        figure("Moyenne par jour", value: Format.number(summary.averageActual.kcal, digits: 0), unit: "kcal")
    }

    private func figure(_ title: LocalizedStringKey, value: String, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(Theme.text(.footnote)).foregroundStyle(Theme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(verbatim: value).font(Theme.display(26, .heavy, relativeTo: .title2)).tracking(-0.6).foregroundStyle(Theme.ink)
                Text(verbatim: unit).font(Theme.text(.subheadline)).foregroundStyle(Theme.ink)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Jour en rond : plein et coché si tout est mangé, fraction sinon.
struct DayTally: View {
    let eaten: Int
    let planned: Int
    var isPast = true

    var body: some View {
        let share = planned == 0 ? 0 : Double(eaten) / Double(planned)
        ZStack {
            Circle().inset(by: 2.5).stroke(Theme.well, lineWidth: 5)
            Circle().inset(by: 2.5).trim(from: 0, to: share)
                .stroke(Theme.leaf.bar, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            if share >= 1 {
                Ico("check", size: 18).foregroundStyle(Theme.leaf.bar)
            } else if isPast, planned > 0 {
                Text(verbatim: "\(eaten)/\(planned)").font(Theme.text(.caption2, .bold)).foregroundStyle(Theme.ink)
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 6).dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
        }
        .frame(width: 37, height: 37)
    }
}

/// Poids et tour de taille sur 30 jours, mensurations, photos et partage (spec 017, FR-1708). Repas suivis : à la semaine
/// seulement (FR-018g).
private struct BodySection: View {
    let report: MonthlyReport
    let photos: [ProgressPhoto]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHead("Ton corps", note: String(localized: "30 derniers jours"))
            HStack(alignment: .top, spacing: 12) {
                NavigationLink { BodyProgressView() } label: {
                    tile(title: "Tour de taille", ink: Theme.budget.ink) {
                        Text(verbatim: report.waistChange.map { "\(Format.signed($0, digits: 1)) cm" } ?? String(localized: "À mesurer"))
                            .font(Theme.display(report.waistChange == nil ? 21 : 28, .heavy, relativeTo: .title)).tracking(-0.6).foregroundStyle(Theme.ink)
                            .minimumScaleFactor(0.6).lineLimit(1)
                        Spacer(minLength: 0)
                        FoodImage("metre", size: 66).frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, -4).padding(.bottom, -6)
                    }
                    .softCard(Theme.budget, padding: 16)
                }
                .accessibilityIdentifier("waistChange")
                NavigationLink { BodyProgressView() } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mes progrès").font(Theme.text(.body, .bold)).foregroundStyle(Theme.ink)
                        NoteText("Pesées, photos, mesures")
                        Spacer(minLength: 10)
                        HStack(spacing: 8) {
                            thumb(photos.first, fill: Theme.well)
                            Ico("right", size: 16).foregroundStyle(Theme.muted)
                            thumb(photos.count > 1 ? photos.last : nil, fill: Theme.leaf.soft)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 124, maxHeight: .infinity, alignment: .topLeading)
                    .marketCard(padding: 16)
                }
                .accessibilityIdentifier("bodyProgress")
            }
            .buttonStyle(SpringPressStyle())
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func tile(title: LocalizedStringKey, ink: Color, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.text(.footnote, .semibold)).foregroundStyle(ink)
            content()
        }
        .frame(maxWidth: .infinity, minHeight: 124, maxHeight: .infinity, alignment: .topLeading)
    }

    private func thumb(_ photo: ProgressPhoto?, fill: Color) -> some View {
        fill
            .overlay {
                if let image = photo?.imageData.flatMap(UIImage.init(data:)) { Image(uiImage: image).resizable().scaledToFill() }
            }
            .frame(height: 58)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .accessibilityHidden(true)
    }
}
