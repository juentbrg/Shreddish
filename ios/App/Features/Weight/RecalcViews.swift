import ShreddishCore
import SwiftData
import SwiftUI

/// Recalcul des cibles avec le nouveau poids, à la suite d'une pesée (FR-017).
struct RecalcSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.dayKey) private var entries: [WeightEntry]
    @AppStorage(WeightRecalc.dismissedKey) private var dismissed = ""
    let weight: Double
    let profile: Profile

    var body: some View {
        ConfirmSheet(
            glyph: .food("balance"), palette: Theme.leaf, title: Text("Recalculer avec \(Format.number(weight)) kg ?"),
            message: WeightRecalc.current(profile, clock: model.clock), confirm: "Recalculer mes cibles", cancel: "Plus tard",
            confirmID: "recalcTargets"
        ) {
            WeightRecalc.apply(weight, to: profile, in: context)
        } onCancel: {
            if let last = entries.last { dismissed = WeightRecalc.key(last) }
        }
    }
}

/// Dernière pesée différente du poids du profil, notée ailleurs (montre, Apple Santé) ou remise à plus tard : proposition posée
/// dans la page, tant qu'elle n'est pas refusée.
struct RecalcProposal: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \WeightEntry.dayKey) private var entries: [WeightEntry]
    @Query private var profiles: [Profile]
    /// Pesée (jour et poids) dont le recalcul a été remis à plus tard : pas reproposée.
    @AppStorage(WeightRecalc.dismissedKey) private var dismissed = ""

    var body: some View {
        if let last = entries.last, let profile = profiles.first, abs(profile.weightKg - last.weightKg) >= 0.1,
           WeightRecalc.key(last) != dismissed {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    FoodImage("balance", size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Recalculer avec \(Format.number(last.weightKg)) kg ?")
                            .font(Theme.display(20, .bold, relativeTo: .headline)).foregroundStyle(Theme.ink)
                        WeightRecalc.current(profile, clock: model.clock).font(Theme.text(.subheadline)).foregroundStyle(Theme.leaf.ink)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 8) {
                    Button("Recalculer mes cibles") {
                        withAnimation(Motion.snappy) { WeightRecalc.apply(last.weightKg, to: profile, in: context) }
                    }
                    .buttonStyle(.market(.tinted(Theme.leaf), small: true))
                    .accessibilityIdentifier("recalcTargetsCard")
                    Button("Plus tard") { withAnimation(Motion.snappy) { dismissed = WeightRecalc.key(last) } }
                        .buttonStyle(.market(.card, small: true, hugging: true))
                }
            }
            .softCard(Theme.leaf, padding: 16)
            .transition(.opacity)
        }
    }
}

@MainActor
enum WeightRecalc {
    static let dismissedKey = "weightRecalcDismissed"

    static func key(_ entry: WeightEntry) -> String { "\(entry.dayKey)=\(entry.weightKg)" }

    static func current(_ profile: Profile, clock: any AppClock) -> Text {
        guard let targets = profile.targets(clock: clock) else { return Text(verbatim: "") }
        return Text("Cible actuelle : \(Format.kcal(Double(targets.targetKcal))), calculée sur \(Format.number(profile.weightKg)) kg.")
    }

    static func apply(_ weight: Double, to profile: Profile, in context: ModelContext) {
        profile.weightKg = weight
        try? context.save()
    }
}
