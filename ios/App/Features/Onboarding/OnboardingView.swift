import ShreddishCore
import SwiftData
import SwiftUI

/// Premier lancement (spec 035) : accueil et avertissements (FR-005), une question par écran (US1), courses (spec 027,
/// FR-2721), accord pour l'envoi à OpenAI (spec 017, FR-1714), puis la cible : la première génération n'est pas interrompue.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = Step.welcome
    @State private var goesBack = false
    @State private var draft: ProfileDraft?
    /// Préférences du premier lancement, enregistrées avec le profil.
    @State private var preferences = Prices.shared.newPreferences()
    /// Accord déjà donné : étape sautée, et compte des étapes fixé au départ.
    @State private var asksConsent = !AIConsent.isGranted

    enum Step: Int, CaseIterable {
        case welcome, goal, body, activity, sport, shopping, consent, target
    }

    var body: some View {
        let binding = Binding(get: { draft ?? ProfileDraft(clock: model.clock) }, set: { draft = $0 })
        ZStack {
            Theme.paper.ignoresSafeArea()
            screen(binding)
                .id(step)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .move(edge: goesBack ? .leading : .trailing), removal: .move(edge: goesBack ? .trailing : .leading)
                ).combined(with: .opacity))
        }
        .sensoryFeedback(.impact(weight: .light), trigger: step)
        .onAppear {
            #if DEBUG
            if let raw = UserDefaults.standard.string(forKey: "uitest-step").flatMap(Int.init), let shown = Step(rawValue: raw) { step = shown }
            #endif
        }
    }

    @ViewBuilder private func screen(_ draft: Binding<ProfileDraft>) -> some View {
        switch step {
        case .welcome: WelcomeView { go(.goal) }
        case .goal:
            page("Tu vises quoi ?", String(localized: "Modifiable à tout moment."), Theme.action) {
                GoalPicker(goal: draft.goal)
            }
        case .body:
            page("Parle-moi de toi", String(localized: "Reste sur ton appareil, jamais envoyé."), Theme.fat, isValid: isValid(draft.wrappedValue)) {
                BodyStep(draft: draft, clock: model.clock)
            }
        case .activity:
            page("Tu bouges beaucoup ?", String(localized: "Hors sport, au quotidien."), Theme.carbs) {
                DailyActivityPicker(level: draft.dailyActivity)
                NoteText("Regarde ton nombre de pas dans l'app Santé si tu hésites.").padding(.horizontal, 4)
            }
        case .sport:
            page("Et le sport ?", nil, Theme.plum) {
                WeekBars(training: draft.wrappedValue.training)
                TrainingCard(training: draft.training, weightKg: Format.parse(draft.wrappedValue.weight))
            }
        case .shopping:
            page("Tes courses, combien ?", String(localized: "Par semaine et par portion."), Theme.budget, id: "computeTargets",
                 note: "Modifiable à tout moment dans Préférences repas.") {
                ShoppingStep(preferences: preferences)
            }
        case .consent: consent
        case .target: TargetReveal { model.isRevealingTarget = false; model.selectedTab = .meals; model.deepLink = .planNext } later: {
            model.selectedTab = .tracking
            model.isRevealingTarget = false
        }
        }
    }

    // MARK: Étapes

    private var steps: [Step] { [.goal, .body, .activity, .sport, .shopping] + (asksConsent ? [.consent] : []) }

    private func page(
        _ title: LocalizedStringKey, _ subtitle: String?, _ palette: MacroPalette, isValid: Bool = true, id: String = "profileNext",
        note: LocalizedStringKey? = nil, @ViewBuilder content: () -> some View
    ) -> some View {
        // Page qui s'en va encore touchable : second appui sans effet, pas d'étape sautée.
        let shown = step
        return StepPage(
            title: title, subtitle: subtitle, palette: palette, index: (steps.firstIndex(of: step) ?? 0) + 1, count: steps.count,
            back: { if step == shown { back() } }
        ) {
            content()
        } footer: {
            Button("Continuer") { if step == shown { next() } }.buttonStyle(.market).disabled(!isValid).accessibilityIdentifier(id)
            if let note { NoteText(note).multilineTextAlignment(.center) }
        }
    }

    /// Accord ou refus : le profil est enregistré dans les deux cas ; sans accord, la feuille revient à la génération.
    private var consent: some View {
        StepPage(
            title: "Tes données et l'IA", subtitle: String(localized: "L'IA compose tes repas. Voici ce qu'elle voit."), palette: Theme.leaf,
            index: steps.count, count: steps.count, back: back
        ) {
            AIConsentDetails()
        } footer: {
            AIConsentButtons {
                AIConsent.grant(at: model.clock.now)
                finish()
            } later: { finish() }
        }
    }

    private func isValid(_ draft: ProfileDraft) -> Bool {
        draft.input(clock: model.clock) != nil && draft.validationMessage(clock: model.clock) == nil
    }

    private func next() {
        if draft == nil { draft = ProfileDraft(clock: model.clock) }
        guard let index = steps.firstIndex(of: step) else { return }
        if index + 1 < steps.count { go(steps[index + 1]) } else { finish() }
    }

    private func back() {
        guard let index = steps.firstIndex(of: step) else { return }
        goesBack = true
        withAnimation(.spring(duration: 0.45, bounce: 0.1)) { step = index == 0 ? .welcome : steps[index - 1] }
    }

    private func go(_ next: Step) {
        goesBack = false
        withAnimation(.spring(duration: 0.45, bounce: 0.1)) { step = next }
    }

    private func finish() {
        guard step != .target, let draft, let input = draft.input(clock: model.clock) else { return }
        model.isRevealingTarget = true
        draft.store(input, preferences: preferences, clock: model.clock, in: context)
        go(.target)
    }
}

