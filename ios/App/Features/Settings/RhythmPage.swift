import ShreddishCore
import SwiftUI

/// Rythme : horloge de la journée, repas par jour, temps de préparation, heures (spec 026), jeûne (spec 015), séance.
struct RhythmPage: View {
    @Bindable var preferences: Preferences
    /// Copie observée de la structure (gardée dans les réglages de l'appareil), dans l'ordre d'édition.
    @State private var slots: [DaySlot] = DayStructure.stored() ?? []

    private var isManual: Bool { !slots.isEmpty }
    private var suggestion: [DaySlot] { DayStructure.suggested(count: preferences.mealsPerDay, window: preferences.eatingWindow) }

    var body: some View {
        SubPage("Rythme", palette: Theme.carbs, spacing: 16) {
            DayClock(slots: isManual ? slots : suggestion, window: preferences.eatingWindow) { preferences.eatingWindow = $0 }
                .padding(.vertical, 4)
            RowCard {
                ControlRow(title: "Repas par jour", detail: String(localized: "Collations incluses")) {
                    MarketStepper(label: "Repas par jour", value: $preferences.mealsPerDay, range: Preferences.mealsPerDayRange) { "\($0)" }
                        .accessibilityIdentifier("mealsPerDay")
                }
                ControlRow(title: "Minutes par repas, au plus") {
                    MarketStepper(
                        label: "Minutes par repas, au plus", value: $preferences.maxPrepMinutes, range: Preferences.maxPrepMinutesRange, step: 5
                    ) { "\($0)" }
                        .accessibilityIdentifier("maxPrepMinutes")
                }
            }
            hours
            fasting
            training
        }
        // Nombre de repas ou fenêtre de jeûne changés : structure manuelle recalée.
        .onChange(of: preferences.mealsPerDay) { if isManual { save(suggestion) } }
        .onChange(of: preferences.eatingWindow) { if isManual { save(suggestion) } }
    }

    // MARK: Heures

    private var hours: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Heures des repas").font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
            SegmentBar(options: [.init(false, "Automatiques", id: "hours-auto"), .init(true, "Manuelles", id: "hours-manual")], selection: Binding(
                get: { isManual }, set: { save($0 ? suggestion : []) }
            ))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("dayStructureMode")
            if isManual {
                VStack(spacing: 0) {
                    ForEach(slots.indices, id: \.self) { index in
                        if index > 0 { Rectangle().fill(Theme.line).frame(height: 1) }
                        slotRow(index)
                    }
                }
            }
            NoteText(isManual
                ? LocalizedStringKey("Calée sur ton nombre de repas et ton jeûne ; ajuste le moment ou l'heure de chaque repas.")
                : LocalizedStringKey("L'IA choisit les repas et leurs heures."))
        }
        .marketCard()
    }

    private func slotRow(_ index: Int) -> some View {
        let slot = slots[index]
        return HStack(spacing: 12) {
            FoodImage(slot.type.dish, size: 38)
            Menu {
                ForEach(MealType.allCases, id: \.self) { type in Button(type.label) { change(index) { $0.type = type } } }
            } label: {
                HStack(spacing: 6) {
                    Text(slot.type.label).font(Theme.text(.body, .semibold))
                    Ico("down", size: 15)
                }
                .foregroundStyle(Theme.ink)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            Spacer(minLength: 0)
            TimePill(label: "Heure", minutes: Binding(get: { slot.minutes }, set: { minutes in change(index) { $0.minutes = minutes } }))
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("daySlot-\(index)")
    }

    private func change(_ index: Int, _ edit: (inout DaySlot) -> Void) {
        var next = slots
        edit(&next[index])
        withAnimation(Motion.snappy) { save(next) }
    }

    /// Enregistre dans l'ordre d'édition (lignes stables) ; vide : automatique.
    private func save(_ value: [DaySlot]) {
        withAnimation(Motion.snappy) { slots = value }
        preferences.dayStructure = value.isEmpty ? nil : value
    }

    // MARK: Jeûne, séance

    private var fasting: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(
                get: { preferences.eatingWindow != nil },
                set: { on in withAnimation(Motion.snappy) { preferences.eatingWindow = on ? .default : nil } }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Jeûne intermittent").font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                    if let window = preferences.eatingWindow {
                        NoteText("""
                            Repas entre \(Format.clock(window.startMinutes)) et \(Format.clock(window.endMinutes)), \
                            \(Format.duration(window.fastingMinutes)) de jeûne. S'applique aux prochains plannings.
                            """)
                    } else {
                        NoteText("Tous les repas dans une fenêtre horaire, par exemple de 12 h à 19 h 30.")
                    }
                }
            }
            .tint(Color(hex: 0x3B9157))
            .accessibilityIdentifier("fastingToggle")
            if let window = preferences.eatingWindow {
                HStack(spacing: 12) {
                    bound("Premier repas", window.startMinutes, id: "fastingStart") {
                        EatingWindow(startMinutes: $0, endMinutes: window.endMinutes)
                    }
                    bound("Dernier repas", window.endMinutes, id: "fastingEnd") {
                        EatingWindow(startMinutes: window.startMinutes, endMinutes: $0)
                    }
                }
            }
        }
        .marketCard()
    }

    private func bound(_ title: LocalizedStringKey, _ minutes: Int, id: String, update: @escaping (Int) -> EatingWindow) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            NoteText(title)
            TimePill(label: title, minutes: Binding(get: { minutes }, set: { value in withAnimation(Motion.snappy) { preferences.eatingWindow = update(value) } }))
                .accessibilityIdentifier(id)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var training: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: Binding(
                get: { preferences.trainingTimeMinutes != nil },
                set: { on in withAnimation(Motion.snappy) { preferences.trainingTimeMinutes = on ? 18 * 60 : nil } }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Séance à heure fixe").font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                    NoteText("Pour placer la collation protéinée.")
                }
            }
            .tint(Color(hex: 0x3B9157))
            .accessibilityIdentifier("trainingTimeToggle")
            if let minutes = preferences.trainingTimeMinutes {
                HStack {
                    Text("Séance vers").font(Theme.text(.body)).foregroundStyle(Theme.ink)
                    Spacer()
                    TimePill(label: "Séance vers", minutes: Binding(get: { minutes }, set: { preferences.trainingTimeMinutes = $0 }))
                }
            }
        }
        .marketCard()
    }
}

