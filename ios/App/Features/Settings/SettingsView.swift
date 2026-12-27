import ShreddishCore
import SwiftData
import SwiftUI

/// Onglet Profil : fiche, programme, application, compte (2026-12-27, FR-018g). Titre « Réglages » : chemin cité par les
/// textes de l'app, la confidentialité et l'aide du site (« Réglages → Confidentialité »).
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var profiles: [Profile]
    @Query private var allPreferences: [Preferences]
    @Query private var members: [HouseholdMember]
    @State private var confirmErase = false
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                profileCard
                    .cascadeIn(0)
                group("Mon programme", index: 1) {
                    IconRow("Préférences repas", detail: mealsDetail, symbol: "fork.knife", tint: Theme.accent,
                        id: "preferencesSettings") { PreferencesView() }
                    RowDivider()
                    IconRow("Mon foyer", detail: householdDetail, symbol: "person.2.fill", tint: Theme.carbs.ink,
                        id: "householdSettings") { HouseholdView() }
                    RowDivider()
                    IconRow("Hydratation", detail: model.hydration.settings.enabled
                        ? String(localized: "Activée") : String(localized: "Désactivée"),
                        symbol: "drop.fill", tint: Theme.fat.ink, id: "hydrationSettings") { HydrationSettingsView() }
                }
                group("Application", index: 2) {
                    IconRow("Notifications", detail: model.notifications.settings.anyEnabled
                        ? String(localized: "Activées") : String(localized: "Désactivées"),
                        symbol: "bell.badge.fill", tint: Theme.tomatoInk, id: "notificationSettings") { NotificationSettingsView() }
                    RowDivider()
                    IconRow("Apple Santé", detail: model.health.isEnabled ? String(localized: "Activé") : String(localized: "Désactivé"),
                        symbol: "heart.fill", tint: Theme.tomato, id: "healthSettings") { HealthSettingsView() }
                    RowDivider()
                    appearanceRow
                }
                group("Compte", index: 3) {
                    IconRow("Abonnement", detail: subscriptionDetail, symbol: "sparkles", tint: Theme.wheatInk,
                        id: "subscriptionSettings") { SubscriptionSettingsView() }
                    RowDivider()
                    #if DEBUG
                    if model.server != nil {
                        IconRow("Code d'invitation", detail: inviteDetail, symbol: "ticket.fill", tint: Theme.accent,
                            id: "inviteSettings") { InviteCodeView() }
                        RowDivider()
                    }
                    #endif
                    IconRow("Confidentialité", detail: String(localized: "Export, consentement, conditions"),
                        symbol: "lock.fill", tint: Theme.success, id: "privacySettings") { PrivacySettingsView() }
                }
                eraseButton
                    .cascadeIn(4)
                Text([
                    String(localized: """
                        Estimations, pas un avis médical. Tes données sont enregistrées sur cet iPhone et dans sa sauvegarde iCloud si \
                        elle est activée. Avec ton accord, seuls tes cibles, tes préférences, tes repas et ton stock partent à OpenAI.
                        """),
                    FoodCatalog.attribution, PriceCatalog.attribution, OpenFoodFactsClient.attribution,
                ].joined(separator: " "))
                    .font(Theme.text(.caption))
                    .foregroundStyle(Theme.muted)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 24)
            .frame(maxWidth: Theme.readableWidth)
            .frame(maxWidth: .infinity)
        }
        .paperBackground()
        .navigationTitle("Réglages")
    }

    // MARK: Profil

    private var profileCard: some View {
        NavigationLink {
            ProfileEditView()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "figure.strengthtraining.traditional")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 56, height: 56)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(profiles.first?.goal.label ?? String(localized: "Mon profil"))
                        .font(Theme.display(22, .heavy, relativeTo: .title2))
                        .foregroundStyle(Theme.ink)
                    if let profile = profiles.first {
                        let age = profile.age(on: model.clock.now, calendar: model.clock.calendar)
                        Text([
                            String(localized: "\(Format.number(profile.heightCm, digits: 0)) cm · \(age) ans"), "\(Format.number(profile.weightKg)) kg",
                        ].joined(separator: " · "))
                            .font(Theme.text(.subheadline))
                            .foregroundStyle(Theme.muted)
                    }
                    Text("Modifier mon profil")
                        .font(Theme.text(.caption, .semibold))
                        .foregroundStyle(Theme.accent)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(Theme.text(.footnote, .semibold))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
            .card(padding: 16, radius: 24)
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("profileSettings")
    }

    // MARK: Lignes

    private func group<Content: View>(
        _ title: LocalizedStringKey, index: Int, @ViewBuilder content: @escaping () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(Theme.text(.footnote, .bold))
                .foregroundStyle(Theme.muted)
                .textCase(.uppercase)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            RowGroup(content: content)
        }
        .cascadeIn(index)
    }

    /// Titre jamais coupé en plein mot (« Erscheinungsb/ild », « Apparenc/e » en grande police) : choix sous le
    /// titre quand la ligne ne tient pas.
    private var appearanceRow: some View {
        ViewThatFits(in: .horizontal) {
            IconRowLabel(title: "Apparence", detail: "", symbol: "circle.lefthalf.filled", tint: Theme.ink, singleLineTitle: true) {
                appearancePicker
            }
            VStack(alignment: .leading, spacing: 0) {
                IconRowLabel(title: "Apparence", detail: "", symbol: "circle.lefthalf.filled", tint: Theme.ink) { EmptyView() }
                appearancePicker
                    .padding(.leading, 58)
                    .padding(.bottom, 8)
            }
        }
        .accessibilityIdentifier("appearancePicker")
    }

    private var appearancePicker: some View {
        Picker("Apparence", selection: $appearance) {
            ForEach(AppAppearance.allCases) { Text($0.label).tag($0) }
        }
        .labelsHidden()
        .tint(Theme.muted)
        .fixedSize()
    }

    private var eraseButton: some View {
        Button(role: .destructive) {
            confirmErase = true
        } label: {
            Label("Supprimer toutes mes données", systemImage: "trash")
                .font(Theme.text(.body, .semibold))
                .foregroundStyle(Theme.tomatoInk)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Theme.tomatoSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("eraseAll")
        .confirmationDialog("Supprimer toutes tes données ?", isPresented: $confirmErase, titleVisibility: .visible) {
            Button("Tout supprimer", role: .destructive, action: eraseAll)
        } message: {
            // Spec 032 S-10 : ce que l'effacement touche hors de l'appareil.
            Text("""
                Irréversible. Efface aussi l'identifiant de cet appareil sur notre serveur. Ton abonnement à la \
                boutique n'est pas touché.
                """)
        }
    }

    // MARK: Résumés

    private var mealsDetail: String {
        guard let preferences = allPreferences.first else { return "" }
        var parts = [String(localized: "\(preferences.mealsPerDay) repas"), String(localized: "\(preferences.maxPrepMinutes) min max")]
        if preferences.batchCooking { parts.append(String(localized: "batch cooking")) }
        if preferences.eatingWindow != nil { parts.append(String(localized: "jeûne")) }
        return parts.joined(separator: " · ")
    }

    private var householdDetail: String {
        members.isEmpty ? String(localized: "Toi seul") : String(localized: "\(members.count + 1) personnes")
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

extension SettingsView {
    /// Efface toutes les données locales (FR-211).
    private func eraseAll() {
        try? context.delete(model: ShoppingItem.self)
        try? context.delete(model: ExtraEntry.self)
        try? context.delete(model: Meal.self)
        try? context.delete(model: DayPlan.self)
        try? context.delete(model: WeeklyPlan.self)
        try? context.delete(model: WeightEntry.self)
        try? context.delete(model: Preferences.self)
        // Spec 017 : tout ce que l'app stocke, photos comprises (RGPD, FR-1714).
        try? context.delete(model: SavedRecipe.self)
        try? context.delete(model: QuickFood.self)
        try? context.delete(model: BodyMeasurement.self)
        try? context.delete(model: ProgressPhoto.self)
        try? context.delete(model: MemberWeight.self)
        try? context.delete(model: MemberIntake.self)
        try? context.delete(model: HouseholdMember.self)
        try? context.delete(model: ShoppingReceipt.self)
        try? context.delete(model: ShoppingValidation.self)
        try? context.delete(model: WaterEntry.self)
        UserDefaultsFoodMatchCache().removeAll()
        // Réglages stockés hors de la base : consentement IA, Santé, rappels, pesée remise à plus tard.
        // Accès gratuit déjà utilisé gardé : pas de nouvel essai en effaçant ses données.
        AIConsent.revoke()
        model.health.isEnabled = false
        model.notifications.settings = NotificationSettings()
        model.hydration.reset()
        UserDefaults.standard.removeObject(forKey: NotificationService.settingsKey)
        UserDefaults.standard.removeObject(forKey: "weightRecalcDismissed")
        appearance = .system
        DayStructure.store(nil)
        UserDefaults.standard.removeObject(forKey: SmartBuyChoices.storageKey)
        ManualStock.clear()
        UserDefaults.standard.removeObject(forKey: PlanHacks.storageKey)
        UserDefaults.standard.removeObject(forKey: BudgetNotice.storageKey)
        UserDefaults.standard.removeObject(forKey: Variety.storageKey)
        UserDefaults.standard.removeObject(forKey: Prices.calibrationStartKey)
        // Actions IA en attente et étapes cochées des séances de batch cooking.
        model.forgetPendingWork()
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("prepProgress-") {
            UserDefaults.standard.removeObject(forKey: key)
        }
        try? context.delete(model: Profile.self)
        try? context.save()
        Prices.shared.refresh(in: context)
        model.calibrationMessage = nil
        model.warningMessage = nil
        model.undoableReplacement = nil
        model.selectedTab = .meals
        // Serveur (spec 032 S-10) : accès par code oublié, transaction à renvoyer, identifiant d'achat renouvelé ;
        // installation supprimée au mieux (jamais bloquant hors réseau), jeton effacé du trousseau. Abonnement en
        // cours renvoyé ensuite : nouvelle installation abonnée, pas de refus à la prochaine action IA.
        model.subscriptions.setServerAccess(until: nil)
        UserDefaults.standard.removeObject(forKey: EntitlementSync.lastSentKey)
        UserDefaults.standard.removeObject(forKey: SubscriptionStore.accountTokenKey)
        let server = model.server
        let subscriptions = model.subscriptions
        Task {
            if let server { await server.eraseInstall() } else { KeychainInstallTokenStore().delete() }
            await subscriptions.refresh()
        }
        // Rappels des repas supprimés retirés.
        Task { await model.notifications.reschedule() }
    }
}
