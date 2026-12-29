import ShreddishCore
import SwiftUI

/// Génération de la semaine en direct (spec 017, FR-1717) : toque sous l'auvent, assiettes des jours qui se remplissent plat
/// par plat, dernier plat reçu, kcal qui montent, puis « Ta semaine est prête ».
struct WeekGenerationView: View {
    let week: LiveWeek
    let meals: [LiveMeal]
    let isReady: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var readyTick = 0

    private var totalKcal: Double { meals.compactMap(\.kcal).reduce(0, +) }
    private var palette: MacroPalette { isReady ? Theme.leaf : Theme.budget }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                header
                VStack(spacing: 22) {
                    DayGrid(week: week, meals: meals, isReady: isReady)
                    latestMeal
                    kcalSummary
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: Theme.readableWidth)
            }
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.paper.ignoresSafeArea())
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.5), trigger: meals.count)
        .sensoryFeedback(.success, trigger: isReady) { _, ready in ready }
        .onChange(of: isReady) { _, ready in if ready { readyTick += 1 } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weekGeneration")
    }

    private var header: some View {
        VStack(spacing: 14) {
            FoodImage("toque", size: 116)
                .modifier(Simmer(isOn: !isReady && !reduceMotion))
                .actionPop(readyTick)
                .actionBurst(readyTick, color: Theme.leaf.bar, radius: 62)
            VStack(spacing: 6) {
                Text(isReady ? "Ta semaine est prête" : "Préparation de ta semaine…")
                    .font(Theme.display(32, .heavy, relativeTo: .title)).tracking(-0.6)
                    .foregroundStyle(Theme.ink)
                    .contentTransition(.opacity)
                    .id(isReady)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                Group {
                    if meals.isEmpty {
                        Text("L'IA compose tes repas, ça prend jusqu'à une minute.")
                    } else {
                        Text("\(meals.count) repas au menu").contentTransition(.numericText(value: Double(meals.count)))
                    }
                }
                .font(Theme.text(.body))
                .foregroundStyle(palette.ink)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 44)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) {
            VStack(spacing: 0) {
                palette.soft.padding(.top, -400)
                FieldEdge(palette: palette)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.3), value: isReady)
        .animation(reduceMotion ? nil : .snappy, value: meals.count)
    }

    /// Dernier plat reçu : chaque nouveau monte et chasse le précédent, dans un cadre fixe.
    @ViewBuilder private var latestMeal: some View {
        if let last = meals.last {
            let type = last.type ?? .lunch
            ZStack {
                HStack(spacing: 14) {
                    MealArtTile(type: type, arts: FoodArt.meal(name: last.name, ingredients: [], limit: 1), size: 54)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Format.weekdayName(week.startDay.adding(days: last.day)).capitalizedFirst)
                            .font(Theme.text(.footnote, .bold))
                            .foregroundStyle(type.palette.ink)
                        Text(last.name)
                            .font(Theme.text(.body, .semibold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .id(meals.count)
                .transition(.asymmetric(
                    insertion: .offset(y: 40).combined(with: .opacity),
                    removal: .offset(y: -40).combined(with: .opacity)
                ))
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.2), value: meals.count)
            .frame(maxWidth: .infinity, minHeight: 82)
            // Plat sortant coupé au bord de la carte.
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .background { RoundedRectangle(cornerRadius: 26, style: .continuous).fill(Theme.card).marketShadow() }
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private var kcalSummary: some View {
        if totalKcal > 0 {
            VStack(spacing: 4) {
                Text(Format.kcal(totalKcal))
                    .font(Theme.display(34, .heavy, relativeTo: .largeTitle)).tracking(-0.8)
                    .foregroundStyle(Theme.ink)
                    .rollingNumber(totalKcal)
                    .monospacedDigit()
                if let target = week.targetKcal {
                    Text("planifiées sur \(week.dayCount) jours, cible \(Format.kcal(Double(target * week.dayCount)))")
                        .font(Theme.text(.footnote))
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                }
            }
            .transition(.opacity)
        }
    }
}

/// Toque qui mijote : petit balancement tant que l'IA écrit.
private struct Simmer: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        content.phaseAnimator(isOn ? [-1.0, 1.0] : [0]) { view, side in
            view.rotationEffect(.degrees(side * 5), anchor: .bottom).offset(y: side * -2)
        } animation: { _ in .easeInOut(duration: 0.7) }
    }
}

