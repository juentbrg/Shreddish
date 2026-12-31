import Foundation
import ShreddishCore
import Observation
import os
import SwiftData
import UIKit

/// Longueur déjà relue du texte reçu en flux.
final class StreamProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var parsed = 0

    func shouldParse(length: Int) -> Bool {
        lock.withLock {
            guard length - parsed >= 400 else { return false }
            parsed = length
            return true
        }
    }
}

/// Repas d'un planning actif : jour et rang.
struct MealRef: Hashable {
    let dayKey: Int
    let order: Int
}

/// Semaine demandée : période et repères pour l'écran de génération (spec 017, FR-1717).
struct LiveWeek: Equatable {
    let startDay: LocalDay
    let dayCount: Int
    let mealsPerDay: Int
    /// Cible du jour, pour situer les kcal reçues.
    let targetKcal: Int?
}

/// Écran ouvert au toucher d'un rappel (spec 016).
enum DeepLink: Hashable {
    /// Jour à suivre (bilan, eau).
    case today
    case meal(MealRef)
    case planNext
    /// Sessions de batch cooking du planning qui commence ce jour.
    case prep(planStartKey: Int)
    case weighIn
    case shopping
}

/// Sessions de batch cooking d'un planning, pour la pile de navigation.
struct PrepRoute: Hashable {
    let planStartKey: Int
}

/// État partagé de l'app : horloge, services, génération en cours.
@MainActor
@Observable
final class AppModel {
    enum Tab: Hashable, CaseIterable {
        case meals, shopping, recipes, tracking
    }

    let clock: any AppClock
    /// Accès à l'IA : serveur si configuré au build, sinon clé du build (spec 031 FR-3109).
    let access: any AIAccessProvider
    /// Serveur Shreddish (codes d'invitation) ; `nil` : mode clé.
    let server: ServerAccess?
    let client: OpenAIClient
    let generator: PlanGenerator
    /// Recettes rédigées en arrière-plan (spec 010).
    let recipes: RecipeGenerator
    /// Rappels locaux (spec 016).
    let notifications: NotificationService
    /// Abonnement (spec 017).
    let subscriptions: SubscriptionStore
    /// Génération demandée sans abonnement (ni essai en cours) : écran d'abonnement.
    var needsPaywall = false
    /// Réseau : bandeau hors ligne, reprise des actions en attente (spec 017).
    let network: NetworkMonitor
    /// Apple Watch (spec 017).
    let watch: WatchBridge
    /// Apple Santé, désactivé par défaut (spec 017).
    let health: HealthService
    /// Hydratation, désactivée par défaut (spec 034).
    let hydration: HydrationService
    /// Actions IA interrompues faute de réseau, gardées entre deux lancements (FR-1702).
    let pendingQueue: PendingAIQueue
    /// Produits emballés par code-barres (journal rapide, spec 017).
    let packagedFoods = OpenFoodFactsClient(transport: URLSessionTransport())
    let isUITest: Bool
    /// iCloud, désactivé par défaut (spec 039).
    let cloud: CloudSync

    var selectedTab: Tab = .meals {
        didSet { if oldValue != selectedTab { arrival = TabArrival(from: oldValue, count: arrival.count + 1) } }
    }
    /// Dernier changement d'onglet : la pastille de la barre part de l'onglet quitté (spec 035). Lu à l'arrivée sur une page, jamais
    /// observé : une page cachée ne se redessine pas.
    @ObservationIgnored private(set) var arrival = TabArrival(from: .meals, count: 0)
    /// Onglet déjà affiché touché de nouveau : retour en haut de la page.
    private(set) var tabReselected = 0
    /// Profil demandé depuis la barre latérale (iPad).
    var profileRequested = 0
    /// Menu du bouton « + » ouvert, puis saisie choisie.
    var isAddMenuOpen = false
    var quickAction: QuickAction?
    /// Mot bref affiché quelques secondes (« Un verre ajouté, 250 ml »).
    var toast: String?

    /// Onglet touché dans la barre.
    func select(_ tab: Tab) {
        if tab == selectedTab { tabReselected += 1 } else { selectedTab = tab }
    }

