import ShreddishCore
import SwiftUI

/// Génération de la semaine en direct (spec 017, FR-1717) : grille des jours qui se remplit plat par plat,
/// dernier plat reçu, kcal qui montent, puis « Ta semaine est prête ». Fond animé, coupé avec
/// « Réduire les animations ».
struct WeekGenerationView: View {
    let week: LiveWeek
    let meals: [LiveMeal]
    let isReady: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var totalKcal: Double { meals.compactMap(\.kcal).reduce(0, +) }

    var body: some View {
        ZStack {
            GenerationBackdrop(animated: !reduceMotion)
                .ignoresSafeArea()
            ScrollView {
                VStack(spacing: 22) {
                    GenerationBadge(isReady: isReady)
                        .padding(.top, 36)
                    header
                    DayGrid(week: week, meals: meals, isReady: isReady)
                    latestMeal
                    kcalSummary
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .frame(maxWidth: Theme.readableWidth)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .sensoryFeedback(.impact(flexibility: .soft, intensity: 0.5), trigger: meals.count)
        .sensoryFeedback(.success, trigger: isReady) { _, ready in ready }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("weekGeneration")
    }

    private var header: some View {
        VStack(spacing: 6) {
            Text(isReady ? "Ta semaine est prête" : "Préparation de ta semaine…")
                .font(Theme.display(28, .heavy, relativeTo: .title))
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.center)
                .contentTransition(.opacity)
                .id(isReady)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            Group {
                if meals.isEmpty {
                    Text("L'IA compose tes repas, ça prend jusqu'à une minute.")
                } else {
                    Text(meals.count > 1 ? "\(meals.count) plats au menu" : "\(meals.count) plat au menu")
                        .contentTransition(.numericText(value: Double(meals.count)))
                }
            }
            .font(Theme.text(.subheadline, .semibold))
            .foregroundStyle(meals.isEmpty ? Theme.muted : Theme.accent)
            .multilineTextAlignment(.center)
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.3), value: isReady)
        .animation(reduceMotion ? nil : .snappy, value: meals.count)
    }

    /// Dernier plat reçu : chaque nouveau monte et chasse le précédent, dans un cadre fixe.
    @ViewBuilder private var latestMeal: some View {
        if let last = meals.last {
            ZStack {
                HStack(spacing: 12) {
                    MealTile(type: last.type ?? .lunch, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(Format.weekdayLong(week.startDay.adding(days: last.day)).capitalizedFirst)
                            .font(Theme.text(.caption, .bold))
                            .foregroundStyle((last.type ?? .lunch).tileColors.ink)
                        Text(last.name)
                            .font(Theme.text(.headline, .bold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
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
            .frame(maxWidth: .infinity)
            .frame(height: 70)
            .background(Theme.card)
            // Plat sortant coupé au bord de la carte.
            .mask(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private var kcalSummary: some View {
        if totalKcal > 0 {
            VStack(spacing: 4) {
                Text(Format.kcal(totalKcal))
                    .font(Theme.display(34, .heavy, relativeTo: .largeTitle))
                    .foregroundStyle(Theme.ink)
                    .rollingNumber(totalKcal)
                    .monospacedDigit()
                if let target = week.targetKcal {
                    Text("planifiées sur \(week.dayCount) jours · cible \(Format.kcal(Double(target * week.dayCount)))")
                        .font(Theme.text(.footnote))
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                }
            }
            .transition(.opacity)
        }
    }
}

/// Pastille du haut : couverts qui respirent pendant la génération, sceau qui éclate une fois prête.
private struct GenerationBadge: View {
    let isReady: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var readyTick = 0

    var body: some View {
        ZStack {
            if !isReady && !reduceMotion {
                // Ondes qui partent du centre tant que l'IA écrit.
                ForEach(0..<2, id: \.self) { index in
                    Circle()
                        .stroke(Theme.accent.opacity(0.35), lineWidth: 2)
                        .frame(width: 84, height: 84)
                        .phaseAnimator([false, true]) { view, expanded in
                            view.scaleEffect(expanded ? 1.6 : 1).opacity(expanded ? 0 : 1)
                        } animation: { expanded in
                            expanded ? .easeOut(duration: 1.6).delay(Double(index) * 0.8) : .linear(duration: 0)
                        }
                }
            }
            Circle()
                .fill(isReady ? Theme.success : Theme.accent)
                .frame(width: 84, height: 84)
            Image(systemName: isReady ? "checkmark" : "fork.knife")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .contentTransition(.symbolEffect(.replace))
                .symbolEffect(.bounce, options: .repeat(reduceMotion || isReady ? 0 : 100).speed(0.6), value: isReady)
        }
        .actionPop(readyTick)
        .actionBurst(readyTick, color: Theme.success, radius: 46)
        .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.35), value: isReady)
        .onChange(of: isReady) { _, ready in if ready { readyTick += 1 } }
        .accessibilityHidden(true)
    }
}

/// Colonnes des jours : une case par repas attendu, remplie dès que le plat arrive.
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
                VStack(spacing: 6) {
                    Text(Format.weekdayShort(week.startDay.adding(days: column)).prefix(3).uppercased())
                        .font(Theme.text(.caption2, .bold))
                        .foregroundStyle(column == writing && !isReady ? Theme.accent : Theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    // Case identifiée par son plat (moment et heure) : un repas inséré avant glisse les autres.
                    ForEach(dayMeals, id: \.id) { slot in
                        GridTile(type: slot.meal.type ?? .lunch, column: column, isReady: isReady)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                    ForEach(dayMeals.count..<max(rows, dayMeals.count), id: \.self) { _ in
                        PlaceholderTile(active: column == (writing ?? 0) && !isReady)
                    }
                }
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
                .background(
                    column == writing && !isReady ? Theme.card : Theme.card.opacity(0.55),
                    in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                )
            }
        }
        .animation(.spring(duration: 0.5, bounce: 0.45), value: meals.count)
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
    let type: MealType
    let column: Int
    let isReady: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = 0

    var body: some View {
        let still = reduceMotion
        MealTile(type: type, size: 34)
            .actionBurst(arrived, color: type.tileColors.ink, radius: 17)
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

/// Case vide : pointillés qui palpitent dans la colonne en cours d'écriture.
private struct PlaceholderTile: View {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Theme.muted.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            .frame(width: 34, height: 34)
            .phaseAnimator(active && !reduceMotion ? [0.35, 1.0] : [1.0]) { view, opacity in
                view.opacity(opacity)
            } animation: { _ in .easeInOut(duration: 0.7) }
    }
}

/// Fond : papier de l'app, taches de couleur qui dérivent lentement.
private struct GenerationBackdrop: View {
    let animated: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animated)) { timeline in
            let time = animated ? timeline.date.timeIntervalSinceReferenceDate : 0
            let drift = { (speed: Double, phase: Double) -> Float in Float(0.5 + 0.18 * sin(time * speed + phase)) }
            MeshGradient(
                width: 3, height: 3,
                points: [
                    [0, 0], [0.5, 0], [1, 0],
                    [0, 0.5], [drift(0.5, 0), drift(0.4, 1.3)], [1, 0.5],
                    [0, 1], [0.5, 1], [1, 1],
                ],
                colors: [
                    Theme.paper, Theme.wheat, Theme.paper,
                    Theme.tomatoSoft, Theme.paper, Theme.successSoft,
                    Theme.paper, Theme.sky, Theme.paper,
                ]
            )
        }
    }
}
