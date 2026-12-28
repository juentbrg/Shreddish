import ShreddishCore
import SwiftData
import SwiftUI

/// Premier lancement : avertissement, profil (US1, FR-005), courses : budget, magasin et façon de manger
/// (spec 027, FR-2721), puis accord pour l'envoi à OpenAI (spec 017, FR-1714) : la première génération n'est pas
/// interrompue.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @State private var accepted = false
    @State private var draft: ProfileDraft?
    @State private var showsShopping = false
    @State private var showsConsent = false
    /// Préférences du premier lancement, enregistrées avec le profil.
    @State private var preferences = Prices.shared.newPreferences()

    var body: some View {
        NavigationStack {
            if !accepted {
                DisclaimerView { accepted = true }
            } else if showsConsent {
                consentStep
            } else if showsShopping {
                shoppingStep
            } else {
                profileStep
            }
        }
    }

    private var shoppingStep: some View {
        Form {
            BudgetSection(preferences: preferences)
            ShoppingHabitsSection()
            VarietySection()
        }
        .themedList()
        // Bouton toujours visible : le formulaire est long (budget, magasin, variété).
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 6) {
                Button(AIConsent.isGranted ? LocalizedStringKey("Calculer mes besoins") : "Continuer") {
                    if !AIConsent.isGranted {
                        showsConsent = true
                    } else if let draft {
                        save(draft)
                    }
                }
                    .buttonStyle(PillButtonStyle())
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("computeTargets")
                Text("Modifiable à tout moment dans Préférences repas.")
                    .font(Theme.text(.caption))
                    .foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .readableWidth()
            .background(.bar)
        }
        .navigationTitle("Tes courses")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Retour", systemImage: "chevron.backward") { showsShopping = false }
                    .accessibilityIdentifier("shoppingBack")
            }
        }
        .keyboardDoneButton()
    }

    /// Accord ou refus : le profil est enregistré dans les deux cas ; sans accord, la feuille revient à la génération.
    private var consentStep: some View {
        AIConsentForm {
            AIConsent.grant(at: model.clock.now)
            if let draft { save(draft) }
        } later: {
            if let draft { save(draft) }
        }
        .navigationTitle("Tes données et l'IA")
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Retour", systemImage: "chevron.backward") { showsConsent = false }
            }
        }
    }

    private var profileStep: some View {
        let binding = Binding(
            get: { draft ?? ProfileDraft(clock: model.clock) },
            set: { draft = $0 }
        )
        let current = binding.wrappedValue
        let isValid = current.input(clock: model.clock) != nil && current.validationMessage(clock: model.clock) == nil
        return Form {
            ProfileFormView(draft: binding, clock: model.clock)
            Section {
                // Même bouton plein que les autres étapes.
                Button("Continuer") {
                    draft = current
                    showsShopping = true
                }
                .buttonStyle(PillButtonStyle())
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .disabled(!isValid)
                .accessibilityIdentifier("profileNext")
            }
        }
        .themedList()
        .navigationTitle("Ton profil")
        .keyboardDoneButton()
    }

    private func save(_ draft: ProfileDraft) {
        guard let input = draft.input(clock: model.clock) else { return }
        let profile = Profile(
            sex: input.sex, birthDate: draft.birthDate, heightCm: input.heightCm, weightKg: input.weightKg,
            activity: input.activity, goal: input.goal
        )
        profile.dailyActivity = input.dailyActivity
        profile.training = input.training
        profile.disclaimerAcceptedAt = model.clock.now
        context.insert(profile)
        if (try? context.fetchCount(FetchDescriptor<Preferences>())) ?? 0 == 0 {
            context.insert(preferences)
        }
        let day = model.today
        context.insert(WeightEntry(day: day, weightKg: input.weightKg, recordedAt: model.clock.now))
        try? context.save()
        model.selectedTab = .tracking
    }
}

