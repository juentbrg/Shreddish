import ShreddishCore
import SwiftData
import SwiftUI

/// Foyer (spec 017, FR-1704) : une assiette par personne autour de la table, mêmes plats pour tous, courses pour tout le foyer.
struct HouseholdView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \HouseholdMember.createdAt) var members: [HouseholdMember]
    @Query var profiles: [Profile]
    @State private var editing: HouseholdMember?
    @State private var adding = false
    /// Retiré une fois sa fiche fermée : elle le lit encore pendant l'animation.
    @State private var leaving: HouseholdMember?

    private var mainKcal: Int { profiles.first?.targets(clock: model.clock)?.targetKcal ?? 0 }

    var body: some View {
        SubPage(
            "Mon foyer", subtitle: String(localized: "Mêmes repas pour tout le monde : quantités, courses et budget pour tout le foyer."),
            palette: Theme.plum, spacing: 28
        ) {
            VStack(spacing: 14) {
                table
                if members.isEmpty {
                    Button { adding = true } label: { IconText("Ajouter une personne", icon: "plus") }
                        .buttonStyle(.market)
                        .accessibilityIdentifier("addMember")
                    NoteText("Quantités, courses et budget s'adaptent à tout le foyer.").multilineTextAlignment(.center)
                } else {
                    NoteText(String(localized: "\(members.count + 1) personnes") + ", "
                        + String(localized: "\(Format.portion(Household.portions(members))) par repas"))
                    NoteText("Tes macros restent calculées pour ta portion.").multilineTextAlignment(.center)
                }
                if model.cloud.isEnabled {
                    NoteText("Ton foyer ne passe pas par iCloud : ajoute-le aussi sur tes autres appareils, les courses en dépendent.")
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
            if !members.isEmpty { journals }
        }
        .sheet(isPresented: $adding) {
            MemberSheet(member: nil, mainKcal: mainKcal) { member in
                context.insert(member)
                saveAndRebuild()
            }
        }
        .sheet(item: $editing, onDismiss: {
            guard let member = leaving else { return }
            leaving = nil
            remove(member)
        }, content: { member in
            MemberSheet(member: member, mainKcal: mainKcal, remove: { leaving = member }) { _ in saveAndRebuild() }
        })
        .onAppear {
            for member in members { member.refreshPortion(mainKcal: mainKcal, clock: model.clock) }
        }
    }

    // MARK: Table

    private var table: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 18) {
            seat(name: String(localized: "Toi"), index: 0, portion: 1)
            ForEach(Array(members.enumerated()), id: \.element.id) { index, member in
                Button { editing = member } label: { seat(name: Self.name(member), index: index + 1, portion: member.portion) }
                    .buttonStyle(SpringPressStyle())
                    .accessibilityIdentifier("member-\(member.name)")
            }
            if members.isEmpty {
                Circle().strokeBorder(Theme.budget.ink.opacity(0.5), style: StrokeStyle(lineWidth: 3, dash: [7, 7])).frame(width: 96, height: 96)
                    .accessibilityHidden(true)
            } else {
                Button { adding = true } label: {
                    VStack(spacing: 10) {
                        Ico("plus", size: 26)
                            .frame(width: 84, height: 84)
                            .overlay { Circle().strokeBorder(Theme.budget.ink.opacity(0.5), style: StrokeStyle(lineWidth: 3, dash: [7, 7])) }
                        Text("Ajouter").font(Theme.text(.body, .bold))
                    }
                    .foregroundStyle(Theme.budget.ink)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SpringPressStyle())
                .accessibilityLabel("Ajouter une personne")
                .accessibilityIdentifier("addMember")
            }
        }
        .animation(Motion.snappy, value: members.count)
        .softCard(Theme.budget)
    }

    /// Assiette dont la taille suit la portion.
    private func seat(name: String, index: Int, portion: Double) -> some View {
        let side = 74 + 48 * min(max(portion, 0.25), 1.5) / 1.5 * 1.1
        return VStack(spacing: 8) {
            ZStack {
                Circle().fill(Theme.card).marketShadow()
                Circle().strokeBorder(Theme.line, lineWidth: 2).padding(side * 0.12)
                PersonBadge(name: name, index: index, side: side * 0.56)
            }
            .frame(width: side, height: side)
            VStack(spacing: 0) {
                Text(verbatim: name).font(Theme.text(.body, .bold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(verbatim: Format.portion(portion)).font(Theme.text(.footnote)).foregroundStyle(Theme.budget.ink)
            }
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    static func name(_ member: HouseholdMember) -> String { member.name.isEmpty ? String(localized: "Sans nom") : member.name }

    // MARK: Journal

    private var journals: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead("Journal du foyer", note: String(localized: "Aujourd'hui"))
            RowCard {
                ForEach(Array(members.enumerated()), id: \.element.id) { index, member in
                    NavigationLink { MemberJournalView(member: member) } label: {
                        MarketRow(title: Text(verbatim: Self.name(member)), detail: eaten(member)) {
                            PersonBadge(name: member.name, index: index + 1, side: 44)
                        } trailing: { RowChevron() }
                    }
                    .buttonStyle(PressableStyle())
                    .accessibilityIdentifier("memberJournal-\(member.name)")
                }
            }
            NoteText("Ce que chacun a mangé aujourd'hui, à sa portion.").padding(.horizontal, 4)
        }
    }

    private func eaten(_ member: HouseholdMember) -> String {
        let kcal = MemberIntake.total(of: member.id, on: model.today, in: context).kcal
        guard let target = member.targets(clock: model.clock)?.targetKcal else { return Format.kcal(kcal) }
        return String(localized: "\(Format.kcal(kcal)) sur \(Format.number(Double(target), digits: 0))")
    }

    // MARK: Enregistrement

    private func remove(_ member: HouseholdMember) {
        MemberWeight.deleteAll(of: member.id, in: context)
        MemberIntake.deleteAll(of: member.id, in: context)
        withAnimation(Motion.snappy) { context.delete(member) }
        saveAndRebuild()
    }

    private func saveAndRebuild() {
        try? context.save()
        PlanStore.rebuildActiveShoppingLists(in: context)
    }
}