extension ProfileDraft {
    /// Profil, préférences (une seule fois) et première pesée enregistrés.
    @MainActor
    func store(_ input: ProfileInput, preferences: Preferences, clock: any AppClock, in context: ModelContext) {
        let profile = Profile(
            sex: input.sex, birthDate: birthDate, heightCm: input.heightCm, weightKg: input.weightKg, activity: input.activity, goal: input.goal
        )
        profile.dailyActivity = input.dailyActivity
        profile.training = input.training
        profile.disclaimerAcceptedAt = clock.now
        context.insert(profile)
        if (try? context.fetchCount(FetchDescriptor<Preferences>())) ?? 0 == 0 { context.insert(preferences) }
        context.insert(WeightEntry(day: clock.today, weightKg: input.weightKg, recordedAt: clock.now))
        try? context.save()
    }
}

/// Une question : retour, avancement, titre sur fond de couleur, réponse, action en bas.
private struct StepPage<Content: View, Footer: View>: View {
    let title: LocalizedStringKey
    let subtitle: String?
    let palette: MacroPalette
    let index: Int
    let count: Int
    let back: () -> Void
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 12) {
                        RoundButton("Retour", icon: "left", action: back).accessibilityIdentifier("onboardingBack")
                        HStack(spacing: 5) {
                            ForEach(1...count, id: \.self) { step in
                                Capsule().fill(palette.ink.opacity(step <= index ? 1 : 0.25)).frame(height: 7)
                            }
                        }
                        Text(verbatim: "\(index)/\(count)").font(Theme.text(.footnote, .bold)).foregroundStyle(palette.ink)
                    }
                    .accessibilityElement(children: .contain)
                    .padding(.bottom, 10)
                    Text(title).font(Theme.display(34, .heavy, relativeTo: .largeTitle)).tracking(-0.85).foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let subtitle { Text(verbatim: subtitle).font(Theme.text(.subheadline)).foregroundStyle(palette.ink) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
                .padding(.bottom, 16)
                .marketColumn(520)
                .marketField(palette)
                FieldEdge(palette: palette)
                VStack(alignment: .leading, spacing: 14) { content }
                    .marketColumn(520)
                    .padding(.top, 16)
                    .padding(.bottom, 24)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .pinnedAction { VStack(spacing: 8) { footer }.frame(maxWidth: 480) }
    }
}

// MARK: Accueil

