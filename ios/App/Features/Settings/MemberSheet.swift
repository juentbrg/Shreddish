import ShreddishCore
import SwiftData
import SwiftUI

/// Ajout ou modification d'une personne : portion choisie sur l'assiette, ou calculée depuis son profil.
struct MemberSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let member: HouseholdMember?
    let mainKcal: Int
    var remove: (() -> Void)?
    let onSave: (HouseholdMember) -> Void

    @State private var name = ""
    @State private var portion = 1.0
    @State private var useProfile = false
    @State private var sex = Sex.female
    @State private var birthDate = Calendar.current.date(byAdding: .year, value: -30, to: .now) ?? .now
    @State private var height = ""
    @State private var weight = ""
    @State private var daily = MemberActivity.standard.daily
    @State private var training = MemberActivity.standard.training
    @State private var goal = Goal.recomp
    @State private var allergies: [String] = []
    @State private var isConfirmingRemoval = false
    /// État à l'ouverture : fiche modifiée jamais perdue d'un glissement.
    @State private var opened: [String]?

    var body: some View {
        MarketSheet(
            member == nil ? "Nouvelle personne" : "Modifier", subtitle: calculated, closeLabel: "Annuler", spacing: 22
        ) {
            FieldBox(label: "Prénom") {
                TextField("Prénom", text: $name).textContentType(.givenName).accessibilityIdentifier("memberName")
            }
            if !useProfile { plate }
            RowCard {
                ToggleRow(title: "Calculer sa portion", detail: "Depuis sa taille, son poids et son objectif", isOn: $useProfile.animation(Motion.snappy))
                    .accessibilityIdentifier("memberUseProfile")
            }
            if useProfile { profile }
            section("Ses allergies") {
                AllergyPicker(items: $allergies)
                NoteText("Mêmes repas pour tout le foyer : ses allergies sont vérifiées sur chacun, comme les tiennes.").padding(.horizontal, 4)
            }
            if useProfile, let member { MemberWeights(memberID: member.id) }
            if remove != nil {
                Button("Retirer \(name) du foyer") { isConfirmingRemoval = true }
                    .buttonStyle(.market(.danger))
                    .accessibilityIdentifier("removeMember")
            }
        } footer: {
            Button("Enregistrer", action: save)
                .buttonStyle(.market)
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || (useProfile && draft == nil))
                .accessibilityIdentifier("saveMember")
        }
        .onAppear {
            guard opened == nil else { return }
            load()
            opened = snapshot
        }
        .interactiveDismissDisabled(opened != nil && opened != snapshot)
        .sheet(isPresented: $isConfirmingRemoval) {
            ConfirmSheet(
                glyph: .icon("trash"), title: Text("Retirer \(name) du foyer ?"),
                message: Text("Son journal et ses pesées sont supprimés. Les courses sont recalculées."), confirm: "Retirer",
                confirmID: "confirmRemoveMember"
            ) {
                remove?()
                dismiss()
            }
        }
    }

    /// « 1 480 kcal par jour : 0,75 portion. »
    private var calculated: String? {
        guard useProfile else { return nil }
        guard let draft, let targets = draft.targets(clock: model.clock) else {
            // Portion au choix pour un enfant : le calcul ne vaut que pour un adulte.
            let years = Calendar.current.dateComponents([.year], from: birthDate, to: model.clock.now).year ?? 0
            if years < 18 { return String(localized: "Calcul réservé aux adultes : choisis plutôt sa portion à la main.") }
            guard !height.isEmpty, !weight.isEmpty else { return String(localized: "Taille et poids pour calculer sa portion.") }
            return String(localized: "Vérifie son âge (18 à 90 ans), sa taille (120 à 230 cm) et son poids (35 à 250 kg).")
        }
        return String(localized: "\(Format.kcal(Double(targets.targetKcal))) par jour : \(Format.portion(draftPortion(draft))).")
    }

    private func section(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHead(title, size: 21)
            content()
        }
    }

    // MARK: Portion choisie

    private var plate: some View {
        VStack(spacing: 10) {
            PortionPlate(portion: portion).frame(height: 190)
            HStack {
                RoundButton("Moins", icon: "minus", side: 58) { step(-0.25) }.disabled(portion <= HouseholdMember.portionRange.lowerBound)
                VStack(spacing: 2) {
                    Text(verbatim: Format.portion(portion)).font(Theme.display(28, .heavy, relativeTo: .title2)).tracking(-0.7)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(Theme.ink).contentTransition(.numericText()).multilineTextAlignment(.center)
                    Text(comparison).font(Theme.text(.footnote)).foregroundStyle(Theme.leaf.ink)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("memberPortion")
                RoundButton("Plus", icon: "plus", side: 58) { step(0.25) }.disabled(portion >= HouseholdMember.portionRange.upperBound)
            }
            NoteText("1 = même assiette que toi, 0,5 = enfant ou petit appétit.").multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .softCard(Theme.leaf)
        .sensoryFeedback(.selection, trigger: portion)
    }

    private var comparison: LocalizedStringKey {
        switch portion {
        case ..<0.7: "Enfant ou petit appétit"
        case ..<1: "Un peu moins que toi"
        case 1: "Comme toi"
        default: "Un peu plus que toi"
        }
    }

    private func step(_ delta: Double) {
        let range = HouseholdMember.portionRange
        withAnimation(.spring(duration: 0.4, bounce: 0.35)) { portion = min(max(portion + delta, range.lowerBound), range.upperBound) }
    }

    // MARK: Profil

    private var profile: some View {
        VStack(alignment: .leading, spacing: 22) {
            BodyCard(sex: $sex, birthDate: $birthDate, height: $height, weight: $weight)
            section("Objectif") { GoalPicker(goal: $goal) }
            // Même échelle que l'onboarding : activité hors sport, puis entraînement.
            section("Au quotidien, hors sport") { DailyActivityPicker(level: $daily) }
            section("Entraînement") { TrainingCard(training: $training, weightKg: Format.parse(weight)) }
        }
    }

    /// Membre temporaire pour le calcul, nil si le profil est incomplet ou invalide.
    private var draft: HouseholdMember? {
        guard let heightCm = Format.parse(height), let weightKg = Format.parse(weight) else { return nil }
        let draft = HouseholdMember(name: name)
        // Valeur enregistrée reprise : une activité non modifiée garde son calcul (ancien niveau compris).
        draft.activityRaw = member?.activityRaw
        fill(draft, heightCm: heightCm, weightKg: weightKg)
        return draft.targets(clock: model.clock) == nil ? nil : draft
    }

    private func draftPortion(_ draft: HouseholdMember) -> Double {
        draft.refreshPortion(mainKcal: mainKcal, clock: model.clock)
        return draft.portion
    }

    private func fill(_ target: HouseholdMember, heightCm: Double?, weightKg: Double?) {
        target.sexRaw = sex.rawValue
        target.birthDate = birthDate
        target.heightCm = heightCm
        target.weightKg = weightKg
        target.activity = MemberActivity(daily: daily, training: training)
        target.goalRaw = goal.rawValue
    }

    private var snapshot: [String] {
        [name, "\(portion)", "\(useProfile)", sex.rawValue, "\(birthDate.timeIntervalSince1970)", height, weight, "\(daily)", "\(training)",
         goal.rawValue] + allergies
    }

    private func load() {
        guard let member else { return }
        name = member.name
        portion = member.portion
        useProfile = member.hasProfile
        if let raw = member.sexRaw, let value = Sex(rawValue: raw) { sex = value }
        if let date = member.birthDate { birthDate = date }
        height = member.heightCm.map { Format.number($0, digits: 0) } ?? ""
        weight = member.weightKg.map { Format.number($0) } ?? ""
        if let value = member.activity {
            daily = value.daily
            training = value.training
        }
        if let raw = member.goalRaw, let value = Goal(rawValue: raw) { goal = value }
        allergies = member.allergyList
    }

    private func save() {
        let target = member ?? HouseholdMember(name: "", createdAt: model.clock.now)
        target.name = name.trimmingCharacters(in: .whitespaces)
        target.allergyList = allergies
        if useProfile {
            let previous = target.weightKg
            fill(target, heightCm: Format.parse(height), weightKg: Format.parse(weight))
            target.refreshPortion(mainKcal: mainKcal, clock: model.clock)
            // Nouveau poids : pesée du jour, pour suivre ses progrès (FR-1704).
            if let kg = target.weightKg, kg != previous || MemberWeight.history(of: target.id, in: context).isEmpty {
                MemberWeight.record(kg, for: target, mainKcal: mainKcal, clock: model.clock, in: context)
            }
        } else {
            target.sexRaw = nil
            target.heightCm = nil
            target.weightKg = nil
            target.portion = portion
        }
        onSave(target)
        dismiss()
    }
}

/// Assiette garnie, plus ou moins remplie selon la portion.
private struct PortionPlate: View {
    let portion: Double

    var body: some View {
        let fill = 46 + 78 * min(portion, 2) / 2
        ZStack {
            Circle().fill(Theme.card).frame(width: 172, height: 172).marketShadow()
            Circle().strokeBorder(Theme.line, lineWidth: 2).frame(width: 134, height: 134)
            ZStack {
                sector(0, Theme.leaf.bar)
                sector(1, Theme.protein.bar)
                sector(2, Theme.carbs.bar)
            }
            .frame(width: fill, height: fill)
        }
        .accessibilityHidden(true)
    }

    private func sector(_ index: Int, _ color: Color) -> some View {
        GeometryReader { proxy in
            let center = CGPoint(x: proxy.size.width / 2, y: proxy.size.height / 2), start = Double(index) * 120 - 90
            Path {
                $0.move(to: center)
                $0.addArc(center: center, radius: proxy.size.width / 2, startAngle: .degrees(start), endAngle: .degrees(start + 120), clockwise: false)
                $0.closeSubpath()
            }
            .fill(color)
        }
    }
}

/// Pesées d'un membre : les dernières et l'évolution depuis la première.
private struct MemberWeights: View {
    @Query private var weights: [MemberWeight]

    init(memberID: UUID) {
        _weights = Query(filter: #Predicate<MemberWeight> { $0.memberID == memberID }, sort: \.dayKey, order: .reverse)
    }

    var body: some View {
        if !weights.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHead("Pesées", size: 21)
                RowCard {
                    ForEach(weights.prefix(5)) { entry in
                        HStack {
                            Text(Format.shortDate(entry.day)).font(Theme.text(.body)).foregroundStyle(Theme.ink)
                            Spacer()
                            Text(verbatim: "\(Format.number(entry.weightKg)) kg").font(Theme.display(18, .bold, relativeTo: .headline))
                                .foregroundStyle(Theme.ink)
                        }
                        .frame(minHeight: 50)
                        .accessibilityElement(children: .combine)
                    }
                }
                Group {
                    if let first = weights.last, let last = weights.first, weights.count > 1 {
                        NoteText("\(Format.signed(last.weightKg - first.weightKg, digits: 1)) kg depuis le \(Format.shortDate(first.day)).")
                    } else {
                        NoteText("Change son poids plus haut pour enregistrer une pesée.")
                    }
                }
                .padding(.horizontal, 4)
            }
        }
    }
}