    /// Widget touché : fiche du prochain repas, sinon le jour (spec 036, FR-3608).
    func open(_ link: GlanceLink) {
        selectedTab = .meals
        deepLink = switch link {
        case .today: .today
        case let .meal(dayKey, order): .meal(MealRef(dayKey: dayKey, order: order))
        }
    }

    /// Action IA demandée sans consentement : écran d'accord affiché (spec 017).
    var needsAIConsent = false
    /// Profil tout juste enregistré : premier lancement gardé à l'écran, le temps de montrer la cible.
    var isRevealingTarget = false
    /// Écran à ouvrir (toucher d'un rappel), consommé par l'onglet concerné.
    var deepLink: DeepLink?
    /// Génération IA en cours : un seul appel à la fois.
    var busyMessage: String?
    /// Plats déjà reçus pendant la génération d'une semaine, affichés en direct (spec 017).
    var liveMeals: [LiveMeal] = []
    /// Semaine en cours de génération : écran dédié (grille des jours, kcal), puis « semaine prête ».
    var liveWeek: LiveWeek?
    /// Semaine enregistrée : célébration avant de fermer l'écran de génération.
    var weekReady = false
    var errorMessage: String?
    var warningMessage: String?
    /// Planning de la dernière action : avertissement et « Réduire le coût » affichés sur lui seul, montré à la fin
    /// d'une génération ; `nil` : action sans planning (avertissement montré partout).
    var warningPlanID: UUID?
    /// Planning visé par une alerte (budget, allergène, jour hors cible…) à la fin de la dernière action : montré
    /// dans l'onglet Repas avec son avertissement ; sans alerte, la semaine affichée ne change pas.
    var alertPlanID: UUID?
    /// Dernier repas remplacé à la main : on peut le remettre (appui involontaire, objet tombé sur l'écran).
    var undoableReplacement: ReplacedMeal?
    /// Dernier ajustement de calibration appliqué (spec 002).
    var calibrationMessage: String?
    /// Bandeau du budget effacé (réglage de l'appareil, non observé) : change pour rafraîchir la pastille et la feuille.
    var dismissedNotices = 0
    /// Jour affiché, observé : les écrans se recalent à minuit et au retour dans l'app un autre jour.
    private(set) var dayKey: Int

    /// Aujourd'hui, lu de l'horloge ; la lecture de `dayKey` abonne la vue au changement de jour.
    var today: LocalDay {
        _ = dayKey
        return clock.today
    }

    /// Changement de jour (minuit, retour dans l'app) : écrans recalculés.
    func refreshDay() {
        let key = clock.today.key
        if key != dayKey { dayKey = key }
    }

    init(
        clock: any AppClock, keyStore: any APIKeyStore, transport: any AITransport, isUITest: Bool = false,
        matchCache: any FoodMatchCache = InMemoryFoodMatchCache(), server: ServerAccess? = nil
    ) {
        self.clock = clock
        dayKey = clock.today.key
        // Serveur configuré : jamais la clé du build (FR-3109).
        let access: any AIAccessProvider = server ?? KeyAccess(keyStore: keyStore)
        self.access = access
        self.server = server
        self.isUITest = isUITest
        client = OpenAIClient(transport: transport)
        generator = PlanGenerator(client: client, access: access, clock: clock, matchCache: matchCache)
        recipes = RecipeGenerator(client: client, access: access)
        notifications = NotificationService(enabled: !isUITest)
        health = HealthService(enabled: !isUITest)
        hydration = HydrationService(defaults: isUITest ? Self.volatileDefaults("uitest-hydration") : .standard)
        pendingQueue = PendingAIQueue(suite: isUITest ? "uitest-pending" : nil)
        network = NetworkMonitor(enabled: !isUITest)
        cloud = CloudSync(isAvailable: !isUITest && CloudSync.isSupported)
        #if DEBUG
        watch = WatchBridge(enabled: !isUITest, sharesDay: !isUITest || ProcessInfo.processInfo.arguments.contains("-uitest-widgets"))
        subscriptions = SubscriptionStore(enforced: false, sync: isUITest ? nil : .live())
        #else
        watch = WatchBridge(enabled: true, sharesDay: true)
        subscriptions = SubscriptionStore(enforced: !isUITest, sync: isUITest ? nil : .live())
        #endif
    }

