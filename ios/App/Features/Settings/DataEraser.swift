import ShreddishCore
import SwiftData
import SwiftUI

/// Efface toutes les données locales (FR-211), et ce qui s'y rattache sur le serveur.
@MainActor
enum DataEraser {
    static func eraseAll(model: AppModel, context: ModelContext) {
        // Copie iCloud effacée aussi (spec 039) ; synchronisation arrêtée avant de toucher à la base.
        model.cloud.disable()
        Task { await model.cloud.erase() }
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
        UserDefaults.standard.removeObject(forKey: HealthService.ignoredDaysKey)
        model.notifications.settings = NotificationSettings()
        model.hydration.reset()
        UserDefaults.standard.removeObject(forKey: NotificationService.settingsKey)
        UserDefaults.standard.removeObject(forKey: WeightRecalc.dismissedKey)
        UserDefaults.standard.set(AppAppearance.system.rawValue, forKey: AppAppearance.storageKey)
        DayStructure.store(nil)
        UserDefaults.standard.removeObject(forKey: SmartBuyChoices.storageKey)
        ManualStock.clear()
        UserDefaults.standard.removeObject(forKey: ShoppingHabits.storeKey)
        UserDefaults.standard.removeObject(forKey: ShoppingHabits.rangeKey)
        // Export préparé dans Confidentialité et rappels déjà affichés : noms de plats, profil, pesées.
        DataExportFile.remove()
        NotificationService.removeDelivered()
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

/// « Supprimer toutes mes données », avec confirmation (Profil et Confidentialité).
struct EraseButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @State private var isConfirming = false

    var body: some View {
        Button { isConfirming = true } label: { IconText("Supprimer toutes mes données", icon: "trash") }
            .buttonStyle(.market(.danger))
            .accessibilityIdentifier("eraseAll")
            .sheet(isPresented: $isConfirming) {
                // Spec 032 S-10 : ce que l'effacement touche hors de l'appareil.
                ConfirmSheet(
                    glyph: .icon("trash"), title: Text("Supprimer toutes tes données ?"),
                    message: Text("""
                        Irréversible. Efface aussi l'identifiant de cet appareil sur notre serveur et ta copie dans iCloud. Ton \
                        abonnement à la boutique et ce qui est déjà écrit dans Apple Santé ne sont pas touchés.
                        """),
                    confirm: "Tout supprimer", confirmID: "confirmErase"
                ) { DataEraser.eraseAll(model: model, context: context) }
            }
    }
}
