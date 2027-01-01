import ShreddishCore
import SwiftData
import SwiftUI

/// Profil, ouvert par l'avatar de chaque onglet (spec 035) : fiche, programme en tuiles, application, compte. Chemin cité par
/// les textes de l'app et de la confidentialité (« Profil → Confidentialité »).
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var profiles: [Profile]
    @Query private var allPreferences: [Preferences]
    @Query(sort: \HouseholdMember.createdAt) private var members: [HouseholdMember]
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system
    /// Page d'avis de l'App Store ; `nil` tant que l'app n'en vient pas (`StoreReview`).
    @State private var reviewPage: URL?

    var body: some View {
        SubPage("Profil", spacing: 26) {
            profileCard.padding(.top, -40)
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("Mon programme")
                program
            }
            VStack(alignment: .leading, spacing: 12) {
                SectionHead("Application")
                appearanceCard
                application
            }
            VStack(alignment: .leading, spacing: 14) {
                EraseButton()
                NoteText([
                    String(localized: """
                        Estimations, pas un avis médical. Tes données sont enregistrées sur cet appareil et dans sa sauvegarde iCloud si \
                        elle est activée. Synchronisation iCloud en option, sans donnée de santé. Avec ton accord, seuls tes cibles, tes préférences, tes repas et ton stock partent à OpenAI.
                        """),
                    FoodCatalog.attribution, PriceCatalog.attribution, OpenFoodFactsClient.attribution,
                ].joined(separator: " "))
            }
        }
        .task { reviewPage = await StoreReview.page() }
    }

    // MARK: Fiche

    private var profileCard: some View {
        NavigationLink { ProfileEditView() } label: {
            HStack(spacing: 16) {
                ArtTile(glyph: profiles.first?.goal.glyph ?? .icon("user"), palette: Theme.action, size: 82)
                VStack(alignment: .leading, spacing: 3) {
                    Text(profiles.first?.goal.label ?? String(localized: "Mon profil"))
                        .font(Theme.display(26, .heavy, relativeTo: .title2)).tracking(-0.6).foregroundStyle(Theme.ink)
                    if let profile = profiles.first {
                        let age = profile.age(on: model.clock.now, calendar: model.clock.calendar)
                        Text([
                            String(localized: "\(Format.number(profile.heightCm, digits: 0)) cm · \(age) ans"), "\(Format.number(profile.weightKg)) kg",
                        ].joined(separator: " · "))
                            .font(Theme.text(.subheadline)).foregroundStyle(Theme.muted)
                    }
                    Text("Modifier mon profil").font(Theme.text(.subheadline, .semibold)).foregroundStyle(Theme.accent)
                }
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .marketCard()
        }
        .buttonStyle(SpringPressStyle())
        .accessibilityIdentifier("profileSettings")
    }

    // MARK: Programme

    private var program: some View {
        VStack(spacing: 12) {
            NavigationLink { PreferencesView() } label: {
                ThemeTile(title: "Préférences repas", detail: mealsDetail, palette: Theme.leaf, minHeight: 126, inset: 112) {
                    ZStack {
                        FoodImage("brocoli", size: 58).offset(x: 6, y: -34)
                        FoodImage("riz", size: 66).offset(x: -58, y: 22)
                        FoodImage("tomate", size: 60).offset(x: 14, y: 26)
                    }
                    .frame(width: 118, height: 116)
                }
            }
            .accessibilityIdentifier("preferencesSettings")
            TilePair {
                NavigationLink { BudgetPreferencesPage() } label: {
                    ThemeTile(title: "Budget", detail: budgetDetail, palette: Theme.action) {
                        FoodImage("ticket", size: 62).padding(14).modifier(Bob(distance: 3))
                    }
                }
                .accessibilityIdentifier("budgetSettings")
                NavigationLink { HouseholdView() } label: {
                    ThemeTile(title: "Mon foyer", detail: householdDetail, palette: Theme.plum) { household }
                }
                .accessibilityIdentifier("householdSettings")
            }
            TilePair {
                NavigationLink { HydrationSettingsView() } label: {
                    ThemeTile(title: "Hydratation", detail: hydrationDetail, palette: Theme.fat) {
                        FoodImage("eau", size: 66).padding(14).modifier(Bob(distance: 3))
                    }
                }
                .accessibilityIdentifier("hydrationSettings")
                NavigationLink { NotificationSettingsView() } label: {
                    ThemeTile(title: "Rappels", detail: remindersDetail, palette: Theme.carbs) {
                        Ico("bell", size: 54).foregroundStyle(Theme.carbs.bar).modifier(Sway()).padding(18)
                    }
                }
                .accessibilityIdentifier("notificationSettings")
            }
        }
        .buttonStyle(SpringPressStyle())
    }

    /// Jusqu'à trois personnes, puis « + ».
    private var household: some View {
        HStack(spacing: -10) {
            PersonBadge(name: String(localized: "Toi"), index: 0)
            ForEach(Array(members.prefix(2).enumerated()), id: \.element.id) { index, member in
                PersonBadge(name: member.name, index: index + 1)
            }
            Ico("plus", size: 19).foregroundStyle(Theme.ink).frame(width: 42, height: 42).background(Theme.card, in: Circle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
    }

    // MARK: Application

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Apparence").font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
            SegmentBar(
                options: [.init(.system, "Auto"), .init(.light, "Clair"), .init(.dark, "Sombre")], selection: $appearance
            )
        }
        .marketCard(padding: 16)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("appearancePicker")
    }

    private var application: some View {
        RowCard {
            row("Apple Santé", healthDetail, icon: "heart", palette: Theme.action, id: "healthSettings") { HealthSettingsView() }
            row("iCloud", cloudDetail, icon: "refresh", palette: Theme.fat, id: "cloudSettings") { CloudSettingsView() }
            row("Abonnement", subscriptionDetail, icon: "card", palette: Theme.budget, id: "subscriptionSettings") { SubscriptionSettingsView() }
            row("Confidentialité", String(localized: "Export, consentement, conditions"), icon: "shield", palette: Theme.leaf,
                id: "privacySettings") { PrivacySettingsView() }
            if let help = model.listSite?.appending(path: "aide") {
                Link(destination: help) {
                    MarketRow(title: Text("Aide et contact"), detail: String(localized: "Questions fréquentes, nous écrire")) {
                        ArtTile(glyph: .icon("info"), palette: Theme.neutral)
                    } trailing: { RowChevron() }
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("help")
            }
            if let reviewPage {
                Link(destination: reviewPage) {
                    MarketRow(title: Text("Noter Shreddish"), detail: String(localized: "Laisser un avis sur l'App Store")) {
                        ArtTile(glyph: .icon("star"), palette: Theme.carbs)
                    } trailing: { RowChevron() }
                }
                .buttonStyle(PressableStyle())
                .accessibilityIdentifier("rateApp")
            }
            #if DEBUG
            if model.server != nil {
                row("Code d'invitation", inviteDetail, icon: "mail", palette: Theme.plum, id: "inviteSettings") { InviteCodeView() }
            }
            #endif
        }
    }

    private func row(
        _ title: LocalizedStringKey, _ detail: String, icon: String, palette: MacroPalette, id: String,
        @ViewBuilder destination: @escaping () -> some View
    ) -> some View {
        NavigationLink(destination: destination) {
            MarketRow(title: Text(title), detail: detail) { ArtTile(glyph: .icon(icon), palette: palette) } trailing: { RowChevron() }
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier(id)
    }

    // MARK: Résumés

    private var mealsDetail: String {
        guard let preferences = allPreferences.first else { return "" }
        var parts = [String(localized: "\(preferences.mealsPerDay) repas"), String(localized: "\(preferences.maxPrepMinutes) min max")]
        if preferences.batchCooking { parts.append(String(localized: "batch cooking")) }
        if preferences.eatingWindow != nil { parts.append(String(localized: "jeûne")) }
        return parts.joined(separator: " · ")
    }

    private var budgetDetail: String {
        guard let preferences = allPreferences.first else { return "" }
        return String(localized: "\(Format.money(preferences.weeklyBudget, whole: true)) par semaine")
    }

    private var householdDetail: String {
        members.isEmpty ? String(localized: "Toi seul") : String(localized: "\(members.count + 1) personnes")
    }

    private var hydrationDetail: String {
        model.hydration.settings.enabled
            ? String(localized: "\(Format.liters(model.hydration.goalMl(in: context, includeTodayActivity: false))) par jour")
            : String(localized: "Désactivée")
    }

    private var remindersDetail: String { NotificationSettingsView.summary(model.notifications) }

    private var healthDetail: String {
        guard model.health.isEnabled else { return String(localized: "Désactivé") }
        return model.hydration.settings.enabled ? String(localized: "Activé, eau comprise") : String(localized: "Activé")
    }

    private var cloudDetail: String {
        model.cloud.isEnabled ? String(localized: "Activé") : String(localized: "Menus et courses sur tous tes appareils")
    }

    #if DEBUG
    /// Fin d'accès du code d'invitation, sinon invitation à le saisir (spec 031) ; build de dev seulement.
    private var inviteDetail: String {
        guard model.subscriptions.hasServerAccess, let until = model.subscriptions.serverAccessUntil else {
            return String(localized: "J'ai un code d'invitation")
        }
        return String(localized: "Accès à l'IA jusqu'au \(until.formatted(date: .abbreviated, time: .omitted))")
    }
    #endif

    private var subscriptionDetail: String {
        guard let active = model.subscriptions.active else {
            // Essai déjà utilisé sur cet identifiant Apple : jamais promis une seconde fois.
            return model.subscriptions.isEligibleForTrial
                ? String(localized: "Essai gratuit de 7 jours") : String(localized: "S'abonner")
        }
        return active.isTrial ? String(localized: "Essai en cours") : String(localized: "Actif")
    }
}