    static func live(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppModel {
        // Spec 032 S-11 : `-uitest` sans effet en Release (transport simulé absent du binaire).
        #if DEBUG
        if arguments.contains("-uitest") {
            AIConsent.defaults = UserDefaults(suiteName: "uitest") ?? .standard
            if !arguments.contains("-uitest-no-consent") { AIConsent.grant() } else { AIConsent.revoke() }
            // Base vide à chaque lancement : réglages de l'appareil (structure, budget, achats malins) remis à zéro.
            DayStructure.store(nil)
            UserDefaults.standard.removeObject(forKey: SmartBuyChoices.storageKey)
            UserDefaults.standard.removeObject(forKey: BudgetNotice.storageKey)
            ManualStock.clear()
            let key = arguments.contains("-uitest-no-key") ? nil : "sk-uitest-0000"
            return AppModel(
                clock: SystemClock(), keyStore: InMemoryKeyStore(key: key), transport: UITestAITransport(), isUITest: true
            )
        }
        #endif
        LegacyKeychain.deleteStoredKey()
        return AppModel(
            clock: SystemClock(), keyStore: BundledKeyStore(), transport: URLSessionTransport(),
            matchCache: UserDefaultsFoodMatchCache(), server: ServerAccess.live()
        )
    }

    /// Réglages d'appareil propres aux tests d'interface, vidés à chaque lancement.
    static func volatileDefaults(_ suite: String) -> UserDefaults {
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    /// IA utilisable : serveur configuré ou clé présente.
    var hasAPIKey: Bool { access.isConfigured }

    /// Menus ou courses reçus d'un autre appareil : rappels, widgets et montre à jour.
    func cloudDidUpdate() {
        watch.push()
        Task { await notifications.reschedule() }
    }

    /// Accès du serveur relu (code d'invitation activé ailleurs, révoqué, expiré) ; hors réseau : inchangé.
    /// `registers` : appareil enregistré s'il ne l'est pas encore, seulement quand l'utilisateur lance une action IA.
    func refreshServerAccess(registers: Bool = false) async {
        guard let server, let until = try? await server.accessUntil(registers: registers) else { return }
        subscriptions.setServerAccess(until: until)
    }

    /// Droits relus avant une action, 4 secondes au plus : serveur lent, l'écran d'abonnement n'attend pas.
    private func refreshAccessBriefly() async {
        let check = Task { await refreshServerAccess(registers: true) }
        let limit = Task {
            try await Task.sleep(for: .seconds(4))
            check.cancel()
        }
        await check.value
        limit.cancel()
    }

    #if DEBUG
    /// Active un code d'invitation (spec 031 FR-3110), build de dev seulement (spec 032) ; message d'erreur lisible en cas d'échec.
    func redeemInvite(_ code: String) async -> String? {
        guard let server else { return InviteError.unreachable.message }
        do {
            let until = try await server.redeem(code: code)
            subscriptions.setServerAccess(until: until)
            return nil
        } catch {
            return error.message
        }
    }
    #endif

    /// Site qui affiche les listes partagées par lien (spec 037) ; `nil` sans serveur.
    var listSite: URL? { server?.baseURL ?? (isUITest ? URL(string: "https://shreddish.test") : nil) }

    /// Signalement possible : serveur configuré (ou transport simulé des tests d'interface).
    var canReportMeals: Bool { server != nil || isUITest }

    /// Repas de l'IA signalé (spec 032) ; vrai si le serveur l'a reçu.
    func report(_ meal: MealDTO, reason: MealReport.Reason, comment: String) async -> Bool {
        guard let server else { return isUITest }
        return await server.report(reason: reason.rawValue, content: MealReport.content(of: meal), comment: comment)
    }

    var isBusy: Bool { busyMessage != nil || isStarting }
    /// Action en train de partir (accord, droits relus) : posé avant toute attente, une seconde action ne part pas.
    private var isStarting = false
    private static let log = Logger(subsystem: "app.shreddish", category: "ai")

    /// Lance une action IA avec indicateur de chargement et message d'erreur lisible ; ensuite, recettes
    /// manquantes rédigées en arrière-plan (spec 010).
    /// `liveWeek` : génération d'une semaine, montrée sur l'écran dédié.
    /// Issue d'une action IA : faite, en échec (erreur affichée), ou remise à plus tard (hors ligne, accord ou
    /// abonnement manquant, autre action en cours).
    enum RunOutcome { case done, failed, deferred }

    /// `queued` : description rejouable de l'action, gardée si le réseau manque (sinon : en mémoire seulement).
    @discardableResult
    func run(
        _ message: String, recipesIn context: ModelContext? = nil, liveWeek: LiveWeek? = nil,
        queued: PendingAIAction? = nil, _ action: @escaping () async throws(AIError) -> [ValidationIssue]
    ) async -> RunOutcome {
        guard !isBusy else { return .deferred }
        // Verrou pris avant les attentes qui suivent (accord, droits) : deux appuis ne lancent jamais deux actions.
        isStarting = true
        defer { isStarting = false }
        guard AIConsent.isGranted else {
            // Relancée telle quelle si l'accord est donné dans la feuille (`resumeAfterConsent`).
            awaitingConsent = PendingRun(message: message, context: context, liveWeek: liveWeek, queued: queued, action: action)
            // Laisse se fermer la feuille ou le menu qui a lancé l'action : une seule feuille à la fois.
            try? await Task.sleep(for: .milliseconds(700))
            needsAIConsent = true
            return .deferred
        }
        // Droits relus avant de refuser : au lancement, ceux déjà acquis ne sont pas encore chargés.
        if !subscriptions.hasAccess {
            await subscriptions.refresh()
            if !subscriptions.hasAccess { await refreshAccessBriefly() }
        }
        guard subscriptions.hasAccess else {
            // Relancée après l'achat (`resumeAfterPaywall`) : l'essai démarré, la semaine demandée part.
            awaitingAccess = PendingRun(message: message, context: context, liveWeek: liveWeek, queued: queued, action: action)
            try? await Task.sleep(for: .milliseconds(700))
            needsPaywall = true
            return .deferred
        }
        // Génération d'une à deux minutes : l'écran ne se verrouille pas seul (la requête serait coupée) ; app quittée,
        // temps accordé par iOS pour finir (30 s environ).
        let awake = StayAwake()
        defer { awake.end() }
        self.liveWeek = liveWeek
        busyMessage = message
        errorMessage = nil
        warningMessage = nil
        alertPlanID = nil
        // Semaine : planning connu une fois enregistré (posé par l'action).
        warningPlanID = queued?.planID
        defer {
            busyMessage = nil
            liveMeals = []
            self.liveWeek = nil
            weekReady = false
        }
        do {
            let warnings = try await resilient(action)
            if liveWeek != nil, !isUITest {
                // FR-1717 : la semaine pleine reste à l'écran un instant, « Ta semaine est prête ».
                weekReady = true
                try? await Task.sleep(for: .milliseconds(1700))
            }
            warningMessage = Self.describe(warnings)
            alertPlanID = Self.alertPlanID(for: warnings, planID: warningPlanID)
            if let context { recipes.fillMissing(in: context) }
            await notifications.reschedule()
            return .done
        } catch {
            if (error == .offline || error == .timeout) && !network.isOnline {
                // Hors ligne : rien n'est perdu, l'action repart au retour du réseau (spec 017, FR-1702), même
                // après la fermeture de l'app quand elle est décrite.
                if let queued {
                    pendingQueue.enqueue(PendingAIRequest(action: queued, message: message, queuedAt: clock.now))
                } else {
                    pending = PendingRun(message: message, context: context, action: action)
                }
                let action = message.replacingOccurrences(of: "…", with: "")
                // Bandeau hors ligne montré quel que soit le planning affiché (comme Android).
                warningPlanID = nil
                warningMessage = String(localized: "Hors ligne : « \(action) » reprendra au retour du réseau.")
                return .deferred
            } else if error == .accessRequired, server != nil, subscriptions.isSubscribed {
                // Abonné d'après Apple, preuve pas encore acceptée par le serveur : panne passagère, jamais l'écran d'achat.
                errorMessage = AIError.serviceUnavailable.userMessage
                return .failed
            } else if error == .accessRequired, server != nil {
                // Code révoqué ou expiré, abonnement échu : écran d'abonnement.
                subscriptions.setServerAccess(until: nil)
                awaitingAccess = PendingRun(message: message, context: context, liveWeek: liveWeek, queued: queued, action: action)
                needsPaywall = true
                return .deferred
            } else if error == .offline {
                // Réseau en ligne mais serveur injoignable : panne du service, pas une coupure ; rien en file.
                errorMessage = AIError.serviceUnavailable.userMessage
                return .failed
            } else {
                if case let .unexpected(detail) = error {
                    // Détail technique dans les journaux seulement ; message fixe à l'écran.
                    Self.log.error("Action IA en échec : \(detail, privacy: .public)")
                }
                errorMessage = error.userMessage
                return .failed
            }
        }
    }

    /// App passée en arrière-plan pendant l'action en cours.
    private var leftDuringAction = false

    func didEnterBackground() {
        leftDuringAction = isBusy
        notifications.markSeen()
    }

    /// App quittée pendant la génération : iOS a coupé la requête alors que le réseau est là. Relancée une fois au retour,
    /// sur le même ticket : ni semaine perdue, ni seconde unité de quota.
    private func resilient(_ action: () async throws(AIError) -> [ValidationIssue]) async throws(AIError) -> [ValidationIssue] {
        leftDuringAction = false
        do {
            return try await withProof(action)
        } catch {
            guard error == .offline || error == .timeout else { throw error }
            await server?.keepLastTicket()
            guard leftDuringAction, network.isOnline else { throw error }
        }
        while UIApplication.shared.applicationState == .background { try? await Task.sleep(for: .seconds(1)) }
        liveMeals = []
        return try await withProof(action)
    }

    /// Refus « abonnement requis » alors qu'Apple confirme l'abonnement : preuve renvoyée au serveur, action relancée
    /// une seule fois. Sinon le refus remonte (écran d'abonnement).
    /// `resend` : renvoi de la preuve, remplacé dans les tests (StoreKit absent).
    func withProof<T>(
        resend: (() async -> Bool)? = nil, _ action: () async throws(AIError) -> T
    ) async throws(AIError) -> T {
        do {
            return try await action()
        } catch {
            guard error == .accessRequired, server != nil else { throw error }
            let accepted = if let resend { await resend() } else { await subscriptions.resendProof() }
            guard accepted else { throw error }
        }
        return try await action()
    }

    /// Action IA interrompue faute de réseau.
    struct PendingRun {
        let message: String
        let context: ModelContext?
        var liveWeek: LiveWeek?
        var queued: PendingAIAction?
        let action: () async throws(AIError) -> [ValidationIssue]
    }

    private(set) var pending: PendingRun?
    /// Action IA arrêtée faute d'accord : relancée dès l'accord donné, oubliée sinon.
    private var awaitingConsent: PendingRun?

    /// Accord donné dans la feuille : l'action qui l'attendait part, une fois la feuille fermée.
    func resumeAfterConsent() async {
        guard let run = awaitingConsent else { return }
        awaitingConsent = nil
        try? await Task.sleep(for: .milliseconds(500))
        await self.run(run.message, recipesIn: run.context, liveWeek: run.liveWeek, queued: run.queued, run.action)
    }

    func cancelAwaitingConsent() { awaitingConsent = nil }

    /// Action IA arrêtée par l'écran d'abonnement : relancée une fois l'accès ouvert, oubliée si l'écran est fermé sans achat.
    private var awaitingAccess: PendingRun?

    func resumeAfterPaywall() async {
        guard let run = awaitingAccess else { return }
        awaitingAccess = nil
        guard subscriptions.hasAccess else { return }
        await self.run(run.message, recipesIn: run.context, liveWeek: run.liveWeek, queued: run.queued, run.action)
    }

    /// « Tout supprimer » : actions IA en attente oubliées (file, coupure en cours, accord attendu).
    func forgetPendingWork() {
        pending = nil
        awaitingConsent = nil
        awaitingAccess = nil
        pendingQueue.removeAll()
        recipes.forget()
    }

    /// Réseau revenu ou app relancée : actions en attente relancées, dans l'ordre.
    func resumePending(in context: ModelContext) async {
        guard !isBusy else { return }
        if let pending {
            self.pending = nil
            await run(pending.message, recipesIn: pending.context, pending.action)
        }
        // Retirée seulement une fois exécutée (ou abandonnée) : survit à une fermeture en cours de route ;
        // remise à plus tard (hors ligne, accord, abonnement) : file gardée telle quelle.
        for request in pendingQueue.pruned(now: clock.now) {
            guard network.isOnline else { return }
            if await replay(request, in: context) == .deferred { return }
            pendingQueue.remove(request)
        }
    }

    /// Rappel pour le flux de la semaine : plats reçus publiés sur l'acteur principal.
    var liveMealsHandler: @Sendable (String) -> Void {
        // Lecture incrémentale, publiée tous les ~400 caractères : des milliers de deltas par semaine.
        let progress = StreamProgress()
        let reader = LiveMeals.Reader()
        return { [weak self] text in
            guard progress.shouldParse(length: text.utf8.count) else { return }
            let meals = reader.read(text)
            Task { @MainActor in
                guard let self, meals != self.liveMeals else { return }
                self.liveMeals = meals
            }
        }
    }

    /// Planning à afficher à la fin d'une action : le sien dès qu'une alerte le concerne (courses au-dessus du
    /// plafond, allergène, jour hors cible…), sinon `nil` et la semaine affichée ne bouge pas (2026-12-08). Courses
    /// sous le plafond : information, pas une alerte (2026-12-15).
    static func alertPlanID(for warnings: [ValidationIssue], planID: UUID?) -> UUID? {
        let overCeiling = warnings.contains { if case .weekOverBudget = $0 { true } else { false } }
        return describe(warnings) == nil && !overCeiling ? nil : planID
    }

    /// Avertissements de la dernière action en une phrase. Budget à part (2026-12-15) : le bandeau du planning le
    /// montre d'après les courses du foyer (alerte au-dessus du plafond, information sous le plafond), les montants
    /// de ces avertissements étant ceux d'une portion.
    static func describe(_ warnings: [ValidationIssue]) -> String? {
        var offTarget = 0
        var unverified = 0
        var allergyFlagged = 0
        for warning in warnings {
            switch warning {
            case .dayOffTarget: offTarget += 1
            case let .unverifiedMeals(count): unverified += count
            case let .allergyFlagged(count): allergyFlagged += count
            // Budget (bandeau du planning) et plafond de la part restante (repas, jour) : pas ici.
            default: break
            }
        }
        var parts: [String] = []
        if allergyFlagged > 0 { parts.append(String(localized: "\(allergyFlagged) repas à vérifier : allergène possible")) }
        if offTarget > 0 { parts.append(String(localized: "\(offTarget) jours à plus de 10 % de ta cible")) }
        if unverified > 0 { parts.append(String(localized: "\(unverified) repas aux macros estimées par l'IA")) }
        parts += warnings.contains(.batchCookingSkipped)
            ? [String(localized: "pas de batch cooking cette semaine (planning fait jour par jour)")] : []
        guard !parts.isEmpty else { return nil }
        // Phrase : majuscule en tête, accord selon le nombre de points signalés.
        let joined = parts.joined(separator: " · ")
        let sentence = joined.prefix(1).uppercased(with: .current) + joined.dropFirst()
        return parts.count == 1
            ? String(localized: "\(sentence). Signalé dans le planning.")
            : String(localized: "\(sentence). Signalés dans le planning.")
    }
}

/// Repas d'avant un remplacement : jour, rang, contenu et statut.
/// Repas remplacé, pour « Remettre l'ancien repas » : nouveau repas visé par son identifiant, jamais par son rang
/// (un jour régénéré entre-temps ne doit pas être écrasé).
struct ReplacedMeal {
    let dayID: PersistentIdentifier
    var replacementID: PersistentIdentifier?
    let previous: MealDTO
    let status: MealStatus
    let eatenFraction: Double?
    let statusChangedAt: Date?
}

/// Écran gardé allumé et temps d'arrière-plan pendant une génération.
@MainActor
private final class StayAwake {
    private var task = UIBackgroundTaskIdentifier.invalid

    init() {
        UIApplication.shared.isIdleTimerDisabled = true
        task = UIApplication.shared.beginBackgroundTask(withName: "generation") { [weak self] in self?.endTask() }
    }

    func end() {
        UIApplication.shared.isIdleTimerDisabled = false
        endTask()
    }

    private func endTask() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}