/// Colonnes des jours : une assiette par repas attendu, servie dès que le plat arrive.
private struct DayGrid: View {
    let week: LiveWeek
    let meals: [LiveMeal]
    let isReady: Bool

    var body: some View {
        // Ordre de la journée par heure, comme le planning (jeûne intermittent : déjeuner d'abord).
        let byDay = Dictionary(grouping: meals, by: \.day).mapValues { dayMeals in
            var seen: [String: Int] = [:]
            return dayMeals.sorted { $0.clockMinutes < $1.clockMinutes }.map { meal in
                // Deux plats au même moment et à la même heure : rang ajouté pour garder des cases distinctes.
                let count = seen[meal.slotID, default: 0]
                seen[meal.slotID] = count + 1
                return Slot(id: "\(meal.slotID)#\(count)", meal: meal)
            }
        }
        let rows = max(week.mealsPerDay, byDay.values.map(\.count).max() ?? 0)
        let writing = meals.last?.day
        HStack(alignment: .top, spacing: 6) {
            ForEach(0..<week.dayCount, id: \.self) { column in
                let dayMeals = byDay[column] ?? []
                let isWriting = column == (writing ?? 0) && !isReady
                VStack(spacing: 8) {
                    Text(Format.weekdayShort(week.startDay.adding(days: column)))
                        .font(Theme.text(.footnote, isWriting ? .bold : .regular))
                        .foregroundStyle(isWriting ? Theme.ink : Theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    // Case identifiée par son plat (moment et heure) : un repas inséré avant glisse les autres.
                    ForEach(dayMeals, id: \.id) { slot in
                        GridTile(meal: slot.meal, column: column, isReady: isReady)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                    ForEach(dayMeals.count..<max(rows, dayMeals.count), id: \.self) { _ in
                        PlaceholderTile(active: isWriting)
                    }
                }
                .frame(maxWidth: 64)
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.spring(duration: 0.5, bounce: 0.45), value: meals.count)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHidden(true)
    }
}

/// Case de la grille : plat et identité stable.
private struct Slot {
    let id: String
    let meal: LiveMeal
}

private extension LiveMeal {
    /// Place d'un plat dans sa colonne, stable entre le flux et le planning enregistré.
    var slotID: String { "\(clockMinutes)-\(type?.rawValue ?? "?")" }
}

/// Plat arrivé : saute en place avec un petit anneau, puis vague générale quand la semaine est prête.
private struct GridTile: View {
    let meal: LiveMeal
    let column: Int
    let isReady: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = 0

    var body: some View {
        let still = reduceMotion
        let palette = (meal.type ?? .lunch).palette
        Circle()
            .fill(palette.soft)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                FoodImage(FoodArt.meal(name: meal.name, ingredients: [], limit: 1).first ?? "plat", size: 30)
            }
            .actionBurst(arrived, color: palette.ink, radius: 22)
            .keyframeAnimator(initialValue: 0.0, trigger: isReady) { view, lift in
                view.offset(y: still ? 0 : lift)
            } keyframes: { _ in
                KeyframeTrack {
                    LinearKeyframe(0, duration: Double(column) * 0.06 + 0.01)
                    SpringKeyframe(-10, duration: 0.18, spring: .snappy)
                    SpringKeyframe(0, duration: 0.4, spring: .bouncy)
                }
            }
            .onAppear { arrived += 1 }
    }
}

/// Assiette vide : pointillés qui palpitent dans la colonne en cours d'écriture.
private struct PlaceholderTile: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .strokeBorder(Theme.muted.opacity(0.4), style: StrokeStyle(lineWidth: 1.8, dash: [5, 4]))
            .aspectRatio(1, contentMode: .fit)
            .phaseAnimator(active && !reduceMotion ? [0.35, 1.0] : [1.0]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in .easeInOut(duration: 0.7) }
    }
}