/// Accueil du premier lancement : promesse de l'app et avertissements à accepter (FR-005). Bloc centré à largeur de
/// lecture, bouton toujours visible en bas : même rendu sur un iPhone classique et sur un grand écran (iPhone Duo).
struct DisclaimerView: View {
    let onAccept: () -> Void

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(spacing: 22) {
                    WelcomeHero()
                        .cascadeIn(0)
                    VStack(spacing: 10) {
                        Text("Bienvenue sur Shreddish")
                            .font(Theme.display(34, .heavy, relativeTo: .largeTitle))
                            .foregroundStyle(Theme.ink)
                        Text("Repas simples, pas chers et rapides, calés sur ton objectif.")
                            .font(Theme.text(.title3))
                            .foregroundStyle(Theme.muted)
                    }
                    .multilineTextAlignment(.center)
                    .cascadeIn(1)
                    VStack(alignment: .leading, spacing: 12) {
                        notice("stethoscope", "Estimations, pas un avis médical.", tint: Theme.tomatoInk, soft: Theme.tomatoSoft)
                        notice("function", "Cibles, valeurs et prix : des estimations.", tint: Theme.wheatInk, soft: Theme.wheat)
                        notice(
                            "heart.text.square", "Pathologie, grossesse, doute : vois un professionnel de santé.",
                            tint: Theme.success, soft: Theme.successSoft
                        )
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .cascadeIn(2)
                }
                .frame(maxWidth: 460)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                // Grand écran : bloc centré verticalement ; petit écran : défilement.
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(WelcomeBackground())
        .safeAreaInset(edge: .bottom) {
            Button("J'ai compris, continuer", action: onAccept)
                .buttonStyle(PillButtonStyle())
                .accessibilityIdentifier("acceptDisclaimer")
                .frame(maxWidth: 460)
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity)
                .background {
                    // Fondu vers le papier : le contenu qui défile passe sous le bouton sans coupure nette.
                    LinearGradient(colors: [Theme.paper.opacity(0), Theme.paper.opacity(0.95)], startPoint: .top, endPoint: .center)
                        .ignoresSafeArea()
                }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func notice(_ symbol: String, _ text: LocalizedStringKey, tint: Color, soft: Color) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(soft, in: Circle())
                .accessibilityHidden(true)
            Text(text)
                .font(Theme.text(.body))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Grappe des quatre moments du repas autour du logo.
private struct WelcomeHero: View {
    private struct Tile {
        let type: MealType
        let offset: CGSize
        let angle: Double
    }

    private let tiles = [
        Tile(type: .breakfast, offset: CGSize(width: -54, height: -28), angle: -8),
        Tile(type: .lunch, offset: CGSize(width: 52, height: -36), angle: 7),
        Tile(type: .snack, offset: CGSize(width: -46, height: 38), angle: 6),
        Tile(type: .dinner, offset: CGSize(width: 56, height: 34), angle: -6),
    ]

    var body: some View {
        ZStack {
            ForEach(Array(tiles.enumerated()), id: \.offset) { index, tile in
                MealTile(type: tile.type, size: 54)
                    .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
                    .rotationEffect(.degrees(tile.angle))
                    .offset(tile.offset)
                    .cascadeIn(index + 1)
            }
            Image(systemName: "fork.knife")
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 72, height: 72)
                .background(Theme.accent, in: Circle())
                .overlay(Circle().stroke(Theme.paper, lineWidth: 5))
                .shadow(color: Theme.accent.opacity(0.35), radius: 16, y: 6)
        }
        .frame(width: 210, height: 150)
        .accessibilityHidden(true)
    }
}

/// Papier aux halos tomate (haut) et sauge (bas), comme les cartes à partager.
private struct WelcomeBackground: View {
    var body: some View {
        ZStack {
            Theme.paper
            RadialGradient(colors: [Theme.tomato.opacity(0.22), .clear], center: .topTrailing, startRadius: 10, endRadius: 420)
            RadialGradient(colors: [Theme.success.opacity(0.16), .clear], center: .bottomLeading, startRadius: 10, endRadius: 460)
        }
        .ignoresSafeArea()
    }
}