extension MealType {
    /// Dessin du moment, quand aucun plat n'est connu.
    var dish: String {
        switch self {
        case .breakfast: "avoine"
        case .lunch: "poulet"
        case .snack: "pomme"
        case .dinner: "oeuf"
        }
    }
}

/// Horloge de 24 h : arc du premier au dernier repas, un dessin par repas ; bornes du jeûne à glisser.
private struct DayClock: View {
    let slots: [DaySlot]
    let window: EatingWindow?
    let change: (EatingWindow) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let side: CGFloat = 306
    private static let ring: CGFloat = 128

    private var start: Int { window?.startMinutes ?? slots.map(\.minutes).min() ?? 8 * 60 }
    private var end: Int { window?.endMinutes ?? slots.map(\.minutes).max() ?? 20 * 60 }

    var body: some View {
        ZStack {
            Circle().fill(Theme.card).marketShadow()
            Circle().stroke(Theme.well, lineWidth: 22).frame(width: Self.ring * 2, height: Self.ring * 2)
            Circle()
                .trim(from: Double(start) / 1440, to: Double(end) / 1440)
                .stroke(window == nil ? Theme.carbs.bar : Theme.accent, style: StrokeStyle(lineWidth: 22, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: Self.ring * 2, height: Self.ring * 2)
            ForEach([0, 6, 12, 18], id: \.self) { hour in
                Text(verbatim: "\(hour) h").font(Theme.text(.footnote, .bold)).foregroundStyle(Theme.muted)
                    .offset(offset(hour * 60, radius: hour.isMultiple(of: 12) ? 46 : 48))
            }
            ForEach(Array(slots.enumerated()), id: \.offset) { _, slot in
                FoodImage(slot.type.dish, size: 42).offset(offset(slot.minutes, radius: 88))
            }
            if let window {
                handle(window.startMinutes) { EatingWindow(startMinutes: $0, endMinutes: window.endMinutes) }
                handle(window.endMinutes) { EatingWindow(startMinutes: window.startMinutes, endMinutes: $0) }
            }
        }
        .frame(width: Self.side, height: Self.side)
        .coordinateSpace(.named("dayClock"))
        .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.25), value: slots.map(\.minutes))
        .animation(reduceMotion ? nil : .spring(duration: 0.4, bounce: 0.2), value: window)
        .sensoryFeedback(.selection, trigger: window)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)
    }

    private func offset(_ minutes: Int, radius: CGFloat) -> CGSize {
        let angle = Double(minutes) / 1440 * 2 * .pi
        return CGSize(width: radius * sin(angle), height: -radius * cos(angle))
    }

    private func handle(_ minutes: Int, update: @escaping (Int) -> EatingWindow) -> some View {
        Circle().fill(Theme.card).overlay { Circle().strokeBorder(Theme.accent, lineWidth: 5) }
            .frame(width: 34, height: 34)
            .contentShape(Circle().inset(by: -10))
            .offset(offset(minutes, radius: Self.ring))
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("dayClock")).onChanged { drag in
                let x = drag.location.x - Self.side / 2, y = Self.side / 2 - drag.location.y
                var turn = atan2(x, y) / (2 * .pi)
                if turn < 0 { turn += 1 }
                let next = update(min(Int((turn * 96).rounded()) * 15, 1425))
                if next != window { change(next) }
            })
    }
}
