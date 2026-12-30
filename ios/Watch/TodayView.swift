import SwiftUI

/// Écran principal : assiette du jour (kcal restantes au centre), repas à cocher, pesée.
struct TodayView: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        NavigationStack {
            // Sans cible : téléphone sans profil (accueil, « Tout supprimer »).
            if let day = store.today, day.targetKcal > 0 { today(day) } else { empty }
        }
    }

    private func today(_ day: WatchDay) -> some View {
        ScrollView {
            VStack(spacing: 8) {
                summary(day).containerRelativeFrame(.vertical) { height, _ in height * 0.96 }
                if day.meals.isEmpty {
                    Text("Pas de planning").font(WatchTheme.text(14)).foregroundStyle(WatchTheme.muted)
                }
                ForEach(day.meals) { MealCard(meal: $0) }
                NavigationLink {
                    WeightEntryView(start: day.lastWeightKg ?? 75)
                } label: {
                    HStack(spacing: 8) {
                        GlanceFood(name: "balance", size: 30)
                        Text(day.weighedToday ? "Pesée faite" : "Pesée du jour").font(WatchTheme.text(15, .bold)).foregroundStyle(WatchTheme.paper)
                        Spacer(minLength: 0)
                        if day.weighedToday { Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(WatchTheme.leaf.ink) }
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 48)
                    .background(WatchTheme.palette("snack").soft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 2)
        }
        .defaultScrollAnchor(start)
    }

    /// Captures de la fiche App Store (`-demo -demo-repas`) : page ouverte sur les repas. Debug seulement.
    private var start: UnitPoint? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-demo-repas") { return UnitPoint(x: 0.5, y: 0.52) }
        #endif
        return nil
    }

    private func summary(_ day: WatchDay) -> some View {
        let kcal = max(0, day.targetKcal - day.eatenKcal), protein = max(0, day.targetProteinG - day.eatenProteinG)
        return VStack(spacing: 6) {
            GlancePlate(meals: day.meals, next: DayGlance(day).next?.id, style: WatchTheme.plateStyle) {
                VStack(spacing: -3) {
                    Text(kcal, format: .number).font(WatchTheme.display(25)).foregroundStyle(WatchTheme.paper)
                        .contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.6)
                    Text(verbatim: "kcal").font(WatchTheme.text(11)).foregroundStyle(WatchTheme.muted)
                }
            }
            Text("\(protein) g de protéines").font(WatchTheme.text(14, .semibold)).foregroundStyle(WatchTheme.leaf.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reste à manger")
        .accessibilityValue(Text(verbatim: "\(kcal) kcal, \(protein) g"))
    }

    private var empty: some View {
        ScrollView {
            VStack(spacing: 16) {
                RadishView(height: 104, mood: .asleep).rotationEffect(.degrees(24))
                Text("Ouvre Shreddish sur ton iPhone pour envoyer ta journée.").font(WatchTheme.text(14)).foregroundStyle(WatchTheme.paper)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
        }
    }
}

/// Repas : dessin, heure, nom, boutons mangé et sauté.
private struct MealCard: View {
    @Environment(WatchStore.self) private var store
    let meal: WatchDay.Meal

    var body: some View {
        let palette = WatchTheme.palette(meal.type)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                GlanceFood(name: meal.arts?.first ?? "plat", size: 30)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: meal.time ?? meal.typeLabel).font(WatchTheme.text(12, relativeTo: .caption)).foregroundStyle(palette.ink)
                    Text(verbatim: meal.name).font(WatchTheme.text(15, .bold)).foregroundStyle(WatchTheme.paper)
                        .strikethrough(meal.status == "skipped").opacity(meal.status == "skipped" ? 0.6 : 1)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 6) {
                button("eaten", symbol: "checkmark", label: "Mangé", fill: WatchTheme.check)
                button("skipped", symbol: "xmark", label: "Sauté", fill: Color(white: 0.42))
            }
        }
        .padding(10)
        .background(palette.soft, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .sensoryFeedback(.success, trigger: meal.status) { _, new in new == "eaten" }
    }

    private func button(_ status: String, symbol: String, label: LocalizedStringKey, fill: Color) -> some View {
        let isOn = meal.status == status
        return Button {
            withAnimation(.spring(duration: 0.35, bounce: 0.4)) { store.setStatus(meal, status) }
        } label: {
            Image(systemName: symbol).font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(isOn ? fill : .white.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Pesée à la Digital Crown, au dixième de kilo.
struct WeightEntryView: View {
    @Environment(WatchStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var kg: Double

    init(start: Double) {
        _kg = State(initialValue: start)
    }

    var body: some View {
        VStack(spacing: 2) {
            GlanceFood(name: "balance", size: 44)
            Text(kg.formatted(.number.precision(.fractionLength(1)))).font(WatchTheme.display(46, relativeTo: .largeTitle))
                .foregroundStyle(WatchTheme.paper).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .focusable()
                .digitalCrownRotation($kg, from: 35, through: 250, by: 0.1, sensitivity: .low, isHapticFeedbackEnabled: true)
                .accessibilityValue(Text(verbatim: "\(kg.formatted(.number.precision(.fractionLength(1)))) kg"))
            Text(verbatim: "kg").font(WatchTheme.text(13)).foregroundStyle(WatchTheme.muted).accessibilityHidden(true)
            Button {
                store.logWeight((kg * 10).rounded() / 10)
                dismiss()
            } label: {
                Text("Enregistrer").font(WatchTheme.text(15, .bold)).foregroundStyle(WatchTheme.onAccent)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(WatchTheme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
        }
        .navigationTitle("Pesée")
    }
}
