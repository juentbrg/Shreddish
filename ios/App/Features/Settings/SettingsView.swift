import ShreddishCore
import SwiftData
import SwiftUI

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
                    row("Préférences repas", detail: mealsDetail, symbol: "fork.knife", tint: Theme.accent,
                        id: "preferencesSettings") { PreferencesView() }
                    RowDivider()
                    row("Ajuster les macros", detail: macrosDetail, symbol: "chart.pie.fill", tint: Theme.protein.ink,
                        id: "macroSettings") { MacroSettingsView() }
                    RowDivider()
                    row("Mon foyer", detail: householdDetail, symbol: "person.2.fill", tint: Theme.carbs.ink,
                        id: "householdSettings") { HouseholdView() }
                    RowDivider()
                    row("Hydratation", detail: model.hydration.settings.enabled
                        ? String(localized: "Activée") : String(localized: "Désactivée"),
                        symbol: "drop.fill", tint: Theme.fat.ink, id: "hydrationSettings") { HydrationSettingsView() }
                }
                group("Application", index: 2) {
                    row("Notifications", detail: model.notifications.settings.anyEnabled
                        ? String(localized: "Activées") : String(localized: "Désactivées"),
                        symbol: "bell.badge.fill", tint: Theme.tomatoInk, id: "notificationSettings") { NotificationSettingsView() }
                    RowDivider()
                    row("Apple Santé", detail: model.health.isEnabled ? String(localized: "Activé") : String(localized: "Désactivé"),
                        symbol: "heart.fill", tint: Theme.tomato, id: "healthSettings") { HealthSettingsView() }
                    RowDivider()
                    appearanceRow
                }
                group("Compte", index: 3) {
                    row("Abonnement", detail: subscriptionDetail, symbol: "sparkles", tint: Theme.wheatInk,
                        id: "subscriptionSettings") { SubscriptionSettingsView() }
                    RowDivider()
                    #if DEBUG
                    if model.server != nil {
                        row("Code d'invitation", detail: inviteDetail, symbol: "ticket.fill", tint: Theme.accent,
                            id: "inviteSettings") { InviteCodeView() }
                        RowDivider()
                    }
                    #endif
                    row("Confidentialité", detail: String(localized: "Export, consentement, conditions"),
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
                        let target = profile.targets(clock: model.clock).map { Format.kcal(Double($0.targetKcal)) }
                        Text([target, "\(Format.number(profile.weightKg)) kg"].compactMap(\.self).joined(separator: " · "))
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
        _ title: LocalizedStringKey, index: Int, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(Theme.text(.footnote, .bold))
                .foregroundStyle(Theme.muted)
                .textCase(.uppercase)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                content()
            }
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .cascadeIn(index)
    }

    private func row<Destination: View>(
        _ title: LocalizedStringKey, detail: String, symbol: String, tint: Color, id: String,
        @ViewBuilder destination: @escaping () -> Destination
    ) -> some View {
        NavigationLink(destination: destination) {
            rowLabel(title, detail: detail, symbol: symbol, tint: tint) {
                Image(systemName: "chevron.right")
                    .font(Theme.text(.footnote, .semibold))
                    .foregroundStyle(Theme.muted)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func rowLabel<Trailing: View>(
        _ title: LocalizedStringKey, detail: String, symbol: String, tint: Color, singleLineTitle: Bool = false,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                // Glyphe contrasté sur toutes les pastilles : crème sur couleur foncée (clair), presque noir sur
                // couleur claire (sombre, où Theme.ink devient clair et le blanc disparaissait).
                .foregroundStyle(Theme.onAccent)
                .frame(width: 32, height: 32)
                .background(tint, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(Theme.text(.body, .semibold)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: singleLineTitle, vertical: false)
                if !detail.isEmpty {
                    Text(detail).font(Theme.text(.caption)).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .contentShape(Rectangle())
    }

    /// Titre jamais coupé en plein mot (« Erscheinungsb/ild », « Apparenc/e » en grande police) : choix sous le
    /// titre quand la ligne ne tient pas.
    private var appearanceRow: some View {
        ViewThatFits(in: .horizontal) {
            rowLabel("Apparence", detail: "", symbol: "circle.lefthalf.filled", tint: Theme.ink, singleLineTitle: true) {
                appearancePicker
            }
            VStack(alignment: .leading, spacing: 0) {
                rowLabel("Apparence", detail: "", symbol: "circle.lefthalf.filled", tint: Theme.ink) { EmptyView() }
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

    private var macrosDetail: String {
        guard let targets = profiles.first?.targets(clock: model.clock) else { return "" }
        return String(localized: "P \(targets.proteinG) g · G \(targets.carbsG) g · L \(targets.fatG) g")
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
        model.mealsMode = .day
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

/// Séparateur entre deux lignes d'un groupe, aligné sur le texte.
private struct RowDivider: View {
    var body: some View {
        Rectangle().fill(Theme.line).frame(height: 1).padding(.leading, 58)
    }
}