/// Promesse de l'app et avertissements à accepter (FR-005).
struct WelcomeView: View {
    let onAccept: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 14) {
                    Wordmark(height: 48)
                    WelcomeRadish()
                }
                .frame(maxWidth: .infinity).padding(.top, 18).padding(.bottom, 6).marketField(Theme.gold)
                FieldEdge(palette: Theme.gold)
                VStack(spacing: 10) {
                    Text("Bienvenue sur Shreddish").font(Theme.display(36, .heavy, relativeTo: .largeTitle)).tracking(-1).foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text("Repas simples, pas chers et rapides, calés sur ton objectif.").font(Theme.text(.body)).foregroundStyle(Theme.muted)
                    VStack(alignment: .leading, spacing: 14) {
                        notice(.icon("info"), "Estimations, pas un avis médical.")
                        notice(.food("balance"), "Cibles, valeurs et prix : des estimations.")
                        notice(.icon("heart"), "Pathologie, grossesse, doute : vois un professionnel de santé.")
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .marketCard()
                    .padding(.top, 10)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .marketColumn(520)
                .padding(.vertical, 14)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .pinnedAction {
            Button("J'ai compris, continuer", action: onAccept).buttonStyle(.market).frame(maxWidth: 480)
                .accessibilityIdentifier("acceptDisclaimer")
        }
    }

    private func notice(_ glyph: ArtTile.Glyph, _ text: LocalizedStringKey) -> some View {
        HStack(spacing: 14) {
            Group {
                switch glyph {
                case .food(let name): FoodImage(name, size: 26)
                case .icon(let name): Ico(name, size: 22).foregroundStyle(Theme.ink)
                }
            }
            .frame(width: 26)
            Text(text).font(Theme.text(.subheadline)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Le radis arrive entier, se fait trancher, puis les aliments s'installent autour.
private struct WelcomeRadish: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0

    private struct Piece: Identifiable {
        let id: Int
        let art: String
        let size: CGFloat
        let x: CGFloat
        let y: CGFloat
    }

    private let around = [
        Piece(id: 3, art: "poulet", size: 66, x: -132, y: -84), Piece(id: 4, art: "avocat", size: 56, x: 138, y: -96),
        Piece(id: 5, art: "riz", size: 66, x: -138, y: 74), Piece(id: 6, art: "oeuf", size: 54, x: 138, y: 66),
    ]

    var body: some View {
        ZStack {
            RadishView(height: 272, mood: .happy, open: step >= 2 ? 1 : 0)
                .rotationEffect(.degrees(step >= 2 ? 14 : 0))
                .offset(y: step >= 1 ? 0 : -260).opacity(step >= 1 ? 1 : 0)
            ForEach(around) { piece in
                FoodImage(piece.art, size: piece.size).modifier(Bob()).scaleEffect(step >= piece.id ? 1 : 0.01).offset(x: piece.x, y: piece.y)
            }
        }
        .frame(height: 268)
        .sensoryFeedback(.impact(weight: .light), trigger: step) { _, now in now <= 2 }
        .task {
            guard !reduceMotion else { return step = 6 }
            for index in 1...6 {
                try? await Task.sleep(for: .milliseconds(index == 2 ? 480 : index == 1 ? 220 : 90))
                withAnimation(.spring(duration: 0.55, bounce: 0.4)) { step = index }
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Cible

/// La cible, en anneau de macros, avant de composer la première semaine.
private struct TargetReveal: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var profiles: [Profile]
    let compose: () -> Void
    let later: () -> Void
    @State private var progress = 0.0
    @State private var showsDetail = false

    var body: some View {
        let targets = profiles.first?.targets(clock: model.clock)
        ScrollView {
            VStack(spacing: 0) {
                VStack(spacing: 22) {
                    Text("Ta cible est prête").font(Theme.display(34, .heavy, relativeTo: .largeTitle)).tracking(-0.85).foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    if let targets { ring(targets) }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 34)
                .padding(.bottom, 22)
                .marketField(Theme.leaf)
                // Ombre de l'assiette par-dessus le bord dentelé.
                .zIndex(1)
                FieldEdge(palette: Theme.leaf)
                if let targets {
                    VStack(spacing: 18) {
                        HStack(spacing: 10) {
                            macro("Protéines", targets.proteinG, Theme.protein)
                            macro("Glucides", targets.carbsG, Theme.carbs)
                            macro("Lipides", targets.fatG, Theme.fat)
                        }
                        Text([profiles.first?.goal.label ?? "", String(localized: "L'app l'ajuste avec tes pesées.")].joined(separator: ". "))
                            .font(Theme.text(.subheadline)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                        TargetWarnings(targets: targets)
                        // Calcul et sources à portée dès la première cible (règle App Store 1.4.1).
                        Button("D'où vient ta cible") { showsDetail = true }
                            .font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.accent).frame(minHeight: 44)
                            .buttonStyle(PressableStyle())
                            .accessibilityIdentifier("targetSources")
                    }
                    .marketColumn(520)
                    .padding(.vertical, 22)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .pinnedAction {
            VStack(spacing: 8) {
                Button("Composer ma première semaine", action: compose).buttonStyle(.market).accessibilityIdentifier("composeFirstWeek")
                Button("Voir mon suivi", action: later).buttonStyle(.market(.calm)).accessibilityIdentifier("seeTracking")
            }
            .frame(maxWidth: 480)
        }
        .sensoryFeedback(.success, trigger: progress) { _, now in now == 1 }
        .sheet(isPresented: $showsDetail) {
            NavigationStack {
                TargetDetailView().toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button { showsDetail = false } label: { BarLabel(title: "Fermer", icon: "x") }.tint(Theme.ink)
                            .accessibilityIdentifier("closeTargetSources")
                    }
                }
            }
        }
        .task {
            if reduceMotion { progress = 1 } else {
                try? await Task.sleep(for: .milliseconds(350))
                withAnimation(.spring(duration: 1.2, bounce: 0.15)) { progress = 1 }
            }
        }
    }

    private func ring(_ targets: NutritionTargets) -> some View {
        let parts = [Double(targets.proteinG) * 4, Double(targets.carbsG) * 4, Double(targets.fatG) * 9], sum = max(parts.reduce(0, +), 1)
        let colors = [Theme.protein.bar, Theme.carbs.bar, Theme.fat.bar]
        return ZStack {
            Circle().fill(Theme.card).frame(width: 286, height: 286).floatingShadow()
            ForEach(0..<3, id: \.self) { index in
                let start = parts[..<index].reduce(0, +) / sum, end = start + parts[index] / sum
                Circle().trim(from: (start + 0.006) * progress, to: max((end - 0.006) * progress, 0))
                    .stroke(colors[index], style: StrokeStyle(lineWidth: 26)).rotationEffect(.degrees(-90)).frame(width: 214, height: 214)
            }
            VStack(spacing: 0) {
                Text(verbatim: Format.number(Double(targets.targetKcal) * progress, digits: 0))
                    .modifier(CountUp(value: Double(targets.targetKcal) * progress))
                    // Police posée après : elle vaut aussi pour le nombre qui défile.
                    .font(Theme.display(54, .heavy, relativeTo: .largeTitle)).tracking(-2).foregroundStyle(Theme.ink)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Text("kcal par jour").font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: 170)
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ta cible")
        .accessibilityValue(Text(verbatim: Format.kcal(Double(targets.targetKcal))))
        .accessibilityIdentifier("targetKcal")
    }

    private func macro(_ title: LocalizedStringKey, _ grams: Int, _ palette: MacroPalette) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(Theme.text(.footnote, .semibold)).foregroundStyle(palette.ink).lineLimit(1).minimumScaleFactor(0.8)
            Text(verbatim: "\(grams) g").font(Theme.display(23, .heavy, relativeTo: .title3)).foregroundStyle(Theme.ink)
            MarketBar(value: progress, fill: palette.bar, height: 6)
        }
        .softCard(palette, padding: 14, radius: 22)
        .accessibilityElement(children: .combine)
    }
}

/// Nombre qui défile pendant l'animation.
private struct CountUp: ViewModifier, @MainActor Animatable {
    var value: Double
    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    func body(content: Content) -> some View {
        content.hidden().overlay { Text(verbatim: Format.number(value, digits: 0)).fixedSize() }
    }
}
