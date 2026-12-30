package app.shreddish

import android.content.Context
import app.shreddish.ai.OpenAIClient
import app.shreddish.ai.StoredFoodMatchCache
import app.shreddish.core.AIClient
import app.shreddish.core.AIError
import app.shreddish.core.FoodMatchCache
import app.shreddish.core.LiveMeal
import app.shreddish.core.LiveMeals
import app.shreddish.core.PendingAIAction
import app.shreddish.core.PendingAIQueue
import app.shreddish.core.PendingAIRequest
import app.shreddish.core.PendingStorage
import app.shreddish.core.PlanGenerator
import app.shreddish.core.QuotaKind
import app.shreddish.core.quotaKind
import app.shreddish.core.StubAI
import app.shreddish.core.ValidationIssue
import app.shreddish.data.AIConsent
import app.shreddish.data.PlanStore
import app.shreddish.data.PreferencesEntity
import app.shreddish.data.ShreddishDatabase
import app.shreddish.data.key
import app.shreddish.data.toggle
import app.shreddish.ui.Format
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.util.Locale

/** Semaine en cours de génération : écran dédié (spec 017, FR-1717). */
data class LiveWeek(val startDay: LocalDate, val dayCount: Int, val mealsPerDay: Int, val targetKcal: Int?)

/** Repas d'avant un remplacement : nouveau repas visé par son identifiant, jamais par son rang. */
data class ReplacedMeal(val dayId: Long, val replacementId: Long, val previous: app.shreddish.core.MealDTO, val statusRaw: String, val eatenFraction: Double?, val statusChangedAtMillis: Long?)

/** État des actions IA, observé par les écrans (portage de la partie IA d'`AppModel` iOS). */
data class AIState(
    /** Action en cours : un seul appel à la fois. */
    val busyMessage: String? = null,
    val liveWeek: LiveWeek? = null,
    val liveMeals: List<LiveMeal> = emptyList(),
    /** Semaine enregistrée : « Ta semaine est prête » avant de fermer l'écran de génération. */
    val weekReady: Boolean = false,
    val errorMessage: String? = null,
    /**
     * Avertissements de la dernière action, gardés tels quels et mis en phrase à l'affichage (`warningMessage`) : la
     * bannière suit la langue de l'appareil si elle change ensuite.
     */
    val warnings: List<ValidationIssue> = emptyList(),
    /** Action mise en attente hors ligne (son libellé) : « reprendra au retour du réseau ». */
    val offlineAction: String? = null,
    /** Action demandée sans accord : écran d'accord affiché. */
    val needsConsent: Boolean = false,
    /** Action demandée sans abonnement (paiement exigé) : écran d'abonnement affiché. */
    val needsPaywall: Boolean = false,
    /** Dernier repas remplacé à la main : on peut le remettre. */
    val undoable: ReplacedMeal? = null,
    /**
     * Planning de la dernière action : avertissement et « Réduire le coût » affichés sur lui seul, montré à la fin d'une
     * génération ; null : action sans planning (avertissement montré partout).
     */
    val warningPlanId: String? = null,
    /**
     * Planning visé par une alerte (budget, allergène, jour hors cible…) à la fin de l'action : montré dans l'onglet
     * Semaine avec son avertissement ; sans alerte, rien ne bouge.
     */
    val alertPlanId: String? = null,
) {
    val isBusy get() = busyMessage != null
}

/**
 * Actions IA de l'app, à l'échelle de l'application : une rotation d'écran n'annule jamais une génération payée.
 * `stub` : réponses simulées (debug, `--ez stub true`), aucun appel réseau.
 */
class AppModel(private val context: Context, private val database: ShreddishDatabase, private val apiKey: String, backendURL: String = "") {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    /**
     * Données des onglets lues dès le lancement et gardées : Room répond après la première image (SwiftData lit pendant
     * le rendu sur iOS), les onglets s'affichent ainsi pleins. `null` tant que pas lu.
     */
    inner class TabData {
        private fun <T> kotlinx.coroutines.flow.Flow<T>.preloaded(): StateFlow<T?> =
            stateIn<T?>(scope, kotlinx.coroutines.flow.SharingStarted.Eagerly, null)
        private val store = app.shreddish.data.PlanStore(database)
        val activePlans = store.observeActive().preloaded()
        val allPlans = store.observeAll().preloaded()
        val freeExtras = database.journal().observeFreeExtras().preloaded()
        val items = database.shopping().observeItems().preloaded()
        val validations = database.shopping().observeValidations().preloaded()
        val receipts = database.shopping().observeReceipts().preloaded()
        val choices = database.shopping().observeChoices().preloaded()
        val recipes = database.recipes().observe().preloaded()
        val weights = database.profiles().weights().preloaded()
        val measurements = database.progress().observeMeasurements().preloaded()
    }
    val tabData = TabData()

    /**
     * Catalogues JSON (Ciqual, prix, régimes, allergènes) lus en arrière-plan dès le lancement : sinon lus au premier
     * écran qui s'en sert, sur le fil principal (saccade).
     */
    private val _catalogsReady = MutableStateFlow(false)
    val catalogsReady: StateFlow<Boolean> = _catalogsReady
    init {
        scope.launch(Dispatchers.Default) {
            app.shreddish.core.FoodCatalog.shared
            app.shreddish.core.PriceCatalog.shared
            app.shreddish.core.Diets.all
            app.shreddish.core.Allergens.all
            _catalogsReady.value = true
        }
    }
    private val consent = AIConsent(context)
    private val device = app.shreddish.data.DeviceSettings(context)
    private val _consentGranted = MutableStateFlow(consent.isGranted)
    /** Accord pour l'envoi à OpenAI, observé par les Réglages. */
    val consentGranted: StateFlow<Boolean> = _consentGranted
    init { app.shreddish.data.PlanHackStore.prefs = context.getSharedPreferences("device", Context.MODE_PRIVATE) }
    private val _variety = MutableStateFlow(device.variety)
    /** Façon de manger (spec 027, FR-2719) ; null : automatique, selon le budget (FR-2720). */
    val variety: StateFlow<app.shreddish.core.Variety?> = _variety
    fun setVariety(value: app.shreddish.core.Variety?) { device.variety = value; _variety.value = value }
    private val _appearance = MutableStateFlow(device.appearance)
    val appearance: StateFlow<app.shreddish.data.DeviceSettings.Appearance> = _appearance
    private val matchCache: FoodMatchCache = StoredFoodMatchCache(context)
    private val store = PlanStore(database)
    private val _state = MutableStateFlow(AIState())
    val state: StateFlow<AIState> = _state

    /** Niveau de prix (spec 024). */
    val prices = Prices(context, database)
    val shopping = app.shreddish.data.ShoppingStore(database)

    init {
        scope.launch { prices.refresh() }
        // Budget de l'appareil pour les protéines adaptées (spec 027, FR-2717) : préférences, foyer, astuces, prix.
        scope.launch {
            kotlinx.coroutines.flow.combine(
                database.preferences().observe(), database.members().observe(), database.shopping().observeChoices(), prices.level, variety,
            ) { prefs, members, choices, level, variety ->
                prefs?.let { p ->
                    val settings = p.settings(members.flatMap { it.allergies })
                    app.shreddish.core.BudgetProtein.Budget(
                        // Budget saisi par portion (2026-12-15) : seul le niveau de prix le ramène en euros France.
                        p.budgetCeilingPerPortion / level.factor, app.shreddish.core.BudgetBasis.CHECKOUT,
                        settings.excludedFoods, app.shreddish.core.AllergyGuard.promptAllergies(settings.allergies), settings.diets,
                        choices.filter { it.accepted }.map { it.productId }.toSet(), variety ?: app.shreddish.core.Variety.BALANCED, variety == null,
                    )
                }
            }.collect { app.shreddish.core.BudgetProtein.device = it }
        }
    }

    /** Préférences neuves : budget par défaut dans la devise locale. */
    fun newPreferences() = PreferencesEntity(weeklyBudget = prices.defaultBudget)

    /**
     * Serveur Shreddish (spec 031) si `BACKEND_URL` est fixée au build : chaque action IA passe par lui (quota,
     * ticket, proxy) et la clé du build n'est jamais utilisée. Absent : clé du build, appels directs (développement).
     */
    val backend = app.shreddish.ai.Backend.of(context, backendURL, BuildConfig.DEBUG)
    val serverMode get() = backend != null

    /** Recettes rédigées en arrière-plan (spec 010) : un ticket « recette » par recette et par déroulé de session. */
    val recipes = app.shreddish.ai.RecipeWriter(
        context, database, scope, client = { kind -> aiClient(kind) },
        consented = { consent.isGranted && (backend == null || stub || hasAIAccess()) },
    )

    var stub = false
    val hasAPIKey get() = stub || backend != null || apiKey.isNotBlank()

    /**
     * Client IA d'une action de type `kind` : réponses simulées, clé du build, ou ticket du serveur pris tout de suite
     * (quota consommé, refus levés ici) et partagé par tous les appels de l'action.
     */
    private suspend fun aiClient(kind: QuotaKind): AIClient = when {
        stub -> slowStub
        // Abonné dont le serveur n'a pas vu le renouvellement : preuve renvoyée, un seul nouvel essai.
        backend != null -> backend.client(kind) { subscriptions.recoverAccess() }
        else -> OpenAIClient(apiKey)
    }

    /**
     * IA permise sur l'appareil (comme iOS) : abonnement Google Play, code d'invitation encore valable (mode serveur),
     * ou paiement non exigé (debug). Le serveur reste juge : refus → écran d'abonnement.
     */
    private fun hasAIAccess() = subscriptions.hasAccess || backend?.hasAccess() == true

    /** Fin de l'accès par code d'invitation (mode serveur, dev seulement), observée par l'écran de saisie. */
    val inviteAccessEnd: StateFlow<java.time.Instant?> = backend?.accessEnd ?: MutableStateFlow(null)

    /** Code d'invitation saisi (dev seulement : `BuildConfig.INVITES`) : null si activé (recettes en attente relancées), sinon la raison du refus. */
    suspend fun redeemInvite(code: String): app.shreddish.core.RedeemFailure? {
        // `redeem` renvoie null quand le code est activé : seul un serveur absent vaut « injoignable ».
        val server = backend ?: return app.shreddish.core.RedeemFailure.UNREACHABLE
        val failure = server.redeem(code)
        if (failure == null) { recipes.resume(); recipes.fillMissing() }
        return failure
    }

    /** Repas signalé (spec 032, 2026-12-22) : envoi à l'échelle de l'application, gardé à la rotation. */
    enum class ReportState { IDLE, SENDING, SENT, FAILED }
    private val _report = MutableStateFlow(ReportState.IDLE)
    val report: StateFlow<ReportState> = _report
    fun openReport() { if (_report.value != ReportState.SENDING) _report.value = ReportState.IDLE }

    fun sendReport(reason: app.shreddish.core.ReportReason, meal: app.shreddish.core.MealDTO, comment: String) {
        val server = backend ?: return
        if (_report.value == ReportState.SENDING) return
        _report.value = ReportState.SENDING
        scope.launch { _report.value = if (server.report(reason, meal, comment)) ReportState.SENT else ReportState.FAILED }
    }

    /** Réponses simulées livrées en flux, comme une vraie génération (écran en direct, rotation pendant l'appel). */
    private val slowStub = AIClient { kind, instructions, input, onText ->
        // Comme le vrai client : sans réseau, échec « hors ligne » (essai de la file d'attente).
        if (!network.isOnline.value) throw AIError.Offline
        val text = StubAI.client.generate(kind, instructions, input, null)
        if (onText != null) {
            for (end in 400..text.length step 400) { delay(60); onText(text.substring(0, end)) }
            onText(text)
        } else delay(300)
        text
    }

    /** Avertissement de la dernière action lu et refermé. */
    fun dismissWarning() = _state.update { it.copy(warnings = emptyList(), offlineAction = null) }
    fun dismissError() = _state.update { it.copy(errorMessage = null) }
    fun dismissConsent() {
        awaitingConsent = null
        _state.update { it.copy(needsConsent = false) }
    }

    /** Action IA arrêtée faute d'accord : relancée dès l'accord donné (`grantConsent`), oubliée sinon. */
    private var awaitingConsent: (suspend () -> Unit)? = null
    fun dismissPaywall() = _state.update { it.copy(needsPaywall = false) }

    /** Abonnement Google Play ; exigé seulement hors debug (comme iOS en Release). Achat envoyé au serveur s'il y en a un. */
    val subscriptions = app.shreddish.billing.SubscriptionStore(
        context, scope, enforced = BuildConfig.ENFORCE_SUBSCRIPTION, sync = backend?.let { b -> { b.sendPurchase(it) } },
        resend = backend?.let { b -> { b.resendPurchase(it) } },
    )
    fun grantConsent() {
        consent.grant()
        _consentGranted.value = true
        _state.update { it.copy(needsConsent = false) }
        awaitingConsent?.let { resume -> awaitingConsent = null; scope.launch { resume() } }
    }

    fun setConsent(on: Boolean) {
        if (on) consent.grant() else consent.revoke()
        _consentGranted.value = on
    }

    fun setAppearance(value: app.shreddish.data.DeviceSettings.Appearance) {
        device.appearance = value
        _appearance.value = value
    }

    /** Préférences enregistrées (créées aux valeurs par défaut au premier changement). */
    fun savePreferences(preferences: PreferencesEntity) {
        scope.launch {
            val old = database.preferences().read()
            database.preferences().save(preferences)
            // Compléments possédés : hors liste de courses.
            if (old?.supplementsJson != preferences.supplementsJson) shopping.rebuildActive()
        }
    }

    /** Membre enregistré ; nouveau poids : pesée du jour, pour suivre ses progrès (FR-1704). */
    fun saveMember(member: app.shreddish.data.MemberEntity) {
        scope.launch {
            val dao = database.members()
            val previous = dao.all().firstOrNull { it.id == member.id }?.weightKg
            dao.save(member)
            val kg = member.weightKg
            if (kg != null && (kg != previous || dao.weights(member.id).isEmpty())) {
                val today = dayKey(LocalDate.now())
                val existing = dao.weights(member.id).firstOrNull { it.dayKey == today }
                dao.saveWeight(app.shreddish.data.MemberWeightEntity(id = existing?.id ?: java.util.UUID.randomUUID().toString(), memberId = member.id,
                    dayKey = today, weightKg = kg, recordedAtMillis = System.currentTimeMillis()))
            }
            shopping.rebuildActive()
        }
    }

    fun deleteMember(member: app.shreddish.data.MemberEntity) {
        scope.launch {
            database.members().delete(member)
            database.members().deleteIntakes(member.id)
            database.members().deleteWeights(member.id)
            shopping.rebuildActive()
        }
    }

    /** Repas du planning mangé par un membre (une fois par jour et par repas : nouvelle saisie remplace). */
    fun logMemberMeal(member: app.shreddish.data.MemberEntity, meal: app.shreddish.data.MealEntity, dayKey: Int, fraction: Double) {
        scope.launch {
            database.members().deleteMealIntake(member.id, dayKey, meal.order)
            database.members().saveIntake(app.shreddish.data.MemberIntakeEntity.meal(meal.dto, meal.order, member, dayKey, fraction, System.currentTimeMillis()))
        }
    }

    fun unlogMemberMeal(memberId: String, dayKey: Int, order: Int) { scope.launch { database.members().deleteMealIntake(memberId, dayKey, order) } }

    fun addMemberExtra(memberId: String, dayKey: Int, name: String, kcal: Double, proteinG: Double) {
        scope.launch {
            database.members().saveIntake(app.shreddish.data.MemberIntakeEntity(memberId = memberId, dayKey = dayKey, name = name, kcal = maxOf(0.0, kcal),
                proteinG = maxOf(0.0, proteinG), carbsG = 0.0, fatG = 0.0, loggedAtMillis = System.currentTimeMillis()))
        }
    }

    fun deleteMemberIntake(id: String) { scope.launch { database.members().deleteIntake(id) } }

    fun toggleItem(item: app.shreddish.data.ShoppingItemEntity, plan: app.shreddish.data.PlanEntity) {
        scope.launch {
            shopping.toggle(item)
            followingRebuild?.cancel()
            // Restes déjà achetés reportés sur le planning suivant : recalcul différé, une fois pour une série de coches.
            // Ligne décochée : achat figé recalculé avec les autres lignes non cochées (FR-2727).
            followingRebuild = scope.launch { delay(600); shopping.rebuildIfStale(plan.id); shopping.rebuildFollowing(plan) }
        }
    }
    private var followingRebuild: kotlinx.coroutines.Job? = null

    fun uncheckAll(plan: app.shreddish.data.PlanEntity) { scope.launch { database.shopping().uncheckAll(plan.id); shopping.rebuild(plan.id); shopping.rebuildFollowing(plan) } }
    fun validateShopping(planId: String) { scope.launch { shopping.validate(planId) } }
    fun reopenShopping(planId: String) { scope.launch { shopping.reopen(planId) } }
    fun decideSmartBuy(productId: String, accepted: Boolean) { scope.launch { shopping.decide(productId, accepted) } }

    /** Astuce cochée ou décochée avant de générer (FR-2715) : décochée, de nouveau sans réponse. */
    suspend fun checkHack(productId: String, checked: Boolean) {
        if (checked) shopping.decide(productId, true) else shopping.undecide(productId)
    }
    /** Carte des courses (FR-2718) : réponse pour ce planning, gardée aussi pour l'appareil. */
    fun decidePlanHack(planId: String, productId: String, accepted: Boolean) { scope.launch { shopping.decide(planId, productId, accepted) } }
    fun setHabits(habits: app.shreddish.core.ShoppingHabits) { scope.launch { prices.setHabits(habits) } }

    /** Astuce du jour masquée jusqu'au lendemain (FR-2716), jour julien. */
    private val tipStore = context.getSharedPreferences("device", Context.MODE_PRIVATE)
    private val _savingTipHiddenDay = MutableStateFlow(tipStore.getLong("savingTipHiddenDay", 0L))
    val savingTipHiddenDay: StateFlow<Long> = _savingTipHiddenDay
    fun hideSavingTip(day: Long) { tipStore.edit().putLong("savingTipHiddenDay", day).apply(); _savingTipHiddenDay.value = day }

    /**
     * Astuces pas encore répondues qui baissent le minimum de `days` jours d'au moins 1 € (FR-2715), avec le minimum
     * actuel ; null sans minimum connu.
     */
    suspend fun hackOffers(days: Int): Pair<Double, List<Pair<app.shreddish.core.BudgetHack, Double>>>? {
        val base = budgetMinimum(days) ?: return null
        val decided = database.shopping().choices().map { it.productId }.toSet()
        val offers = app.shreddish.core.BudgetHack.available().filter { it.id !in decided }.mapNotNull { hack ->
            budgetMinimum(days, extra = setOf(hack.id))?.takeIf { base - it >= 1.0 }?.let { hack to it }
        }
        return base to offers
    }
    fun recordReceipt(planId: String, amount: Double) { scope.launch { shopping.recordReceipt(planId, amount); prices.refresh() } }
    fun resetPriceCalibration() { scope.launch { prices.resetCalibration() } }

    /**
     * Coût minimum estimé de `days` jours pour le profil et le foyer (spec 027, FR-2709), devise locale ; null sans profil
     * ou sans repères de prix. `preferences` : réglages en cours d'édition, sinon ceux enregistrés.
     */
    suspend fun budgetMinimum(
        days: Int, preferences: PreferencesEntity? = null, extra: Set<String> = emptySet(), withCuts: Boolean = true,
        basis: app.shreddish.core.BudgetBasis = app.shreddish.core.BudgetBasis.CHECKOUT,
    ): Double? = kotlinx.coroutines.withContext(Dispatchers.Default) {
        val profile = database.profiles().observe().first() ?: return@withContext null
        val targets = profile.targets(LocalDate.now()) ?: return@withContext null
        val prefs = preferences ?: database.preferences().read() ?: return@withContext null
        val members = database.members().all()
        val settings = prefs.settings(members.flatMap { it.allergies })
        val guide = app.shreddish.core.BudgetGuide.make(
            targets.macros, settings.excludedFoods, app.shreddish.core.AllergyGuard.promptAllergies(settings.allergies), settings.diets,
            // Sans achats malins (FR-2718) : seuil sous lequel un « oui » déjà donné s'applique d'office.
            (shopping.accepted() + extra).filter { withCuts || app.shreddish.core.PriceCatalog.shared.smartBuy(it) == null }.toSet(),
            profile.variety(LocalDate.now()),
        )
        if (guide.floorPerDayEur <= 0) return@withContext null
        guide.minimumEur(days, app.shreddish.data.Household.portions(members) * prices.level.value.factor, basis)
    }

    /** Efface toutes les données locales (FR-211, RGPD) : base, accord IA, correspondances Ciqual, apparence. */
    fun eraseAll() {
        scope.launch {
            kotlinx.coroutines.withContext(Dispatchers.IO) {
                database.clearAllTables(); photosDir.deleteRecursively()
                // Fichiers partagés (export, cartes) gardés en cache.
                java.io.File(context.cacheDir, "shares").deleteRecursively()
            }
            _calibrationMessage.value = null
            // Eau écrite par l'app dans Health Connect : au mieux, sans attendre.
            launch { healthConnect.deleteOwn() }
            hydrationStore.clear(); _hydrationSettings.value = hydrationStore.settings; _otherWater.value = emptyMap()
            reminders.clear(); _notificationSettings.value = reminders.settings; reminders.reschedule()
            prices.clear(); prices.refresh()
            pendingQueue.removeAll(); pending = null; awaitingConsent = null
            // Étapes cochées du batch cooking, demande d'avis, astuce d'économie masquée.
            for (name in listOf("prep_progress", "review")) context.getSharedPreferences(name, Context.MODE_PRIVATE).edit().clear().apply()
            tipStore.edit().remove("savingTipHiddenDay").apply(); _savingTipHiddenDay.value = 0L
            // Pesée dont le recalcul a été remis à plus tard (`WeightEntrySection`).
            context.getSharedPreferences("device", Context.MODE_PRIVATE).edit().remove("weightRecalcDismissed").apply()
            setConsent(false)
            context.getSharedPreferences("food_matches", Context.MODE_PRIVATE).edit().clear().apply()
            setAppearance(app.shreddish.data.DeviceSettings.Appearance.SYSTEM)
            setVariety(null)
            app.shreddish.data.PlanHackStore.clear()
            app.shreddish.data.BudgetNoticeStore.clear()
            app.shreddish.data.ManualStockStore.clear()
            _state.value = AIState()
            // Serveur (spec 032 S-10) : jeton, fin d'accès, preuve envoyée et identifiant d'achat oubliés d'abord ;
            // abonnement en cours renvoyé (nouvelle installation abonnée) ; ancienne installation supprimée au mieux,
            // jamais bloquant hors réseau.
            val oldToken = backend?.forgetInstall()
            context.getSharedPreferences("backend", Context.MODE_PRIVATE).edit().clear().apply()
            // Identifiant de compte Play seulement : l'état d'essai (`trialLaunched-*`, `trialDays-*`) décrit un achat
            // Google toujours en cours ; l'effacer afficherait un essai comme « Abonnement actif ». La preuve d'achat
            // envoyée est dans « backend », déjà vidé.
            context.getSharedPreferences("subscription", Context.MODE_PRIVATE).edit().remove("accountToken").apply()
            launch { subscriptions.refresh() }
            if (oldToken != null) backend?.deleteInstall(oldToken)
        }
    }

    /** Génère et enregistre `dayCount` jours à partir de `startDay` (aujourd'hui au plus tôt). */
    fun generateWeek(
        startDay: LocalDate, dayCount: Int = 7, pantry: List<app.shreddish.core.IngredientDTO> = emptyList(),
        recipes: List<app.shreddish.data.SavedRecipeEntity> = emptyList(),
    ) { scope.launch { generateWeekNow(startDay, dayCount, pantry, recipes) } }

    private suspend fun generateWeekNow(
        startDay: LocalDate, dayCount: Int, pantry: List<app.shreddish.core.IngredientDTO>, recipes: List<app.shreddish.data.SavedRecipeEntity>,
        message: String = context.getString(R.string.preparation_de_ta_semaine),
    ): Outcome {
        val profile = database.profiles().observe().first() ?: return Outcome.DONE
        val today = LocalDate.now()
        val targets = profile.targets(today) ?: return Outcome.DONE
        val preferences = database.preferences().read() ?: newPreferences().also { database.preferences().save(it) }
        // Portions des membres avec profil recalculées ; allergies du foyer entier (mêmes plats pour tous).
        val members = database.members().all().map { it.refreshedPortion(targets.targetKcal, today).also { m -> database.members().save(m) } }
        // Variété : réglage, sinon adaptée au budget (FR-2720).
        val settings = preferences.settings(members.flatMap { it.allergies }).copy(acceptedSmartBuys = shopping.accepted(), variety = profile.variety(today))
        // Astuces (FR-2718) : achats malins déjà acceptés appliqués d'office seulement en budget serré sans eux.
        val minimum = budgetMinimum(dayCount.coerceIn(1, 7), preferences, withCuts = false)
        val hackUses = app.shreddish.core.PlanHacks.atGeneration(
            // Plafond et minimum à l'échelle du foyer (budget saisi par portion × portions, minimum × portions).
            shopping.choices(), minimum != null && app.shreddish.core.PlanHacks.isTight(
                settings.budgetCeiling(dayCount, app.shreddish.data.Household.portions(members)), minimum,
            ),
        )
        val start = maxOf(startDay, today)
        val live = LiveWeek(start, dayCount.coerceIn(1, 7), settings.effectiveMealsPerDay, targets.targetKcal)
        val reader = LiveMeals.Reader()
        var parsedAt = 0
        val queued = PendingAIAction.GenerateWeek(dayKey(start), live.dayCount, pantry, recipes.map { it.name })
        return run(message, live, queued) {
            val ctx = settings.context(
                targets.macros, profile.goal, profile.training?.sessionsPerWeek,
                app.shreddish.core.GenerationSettings.outputLanguage(Locale.getDefault().language), matchCache,
                priceFactor = prices.level.value.factor,
            ).copy(carried = shopping.carriedStock(start, start.plusDays(live.dayCount - 1L), pantry)).withHacks(hackUses)
            val result = PlanGenerator(aiClient(queued.quotaKind)).generateWeek(ctx, live.dayCount, pantry, recipes.map { it.dto }, onText = { text ->
                // Lecture incrémentale, publiée tous les ~400 caractères : des milliers de deltas par semaine.
                if (text.length - parsedAt < 400) return@generateWeek
                parsedAt = text.length
                val meals = reader.read(text)
                _state.update { if (it.liveMeals == meals) it else it.copy(liveMeals = meals) }
            })
            actionPlanId = store.saveWeek(result.plan, start, targets, System.currentTimeMillis(), today, result.pantry, hackUses)
            // Recettes replacées : plus en attente.
            for (recipe in recipes) database.recipes().save(recipe.copy(isQueued = false))
            // Écran « semaine prête » : tous les plats enregistrés, kcal après ajustement des portions.
            _state.update { state ->
                state.copy(liveMeals = result.plan.days.flatMap { day -> PlanStore.sortedMeals(day.meals).map { LiveMeal(day.dayOffset, it.type, it.name, it.kcal, it.time) } })
            }
            result.warnings
        }
    }

    /** Issue d'une action IA : faite, en échec (erreur affichée), ou remise à plus tard (hors ligne, accord manquant, autre action en cours). */
    enum class Outcome { DONE, FAILED, DEFERRED }

    /** Réseau de l'appareil : bandeau hors ligne, reprise des actions en attente. */
    val network = NetworkMonitor(context)

    /** Actions décrites, rejouées au retour du réseau, même après la fermeture de l'app (spec 017, FR-1702). */
    val pendingQueue = PendingAIQueue(object : PendingStorage {
        private val prefs = context.getSharedPreferences("pending_ai", Context.MODE_PRIVATE)
        override fun read(): String? = prefs.getString("requests", null)
        override fun write(value: String?) { prefs.edit().apply { if (value == null) remove("requests") else putString("requests", value) }.apply() }
    })

    /** Action interrompue faute de réseau, non décrite : gardée en mémoire seulement. */
    private var pending: Pair<String, suspend () -> List<ValidationIssue>>? = null

    init {
        // Réseau revenu : recettes manquantes et actions en attente relancées.
        scope.launch {
            var wasOnline = network.isOnline.value
            network.isOnline.collect { online ->
                if (online && !wasOnline) { recipes.fillMissing(); resumePending() }
                wasOnline = online
            }
        }
    }

    /**
     * Lance une action IA : accord vérifié, indicateur, message d'erreur lisible, avertissements résumés.
     * `queued` : description rejouable de l'action, gardée si le réseau manque (sinon : en mémoire seulement).
     */
    private suspend fun run(
        message: String, liveWeek: LiveWeek? = null, queued: PendingAIAction? = null, action: suspend () -> List<ValidationIssue>,
    ): Outcome {
        // Verrou pris avant les attentes qui suivent (droits relus) : deux appuis ne lancent jamais deux actions.
        if (_state.value.isBusy || !starting.compareAndSet(false, true)) return Outcome.DEFERRED
        try {
            if (!consent.isGranted) {
                awaitingConsent = { run(message, liveWeek, queued, action) }
                _state.update { it.copy(needsConsent = true) }
                return Outcome.DEFERRED
            }
            // Droits relus avant de refuser : au lancement, ceux déjà acquis ne sont pas encore chargés.
            if (!hasAIAccess()) {
                subscriptions.refresh()
                backend?.refreshAccess()
            }
            if (!hasAIAccess()) {
                _state.update { it.copy(needsPaywall = true) }
                return Outcome.DEFERRED
            }
            _state.update { AIState(busyMessage = message, liveWeek = liveWeek, undoable = it.undoable) }
        } finally {
            starting.set(false)
        }
        // Semaine : planning connu une fois enregistré (posé par l'action).
        actionPlanId = queued?.targetPlanId
        return try {
            val warnings = action()
            if (liveWeek != null) {
                // FR-1717 : la semaine pleine reste à l'écran un instant.
                _state.update { it.copy(weekReady = true) }
                delay(1700)
            }
            _state.update {
                AIState(
                    warnings = warnings, undoable = it.undoable, warningPlanId = actionPlanId,
                    alertPlanId = alertPlanId(warnings, actionPlanId),
                )
            }
            recipes.fillMissing()
            reschedule()
            Outcome.DONE
        } catch (e: CancellationException) {
            // « Remettre l'ancien repas » gardé quelle que soit l'issue (comme iOS).
            _state.update { AIState(undoable = it.undoable) }
            throw e
        } catch (e: AIError) {
            if ((e == AIError.Offline || e == AIError.Timeout) && !network.isOnline.value) {
                // Hors ligne : rien n'est perdu, l'action repart au retour du réseau (spec 017, FR-1702).
                if (queued != null) pendingQueue.enqueue(PendingAIRequest(queued, message, System.currentTimeMillis()))
                else pending = message to action
                val name = message.replace("…", "")
                _state.update { AIState(offlineAction = name, undoable = it.undoable) }
                Outcome.DEFERRED
            } else if (e == AIError.AccessRequired && backend != null) {
                // Code révoqué ou expiré, abonnement échu (comme iOS), preuve déjà renvoyée une fois : écran d'abonnement.
                backend.forgetAccess()
                _state.update { AIState(needsPaywall = true, undoable = it.undoable) }
                Outcome.DEFERRED
            } else if (e == AIError.Offline) {
                // Réseau en ligne mais serveur injoignable : panne du service, pas une coupure ; rien en file.
                _state.update { AIState(errorMessage = userMessage(AIError.Unavailable(0)), undoable = it.undoable) }
                Outcome.FAILED
            } else {
                // Détail technique dans les journaux seulement ; message fixe à l'écran.
                if (e is AIError.Unexpected) android.util.Log.w(TAG, "Action IA en échec : ${e.detail}")
                _state.update { AIState(errorMessage = userMessage(e), undoable = it.undoable) }
                Outcome.FAILED
            }
        } catch (e: Exception) {
            android.util.Log.w(TAG, "Action IA en échec", e)
            _state.update { AIState(errorMessage = userMessage(AIError.Unexpected(e.toString())), undoable = it.undoable) }
            Outcome.FAILED
        }
    }

    /** Action en train de partir (accord, droits relus) : une seconde action ne part pas pendant ces attentes. */
    private val starting = java.util.concurrent.atomic.AtomicBoolean(false)
    /** Planning de l'action en cours : avertissement et « Réduire le coût » rattachés à lui. */
    private var actionPlanId: String? = null
    private val TAG = "ShreddishAI"

    /** Réseau revenu ou app relancée : actions en attente relancées, dans l'ordre. */
    suspend fun resumePending() {
        if (_state.value.isBusy) return
        pending?.let { (message, action) ->
            pending = null
            run(message, action = action)
        }
        // Retirée seulement une fois exécutée (ou abandonnée) : survit à une fermeture en cours de route ;
        // remise à plus tard (hors ligne, accord) : file gardée telle quelle.
        for (request in pendingQueue.pruned(System.currentTimeMillis())) {
            if (!network.isOnline.value) return
            if (replay(request) == Outcome.DEFERRED) return
            pendingQueue.remove(request)
        }
    }

    /** Relance d'une action en attente : cible retrouvée par identifiant ; abandonnée si disparue ou passée. */
    private suspend fun replay(request: PendingAIRequest): Outcome {
        val today = LocalDate.now()
        return when (val action = request.action) {
            is PendingAIAction.GenerateWeek -> {
                // Fin d'origine gardée : reprise jeudi d'un « mercredi → dimanche », jeudi → dimanche, jamais le lundi
                // suivant (déjà planifié peut-être).
                val (start, dayCount) = PendingAIAction.replayPeriod(app.shreddish.data.dayOf(action.startDayKey), action.dayCount, today)
                    ?: return Outcome.DONE
                if (store.active().any { it.plan.startDay == start }) return Outcome.DONE
                val recipes = database.recipes().all().filter { it.name in action.recipeNames }
                generateWeekNow(start, dayCount, action.pantry, recipes, request.message)
            }
            is PendingAIAction.RegenerateDay -> {
                val (plan, day) = findDay(action.planId, action.dayKey) ?: return Outcome.DONE
                if (day.day.day.isBefore(today)) return Outcome.DONE
                regenerateDayNow(plan, day, action.pantry, request.message)
            }
            is PendingAIAction.ReplaceMeal -> {
                val (plan, day) = findDay(action.planId, action.dayKey) ?: return Outcome.DONE
                val meal = day.meals.firstOrNull { it.order == action.order && it.name == action.name }
                if (day.day.day.isBefore(today) || meal == null) return Outcome.DONE
                replaceMealNow(plan, day, meal, request.message, trackUndo = false, action.cravings.mapNotNull(app.shreddish.core.Craving::of))
            }
            is PendingAIAction.ReduceCost -> {
                val plan = store.active().firstOrNull { it.plan.id == action.planId }
                if (plan == null || plan.endDay.isBefore(today)) return Outcome.DONE
                reduceCostNow(plan, request.message)
            }
        }
    }

    private suspend fun findDay(planId: String, dayKey: Int): Pair<app.shreddish.data.PlanWithDays, app.shreddish.data.DayWithMeals>? {
        val plan = store.active().firstOrNull { it.plan.id == planId } ?: return null
        return plan.days.firstOrNull { it.day.dayKey == dayKey }?.let { plan to it }
    }

    private fun dayKey(day: LocalDate) = day.year * 10_000 + day.monthValue * 100 + day.dayOfMonth

    /** Message pour l'utilisateur, dans la langue de l'appareil (`AIError.userMessage`). */
    fun userMessage(error: AIError): String = when (error) {
        // Aucune clé à saisir côté utilisateur : un problème de configuration se présente comme une indisponibilité.
        AIError.MissingKey, AIError.InvalidKey -> context.getString(R.string.service_ia_momentanement_indisponible_reessaie_dans_un)
        AIError.RateLimited -> context.getString(R.string.trop_de_demandes_en_ce_moment_reessaie)
        AIError.Offline -> context.getString(R.string.pas_de_connexion_internet_ton_planning_actuel)
        AIError.Timeout -> context.getString(R.string.le_service_ia_met_trop_de_temps)
        // Statut technique jamais affiché.
        is AIError.Server -> context.getString(R.string.service_ia_momentanement_indisponible_reessaie_dans_un)
        AIError.Incomplete -> context.getString(R.string.reponse_incomplete_de_l_ia_reessaie)
        is AIError.InvalidOutput -> context.getString(R.string.l_ia_a_renvoye_une_reponse_inutilisable)
        is AIError.Infeasible -> context.getString(R.string.contraintes_impossibles_a_respecter, error.reason)
        AIError.Cancelled -> context.getString(R.string.generation_annulee)
        // Détail technique (statut, réponse illisible, message brut) gardé pour les journaux, jamais affiché.
        is AIError.Unexpected -> context.getString(R.string.une_erreur_est_survenue_reessaie)
        AIError.AccessRequired -> context.getString(R.string.acces_a_l_ia_requis_active_un)
        // Heure de remise à zéro du quota (FR-3110), à l'heure de l'appareil.
        is AIError.QuotaExceeded -> error.resetsAt?.let(app.shreddish.core.BackendProtocol::instant)?.let { reset ->
            val time = reset.atZone(java.time.ZoneId.systemDefault()).toLocalTime()
                .format(java.time.format.DateTimeFormatter.ofLocalizedTime(java.time.format.FormatStyle.SHORT).withLocale(Locale.getDefault()))
            context.getString(R.string.limite_du_jour_atteinte_reessaie_a_partir, time)
        } ?: context.getString(R.string.limite_du_jour_atteinte_pour_cette_action)
        is AIError.Unavailable -> context.getString(R.string.service_ia_momentanement_indisponible_reessaie_dans_un)
    }

    /** Avertissements résumés en une phrase (`AppModel.describe` iOS). */
    /** Bannière d'avertissement de `state`, écrite dans la langue de `context` au moment de l'affichage. */
    fun warningMessage(state: AIState, context: Context = this.context): String? =
        state.offlineAction?.let { context.getString(R.string.hors_ligne_reprendra_au_retour_du_reseau, it) } ?: describe(state.warnings, context)

    /**
     * Budget à part (2026-12-15) : le bandeau du planning le montre d'après les courses du foyer (alerte au-dessus du
     * plafond, information sous le plafond), les montants de ces avertissements étant ceux d'une portion.
     */
    fun describe(warnings: List<ValidationIssue>, context: Context = this.context): String? {
        var offTarget = 0
        var unverified = 0
        var allergyFlagged = 0
        for (warning in warnings) when (warning) {
            is ValidationIssue.DayOffTarget -> offTarget += 1
            is ValidationIssue.UnverifiedMeals -> unverified += warning.count
            is ValidationIssue.AllergyFlagged -> allergyFlagged += warning.count
            // Budget (bandeau du planning) et plafond de la part restante (repas, jour) : pas ici.
            else -> Unit
        }
        val parts = buildList {
            if (allergyFlagged > 0) add(context.resources.getQuantityString(R.plurals.repas_a_verifier_allergene_possible, allergyFlagged, allergyFlagged))
            if (offTarget > 0) add(context.resources.getQuantityString(R.plurals.jours_a_plus_de_10_de_ta, offTarget, offTarget))
            if (unverified > 0) add(context.resources.getQuantityString(R.plurals.repas_aux_macros_estimees_par_l_ia, unverified, unverified))
            if (ValidationIssue.BatchCookingSkipped in warnings) add(context.getString(R.string.pas_de_batch_cooking_cette_semaine_planning))
        }
        if (parts.isEmpty()) return null
        // Phrase : majuscule en tête, accord selon le nombre de points signalés (comme iOS).
        val sentence = parts.joinToString(" · ").replaceFirstChar { it.titlecase(java.util.Locale.getDefault()) }
        return context.getString(if (parts.size == 1) R.string.signale_dans_le_planning else R.string.signales_dans_le_planning, sentence)
    }

    companion object {
        /**
         * Planning à afficher à la fin d'une action : le sien dès qu'une alerte le concerne (courses au-dessus du plafond,
         * allergène, jour hors cible…), sinon null et la semaine affichée ne bouge pas (2026-12-08). Courses sous le
         * plafond (ou au-delà par le seul stock) : information, pas une alerte (2026-12-15).
         */
        fun alertPlanId(warnings: List<ValidationIssue>, planId: String?): String? = planId.takeIf { warnings.any(::isShownAlert) }

        private fun isShownAlert(warning: ValidationIssue) = when (warning) {
            is ValidationIssue.DayOffTarget, is ValidationIssue.WeekOverBudget,
            is ValidationIssue.OverCostLimit, ValidationIssue.BatchCookingSkipped -> true
            is ValidationIssue.UnverifiedMeals -> warning.count > 0
            is ValidationIssue.AllergyFlagged -> warning.count > 0
            else -> false
        }
    }

    /**
     * Contexte de génération pour un planning existant : ses cibles, budget d'une portion ; seconde valeur : budget du
     * foyer pour les jours du planning ramené à une portion en euros France (÷ portions × facteur de prix).
     */
    private suspend fun planContext(plan: app.shreddish.data.PlanWithDays): Pair<app.shreddish.core.GenerationContext, Double>? {
        val profile = database.profiles().observe().first() ?: return null
        val today = LocalDate.now()
        val targets = plan.plan.targets ?: profile.targets(today) ?: return null
        val members = database.members().all()
        val settings = (database.preferences().read() ?: PreferencesEntity()).settings(members.flatMap { it.allergies })
            .copy(acceptedSmartBuys = shopping.accepted(), variety = profile.variety(today))
        val portions = app.shreddish.data.Household.portions(members)
        val share = portions * prices.level.value.factor
        val ctx = settings.context(
            targets.macros, profile.goal, profile.training?.sessionsPerWeek,
            app.shreddish.core.GenerationSettings.outputLanguage(Locale.getDefault().language), matchCache,
            priceFactor = prices.level.value.factor,
        ).copy(pantry = plan.plan.pantry, carried = shopping.carriedStock(plan.plan)).withHacks(app.shreddish.data.PlanHackStore.uses(plan.plan.id))
        return ctx to settings.budget(plan.days.size, portions) / share
    }

    /** Astuces d'un planning dans le contexte : repères de l'IA, réécriture des recettes, ticket (FR-2718). */
    private suspend fun app.shreddish.core.GenerationContext.withHacks(uses: Map<String, app.shreddish.core.PlanHacks.Use>) = copy(
        hacks = app.shreddish.core.PlanHacks.applied(uses), shoppingAccepted = app.shreddish.core.PlanHacks.accepted(uses),
        preferences = preferences.copy(acceptedSmartBuys = app.shreddish.core.PlanHacks.guideAccepted(shopping.choices(), uses).sorted()),
    )

    /** Remplace un repas par une alternative proche en kcal (US3) ; l'ancien peut être remis. */
    /** [opened] : remplacement demandé depuis la fiche du repas, reçoit le nouveau repas pour ouvrir sa fiche (comme iOS). */
    fun replaceMeal(mealId: Long, cravings: List<app.shreddish.core.Craving> = emptyList(), opened: ((Long) -> Unit)? = null) {
        scope.launch {
            val plan = store.active().firstOrNull { p -> p.days.any { d -> d.meals.any { it.id == mealId } } } ?: return@launch
            val day = plan.days.first { d -> d.meals.any { it.id == mealId } }
            replaceMealNow(plan, day, day.meals.first { it.id == mealId }, context.getString(R.string.recherche_d_une_alternative), trackUndo = true, cravings, opened)
        }
    }

    private suspend fun replaceMealNow(
        plan: app.shreddish.data.PlanWithDays, day: app.shreddish.data.DayWithMeals, meal: app.shreddish.data.MealEntity, message: String, trackUndo: Boolean,
        cravings: List<app.shreddish.core.Craving> = emptyList(), opened: ((Long) -> Unit)? = null,
    ): Outcome {
        var replaced: ReplacedMeal? = null
        val queued = PendingAIAction.ReplaceMeal(plan.plan.id, day.day.dayKey, meal.order, meal.name, cravings.map { it.raw })
        val outcome = run(message, queued = queued) {
            val (warnings, previous) = replaceOne(plan, day, meal, queued.quotaKind, cravings)
            replaced = previous
            warnings
        }
        if (trackUndo) replaced?.let { r -> _state.update { it.copy(undoable = r) } }
        replaced?.let { opened?.invoke(it.replacementId) }
        return outcome
    }

    /** Un repas remplacé (appel à l'IA, enregistrement) ; renvoie les avertissements et le repas d'avant. */
    private suspend fun replaceOne(
        plan: app.shreddish.data.PlanWithDays, day: app.shreddish.data.DayWithMeals, meal: app.shreddish.data.MealEntity,
        quotaKind: QuotaKind, cravings: List<app.shreddish.core.Craving> = emptyList(),
    ): Pair<List<ValidationIssue>, ReplacedMeal?> {
        val (ctx, periodBudget) = planContext(plan) ?: return emptyList<ValidationIssue>() to null
        val result = PlanGenerator(aiClient(quotaKind)).replaceMeal(
            ctx, plan.days.map { it.dto }, day.day.offset, day.meals.indexOf(meal), plan.plan.prepSessions.map { it.index }.toSet(),
            periodBudget, cravings,
        )
        val newId = store.replaceMeal(meal.id, result.meal) ?: return result.warnings to null
        return result.warnings to ReplacedMeal(day.day.id, newId, meal.dto, meal.statusRaw, meal.eatenFraction, meal.statusChangedAtMillis)
    }

    /**
     * Envies et recettes sauvegardées proposées à la place d'un repas (« Une envie particulière ? »). Recettes : ni allergie du foyer, ni régime
     * enfreint, ni aliment banni ; même moment de la journée d'abord.
     */
    suspend fun replaceOptions(mealId: Long): app.shreddish.ui.meal.ReplaceOptions {
        val settings = (database.preferences().read() ?: PreferencesEntity()).settings(database.members().all().flatMap { it.allergies })
        val cravings = app.shreddish.core.Craving.entries.filter { it.allowed(settings.diets, settings.excludedFoods) }
        return app.shreddish.ui.meal.ReplaceOptions(cravings, recipeChoices(mealId))
    }

    private suspend fun recipeChoices(mealId: Long): List<app.shreddish.data.SavedRecipeEntity> {
        val type = database.plans().meal(mealId)?.dto?.type
        val settings = (database.preferences().read() ?: PreferencesEntity()).settings(database.members().all().flatMap { it.allergies })
        val allowed = database.recipes().all().sortedByDescending { it.savedAtMillis }.filter {
            val dto = it.dto
            app.shreddish.core.AllergyGuard.conflict(dto, settings.allergies) == null && app.shreddish.core.Diets.violation(dto, settings.diets) == null &&
                app.shreddish.core.AIOutputValidator.excludedFood(dto, settings.excludedFoods) == null
        }
        return allowed.filter { it.type == type } + allowed.filter { it.type != type }
    }

    /** Recette sauvegardée à la place d'un repas (« Une envie particulière ? »), sans IA ; annulable comme un remplacement. */
    fun placeRecipe(mealId: Long, recipeId: String, opened: ((Long) -> Unit)? = null) {
        if (_state.value.isBusy) return
        scope.launch {
            val plan = store.active().firstOrNull { p -> p.days.any { d -> d.meals.any { it.id == mealId } } } ?: return@launch
            val day = plan.days.first { d -> d.meals.any { it.id == mealId } }
            val meal = day.meals.first { it.id == mealId }
            val recipe = database.recipes().all().firstOrNull { it.id == recipeId } ?: return@launch
            val (ctx, periodBudget) = planContext(plan) ?: return@launch
            try {
                // Sans appel à l'IA : aucun ticket consommé.
                val result = PlanGenerator { _, _, _, _ -> throw AIError.MissingKey }.placeRecipe(
                    ctx, plan.days.map { it.dto }, day.day.offset, day.meals.indexOf(meal), recipe.dto, periodBudget,
                )
                val newId = store.replaceMeal(meal.id, result.meal) ?: return@launch
                val replaced = ReplacedMeal(day.day.id, newId, meal.dto, meal.statusRaw, meal.eatenFraction, meal.statusChangedAtMillis)
                _state.update { AIState(warnings = result.warnings, undoable = replaced) }
                opened?.invoke(newId)
                // Étapes à réécrire si les quantités ont trop changé (au retour du réseau sinon).
                recipes.fillMissing()
            } catch (e: AIError) {
                _state.update { it.copy(errorMessage = userMessage(e)) }
            }
        }
    }

    /**
     * « Gérer mon stock » (spec 027, FR-2725) : stock au début du planning (`planId`, sinon semaine qui commence
     * aujourd'hui), et articles ajoutés qui ne tiennent pas jusqu'à sa fin.
     */
    suspend fun stock(planId: String?): app.shreddish.ui.shopping.StockState {
        val today = LocalDate.now()
        val plan = planId?.let { id -> store.active().firstOrNull { it.plan.id == id } }
        val end = plan?.endDay ?: today.plusDays(6)
        val incoming = plan?.let { shopping.stockEntries(it.plan) } ?: shopping.stockEntries(today, end, emptyList())
        // Stock montré : entrant moins ce qu'ont pris les repas mangés du planning (FR-2728).
        val entries = plan?.let { shopping.shownStock(incoming, it) } ?: incoming
        val items = app.shreddish.data.ManualStockStore.items()
        // Articles du stock entrant, épuisés par les repas mangés compris : jamais « trop courts ».
        val shown = incoming.mapNotNull { it.manualId }.toSet()
        // Articles ajoutés encore là et bons au début de la période (repas d'avant déduits), mais pas jusqu'à sa fin :
        // ni ceux déjà mangés, ni ceux qui tiennent (montrés plus haut).
        val start = maxOf(today, plan?.plan?.startDay ?: today)
        val atStart = plan?.let { shopping.stockEntries(it.plan, goodOn = start) } ?: shopping.stockEntries(today, end, emptyList(), goodOn = start)
        val short = atStart.filter { it.manualId != null && it.manualId !in shown }
        return app.shreddish.ui.shopping.StockState(entries, short, items.associateBy { it.id }, today)
    }

    /** Article ajouté supprimé, ou reste calculé déclaré épuisé aujourd'hui ; courses non validées recalculées. */
    fun removeStock(entry: app.shreddish.core.StockEntry) {
        scope.launch {
            val manual = entry.manualId
            if (manual != null) app.shreddish.data.ManualStockStore.save(app.shreddish.data.ManualStockStore.items().filter { it.id != manual })
            else app.shreddish.core.ShoppingListBuilder.lineKey(entry.ingredient)?.let { app.shreddish.data.ManualStockStore.remove(it, LocalDate.now().toEpochDay().toInt()) }
            rebuildActiveShopping()
        }
    }

    /**
     * Article ajouté ou corrigé (`replacing`) depuis la page du stock du planning `planId` : un reste calculé corrigé devient
     * un article ajouté. Correction : entre au début du planning montré, sans repasser par les repas d'avant (FR-2725).
     */
    fun saveStock(productId: String, quantity: Double, estimated: Boolean, frozen: Boolean, replacing: app.shreddish.core.StockEntry?, planId: String? = null) {
        scope.launch {
            val today = LocalDate.now().toEpochDay().toInt()
            val planStart = planId?.let { id -> store.active().firstOrNull { it.plan.id == id } }?.plan?.startDay?.toEpochDay()?.toInt()
            val day = app.shreddish.core.ManualStock.entryDay(today, planStart, correcting = replacing != null)
            val items = app.shreddish.data.ManualStockStore.items().toMutableList()
            val previous = replacing?.manualId?.let { id -> items.firstOrNull { it.id == id } }
            if (previous != null) items.remove(previous)
            else replacing?.let { app.shreddish.core.ShoppingListBuilder.lineKey(it.ingredient) }?.let { app.shreddish.data.ManualStockStore.remove(it, today) }
            items += app.shreddish.core.ManualStockItem(java.util.UUID.randomUUID().toString(), productId, quantity, day, estimated, frozen)
            app.shreddish.data.ManualStockStore.save(items)
            rebuildActiveShopping()
        }
    }

    private suspend fun rebuildActiveShopping() {
        for (plan in store.active()) shopping.rebuild(plan.plan.id)
    }

    /** Remet le repas d'avant le dernier remplacement, recette et statut compris. */
    fun undoReplacement() {
        val replaced = _state.value.undoable ?: return
        _state.update { it.copy(undoable = null) }
        scope.launch {
            val id = store.replaceMeal(replaced.replacementId, replaced.previous) ?: return@launch
            val restored = database.plans().meal(id) ?: return@launch
            database.plans().update(restored.copy(statusRaw = replaced.statusRaw, eatenFraction = replaced.eatenFraction, statusChangedAtMillis = replaced.statusChangedAtMillis))
        }
    }

    fun dismissUndo() = _state.update { it.copy(undoable = null) }

    /** Régénère un jour ; les autres restent intacts (US3). `pantry` : ingrédients à écouler pour ce jour. */
    fun regenerateDay(dayId: Long, pantry: List<app.shreddish.core.IngredientDTO> = emptyList()) {
        scope.launch {
            val plan = store.active().firstOrNull { p -> p.days.any { it.day.id == dayId } } ?: return@launch
            regenerateDayNow(plan, plan.days.first { it.day.id == dayId }, pantry, context.getString(R.string.nouvelle_journee_en_preparation))
        }
    }

    private suspend fun regenerateDayNow(
        plan: app.shreddish.data.PlanWithDays, day: app.shreddish.data.DayWithMeals, pantry: List<app.shreddish.core.IngredientDTO>, message: String,
    ): Outcome {
        val queued = PendingAIAction.RegenerateDay(plan.plan.id, day.day.dayKey, pantry)
        return run(message, queued = queued) {
            val (ctx, periodBudget) = planContext(plan) ?: return@run emptyList()
            val result = PlanGenerator(aiClient(queued.quotaKind)).regenerateDay(
                ctx, plan.days.map { it.dto }, day.day.offset, plan.plan.prepSessions.map { it.index }.toSet(),
                periodBudget, pantry,
            )
            store.replaceDay(day.day.id, result.day)
            result.warnings
        }
    }

    /**
     * Remplace un à un les repas qui contiennent un aliment banni, en une seule action (comme `MealReplacement.runAll`
     * iOS) : « Remplacement du repas i sur N… », arrêt à la première erreur, accord demandé une fois.
     */
    fun replaceAll(mealIds: List<Long>) {
        if (mealIds.isEmpty()) return
        val total = mealIds.size
        scope.launch {
            run(context.resources.getQuantityString(R.plurals.remplacement_de_repas, total, total)) {
                val warnings = mutableListOf<ValidationIssue>()
                mealIds.forEachIndexed { index, id ->
                    // Relu à chaque tour : repas supprimé ou déjà remplacé entre-temps, passé.
                    val plan = store.active().firstOrNull { p -> p.days.any { d -> d.meals.any { it.id == id } } } ?: return@forEachIndexed
                    val day = plan.days.first { d -> d.meals.any { it.id == id } }
                    _state.update { it.copy(busyMessage = context.getString(R.string.remplacement_du_repas_sur, index + 1, total)) }
                    warnings += replaceOne(plan, day, day.meals.first { it.id == id }, QuotaKind.MEAL).first
                }
                warnings
            }
        }
    }

    /**
     * Courses au-dessus du plafond (spec 027) : repas à venir les plus chers remplacés par moins cher, sur proposition
     * (« Réduire le coût »). Repas mangés, sautés, recettes sauvegardées et repas de session gardés.
     */
    fun reduceCost(planId: String) {
        scope.launch {
            val plan = store.active().firstOrNull { it.plan.id == planId } ?: return@launch
            reduceCostNow(plan, context.getString(R.string.courses_allegees_en_preparation))
        }
    }

    private suspend fun reduceCostNow(plan: app.shreddish.data.PlanWithDays, message: String): Outcome {
        val queued = PendingAIAction.ReduceCost(plan.plan.id)
        return run(message, queued = queued) {
            val (ctx, periodBudget) = planContext(plan) ?: return@run emptyList()
            // Jours passés et repas cochés gardés (BudgetReduction.isReplaceable).
            val today = LocalDate.now()
            val locked = plan.days.flatMap { day ->
                day.meals.withIndex().filter { !app.shreddish.core.BudgetReduction.isReplaceable(it.value.status, day.day.day, today) }
                    .map { "${day.day.offset}-${it.index}" }
            }.toSet()
            val before = plan.days.map { it.dto }
            // Ticket pris avant le premier appel : les appels de la réduction ne lèvent pas leurs erreurs.
            val result = PlanGenerator(aiClient(queued.quotaKind)).reduceCost(ctx, before, locked, periodBudget)
            // Relu après les appels : repas coché, modifié ou jour passé entre-temps, gardé tel quel.
            val fresh = store.active().firstOrNull { it.plan.id == plan.plan.id }?.days?.flatMap { it.meals }?.associateBy { it.id } ?: emptyMap()
            for ((day, change) in plan.days.zip(before.zip(result.days))) {
                val (old, new) = change
                if (old == new) continue
                day.meals.forEachIndexed { index, meal ->
                    if (index >= new.meals.size || old.meals[index] == new.meals[index]) return@forEachIndexed
                    val current = fresh[meal.id] ?: return@forEachIndexed
                    if (current.name != old.meals[index].name ||
                        !app.shreddish.core.BudgetReduction.isReplaceable(current.status, day.day.day, LocalDate.now())) return@forEachIndexed
                    store.replaceMeal(meal.id, new.meals[index])
                }
            }
            result.warnings
        }
    }

    /** Export RGPD (FR-1714) : fichier JSON dans le cache de l'app, proposé aux apps de partage. */
    fun exportData(launch: (android.content.Intent) -> Unit) {
        scope.launch {
            val json = app.shreddish.data.DataExport.json(database, prices.level.value)
            val file = kotlinx.coroutines.withContext(Dispatchers.IO) {
                java.io.File(java.io.File(context.cacheDir, "shares").apply { mkdirs() }, "shreddish-export.json").apply { writeText(json) }
            }
            val uri = androidx.core.content.FileProvider.getUriForFile(context, context.packageName + ".files", file)
            val send = android.content.Intent(android.content.Intent.ACTION_SEND).setType("application/json")
                .putExtra(android.content.Intent.EXTRA_STREAM, uri).addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
            launch(android.content.Intent.createChooser(send, context.getString(R.string.partager_l_export)))
        }
    }

    /** Repas à venir qui contiennent un aliment banni. */
    suspend fun bannedMeals(): List<app.shreddish.data.MealEntity> =
        store.upcomingMeals(database.preferences().read()?.excludedFoods ?: emptyList(), LocalDate.now())

    /** Repas à venir qui contiennent cet aliment. */
    suspend fun upcomingMeals(food: String): Int = store.upcomingMeals(listOf(food), LocalDate.now()).size

    /** Ticket d'un planning (tous les repas, mangés compris) face au budget du foyer. */
    suspend fun weekBudget(plan: app.shreddish.data.PlanWithDays): app.shreddish.ui.week.WeekBudget? {
        val preferences = database.preferences().read() ?: return null
        return app.shreddish.ui.week.WeekBudget(shopping.fullSummary(plan), preferences, app.shreddish.data.Household.portions(database.members().all()))
    }

    /**
     * Bandeau du budget, tant que les courses ne sont pas validées (planning en cours ou à venir), vu à chaque ouverture
     * (spec 027) : au-dessus du plafond, alerte avec « Réduire le coût » ; au-dessus du budget mais sous le plafond (ou
     * au-delà par le seul stock), information neutre (2026-12-15). Montants du foyer, comme la carte des courses.
     * Effaçable, par planning, jusqu'au changement de position (`budgetNotice` iOS).
     */
    suspend fun budgetNoticeText(plan: app.shreddish.data.PlanWithDays): app.shreddish.ui.week.BudgetNoticeText? {
        if (plan.endDay.isBefore(LocalDate.now())) return null
        val preferences = database.preferences().read() ?: return null
        if (shopping.isValidated(plan.plan.id)) return null
        val summary = shopping.fullSummary(plan)
        val level = prices.level.value
        val settings = preferences.settings()
        val portions = app.shreddish.data.Household.portions(database.members().all())
        val budget = settings.budget(plan.days.size, portions)
        val ceiling = settings.budgetCeiling(plan.days.size, portions)
        val standing = app.shreddish.core.BudgetStanding.of(level.local(summary.checkoutEur), level.local(summary.weekCostEur), budget, ceiling)
        if (!app.shreddish.data.BudgetNoticeStore.notice.isShown(standing, plan.plan.id)) return null
        val cost = Format.cost(summary.checkoutEur)
        val text = when (standing) {
            app.shreddish.core.BudgetStanding.IN_BUDGET -> return null
            app.shreddish.core.BudgetStanding.OVER_BUDGET ->
                context.getString(R.string.courses_estimees_a_un_peu_au_dessus, cost, Format.money(budget), Format.money(ceiling))
            app.shreddish.core.BudgetStanding.STOCK_OVER_CEILING ->
                context.getString(R.string.courses_estimees_a_dont_de_reserve_pour, cost, Format.cost(summary.keptEur), Format.money(ceiling))
            app.shreddish.core.BudgetStanding.OVER_CEILING ->
                context.getString(R.string.courses_estimees_a_au_dessus_du_plafond, cost, Format.money(ceiling))
        }
        return app.shreddish.ui.week.BudgetNoticeText(standing, text)
    }

    /** Bannit un aliment ; renvoie les repas à venir qui le contiennent. */
    suspend fun ban(food: String): List<app.shreddish.data.MealEntity> {
        val preferences = database.preferences().read() ?: PreferencesEntity()
        val name = food.trim()
        val key = app.shreddish.core.TextNormalizer.singular(name)
        if (key.isNotEmpty() && preferences.excludedFoods.none { app.shreddish.core.TextNormalizer.singular(it) == key }) {
            database.preferences().save(preferences.withList(PreferencesEntity.ListField.EXCLUDED, preferences.excludedFoods + name))
        }
        return store.upcomingMeals(listOf(name), LocalDate.now())
    }

    /** Résolveur Ciqual de l'appareil (éditeur de repas). */
    fun resolver(preferences: PreferencesEntity) = app.shreddish.core.NutritionResolver(cache = matchCache, supplements = preferences.settings().supplements)

    fun setStatus(mealId: Long, status: app.shreddish.core.MealStatus, fraction: Double?) {
        scope.launch {
            store.setStatus(mealId, status, fraction)
            store.planOfMeal(mealId)?.let(::scheduleLoggingRebuild)
            if (status == app.shreddish.core.MealStatus.EATEN) askForReviewIfDeserved()
        }
    }

    /** Repas restants d'un jour passé marqués sautés ; renvoie leurs identifiants (annulation). */
    suspend fun skipRemaining(dayId: Long): List<Long> {
        val ids = store.skipRemaining(dayId)
        store.planOfDay(dayId)?.let(::scheduleLoggingRebuild)
        return ids
    }

    /** Repas sautés d'un coup remis à prévu (annulation). */
    fun restorePlanned(ids: List<Long>) {
        scope.launch {
            for (id in ids) store.setStatus(id, app.shreddish.core.MealStatus.PLANNED, null)
            ids.firstOrNull()?.let { store.planOfMeal(it) }?.let(::scheduleLoggingRebuild)
        }
    }

    private var loggingRebuild: kotlinx.coroutines.Job? = null

    /**
     * Statut d'un repas changé : courses du planning suivant recalculées (son stock entrant dépend des repas sautés,
     * FR-2725, `PlanStore.loggingChanged` iOS), une fois pour une série de coches.
     */
    private fun scheduleLoggingRebuild(plan: app.shreddish.data.PlanEntity) {
        loggingRebuild?.cancel()
        loggingRebuild = scope.launch { delay(600); shopping.rebuildFollowing(plan) }
    }

    /** Demande de note Google Play, une fois l'app utilisée plusieurs jours (`ReviewPrompt`). */
    val reviewRequests = kotlinx.coroutines.flow.MutableSharedFlow<Unit>(extraBufferCapacity = 1)

    private suspend fun askForReviewIfDeserved() {
        if (stub) return
        val prefs = context.getSharedPreferences("review", Context.MODE_PRIVATE)
        val last = prefs.getLong("lastAskedAt", 0L).takeIf { it > 0 }
        val now = System.currentTimeMillis()
        if (!app.shreddish.core.ReviewPrompt.shouldAsk(database.plans().trackedDays(), last, now)) return
        prefs.edit().putLong("lastAskedAt", now).apply()
        reviewRequests.tryEmit(Unit)
    }

    /** Jour où noter un écart aujourd'hui : celui du planning, sinon le jour libre. */
    fun todayId(today: LocalDate): Long = PlanStore.journalDays(tabData.allPlans.value.orEmpty(), today)
        .firstOrNull { it.first.day.dayKey == today.key }?.first?.day?.id ?: app.shreddish.data.FreeExtraEntity.freeDayId(today.key)

    fun addExtra(dayId: Long, name: String, quantity: String?, macros: app.shreddish.core.MacroTotals) {
        scope.launch {
            database.journal().log(app.shreddish.data.ExtraEntity(dayId = dayId, name = name, quantityLabel = quantity, kcal = macros.kcal, proteinG = macros.proteinG,
                carbsG = macros.carbsG, fatG = macros.fatG, loggedAtMillis = System.currentTimeMillis()))
        }
    }

    fun deleteExtra(id: Long) { scope.launch { database.journal().remove(id) } }

    fun saveRecipe(recipe: app.shreddish.data.SavedRecipeEntity) { scope.launch { database.recipes().save(recipe) } }
    fun deleteRecipe(id: String) { scope.launch { database.recipes().delete(id) } }

    val calibration = Calibration(context, database)
    /** Rappels locaux (spec 016). */
    val reminders = app.shreddish.notifications.Reminders(context, database)
    private val _notificationSettings = MutableStateFlow(reminders.settings)
    val notificationSettings: StateFlow<app.shreddish.notifications.NotificationSettings> = _notificationSettings

    fun saveNotificationSettings(settings: app.shreddish.notifications.NotificationSettings) {
        reminders.settings = settings
        _notificationSettings.value = settings
        reschedule()
    }

    /** Écran à ouvrir (toucher d'un rappel) : nature, jour, rang du repas. */
    data class DeepLink(val kind: String, val dayKey: Int, val order: Int)
    val deepLink = MutableStateFlow<DeepLink?>(null)

    /** Premier lancement : cible en train d'être montrée, avant l'app. */
    val revealingTarget = MutableStateFlow(false)

    /** Rappels recalculés : plannings, coches et pesées à jour. */
    fun reschedule() { scope.launch { runCatching { reminders.reschedule() } } }

    // MARK: Hydratation (spec 034), désactivée par défaut.

    private val hydrationStore = app.shreddish.data.HydrationStore(context)
    val healthConnect = app.shreddish.health.HealthConnectWater(context)
    private val _hydrationSettings = MutableStateFlow(hydrationStore.settings)
    val hydrationSettings: StateFlow<app.shreddish.core.HydrationSettings> = _hydrationSettings
    /** Eau des autres sources Health Connect par jour (AAAAMMJJ → ml), lue à l'ouverture et après chaque saisie. */
    private val _otherWater = MutableStateFlow(if (hydrationStore.settings.healthConnect) hydrationStore.otherWater else emptyMap())
    val otherWater: StateFlow<Map<Int, Int>> = _otherWater
    private val _hydrationGoal = MutableStateFlow(0)
    /** Objectif du jour (FR-3402), objectif automatique (réglages). */
    val hydrationGoal: StateFlow<Int> = _hydrationGoal
    private val _automaticHydrationGoal = MutableStateFlow(0)
    val automaticHydrationGoal: StateFlow<Int> = _automaticHydrationGoal

    fun saveHydrationSettings(settings: app.shreddish.core.HydrationSettings) {
        val turnedOff = !settings.enabled && _hydrationSettings.value.enabled
        hydrationStore.settings = settings
        if (turnedOff) hydrationStore.snoozedUntilMillis = 0
        if (!settings.healthConnect) { hydrationStore.otherWater = emptyMap(); _otherWater.value = emptyMap() }
        _hydrationSettings.value = settings
        scope.launch { refreshHydration(); runCatching { reminders.reschedule() } }
    }

    /** Objectif recalculé, Health Connect relu (eau d'une gourde connectée), saisies de la semaine écrites. */
    suspend fun refreshHydration() {
        val settings = _hydrationSettings.value
        _hydrationGoal.value = app.shreddish.data.HydrationStore.goalMl(database, settings)
        _automaticHydrationGoal.value = app.shreddish.data.HydrationStore.goalMl(database, settings, manual = false)
        if (settings.enabled && settings.healthConnect) {
            val today = LocalDate.now()
            healthConnect.write(database.water().between(today.minusDays(6).key, today.key))
            healthConnect.otherWater(today)?.let { hydrationStore.otherWater = it; _otherWater.value = it }
        }
    }

    /** Eau bue (carte du jour, « J'ai bu ») : enregistrée, écrite dans Health Connect, rappels recalculés. null : un verre. */
    suspend fun addWater(ml: Int?) {
        app.shreddish.data.HydrationStore.addWater(context, database, ml) ?: return
        runCatching { reminders.reschedule() }
    }

    fun addWaterAsync(ml: Int?) { scope.launch { addWater(ml) } }

    /** Dernière saisie du jour retirée, de Health Connect aussi. */
    fun undoWater() {
        scope.launch {
            val today = LocalDate.now().key
            val last = database.water().between(today, today).maxByOrNull { it.drankAtMillis } ?: return@launch
            database.water().delete(last.id)
            if (hydrationStore.settings.healthConnect) healthConnect.delete(last.clientRecordId)
            runCatching { reminders.reschedule() }
        }
    }

    /** « Plus tard » : 30 min sans rappel pour boire. */
    suspend fun snoozeWater() {
        hydrationStore.snooze()
        runCatching { reminders.reschedule() }
    }
    private val _calibrationMessage = MutableStateFlow<String?>(null)
    /** Dernier ajustement de calibration appliqué (spec 002). */
    val calibrationMessage: StateFlow<String?> = _calibrationMessage
    fun dismissCalibration() { _calibrationMessage.value = null }

    /** À l'ouverture : prix et calibration hebdomadaire si due. */
    /** Jour courant, relu à minuit et au retour au premier plan : les écrans suivent le nouveau jour. */
    private val _today = MutableStateFlow(LocalDate.now())
    val today: StateFlow<LocalDate> = _today

    fun refreshDay() { _today.value = LocalDate.now() }

    /** Retour au premier plan (lancement compris) : jour, abonnement, prix, calibration due, courses passées figées, rappels. */
    fun onResume() {
        refreshDay()
        // Achats relus (renouvellement, résiliation) et envoyés au serveur s'il ne les a pas encore.
        scope.launch { subscriptions.refresh() }
        scope.launch {
            shopping.validatePast(LocalDate.now())
            prices.refresh()
            calibration.calibrateIfDue()?.let { _calibrationMessage.value = it }
            // Eau lue dans Health Connect avant de poser les rappels pour boire (FR-3405).
            runCatching { refreshHydration() }
            reminders.reschedule()
        }
    }

    /** Au lancement (prix, calibration et rappels : `onResume`, qui suit). */
    fun onLaunch() {
        // Accès par code d'invitation relu auprès du serveur (fin, révocation), sans retarder le reste.
        backend?.let { scope.launch { it.refreshAccess() } }
        scope.launch {
            recipes.fillMissing()
            app.shreddish.notifications.Reminders.ensureChannel(context)
            reminders.reschedule()
            if (network.isOnline.value && !pendingQueue.isEmpty) resumePending()
        }
    }

    /** Pesée d'un jour, aujourd'hui ou passé (remplace celle du même jour). */
    fun saveWeight(kg: Double, day: LocalDate) {
        scope.launch { database.profiles().saveWeight(app.shreddish.data.WeightEntryEntity(day.year * 10_000 + day.monthValue * 100 + day.dayOfMonth, kg, System.currentTimeMillis())) }
    }
    fun deleteWeight(dayKey: Int) { scope.launch { database.profiles().deleteWeight(dayKey) } }

    /** Poids du profil recalé sur la dernière pesée : cibles recalculées. */
    fun recalcTargets(kg: Double) { scope.launch { database.profiles().read()?.let { database.profiles().save(it.copy(weightKg = kg)) } } }

    fun saveProfile(profile: app.shreddish.data.ProfileEntity) { scope.launch { database.profiles().save(profile) } }

    fun recalibrate(observed: Double) {
        scope.launch { database.profiles().read()?.let { p -> calibration.apply(observed, p)?.let { _calibrationMessage.value = it } } }
    }

    /** Ajustement remis à zéro ; date du jour gardée, sinon le calibrage dû au retour dans l'app le recalcule aussitôt. */
    fun resetCalibration() {
        scope.launch { database.profiles().read()?.let { database.profiles().save(it.copy(tdeeAdjustmentKcal = null, lastCalibrationAtMillis = System.currentTimeMillis())) }; _calibrationMessage.value = null }
    }

    fun saveMeasurement(entry: app.shreddish.data.MeasurementEntity) { scope.launch { database.progress().save(entry) } }
    fun deleteMeasurement(id: String) { scope.launch { database.progress().deleteMeasurement(id) } }

    val photosDir: java.io.File get() = java.io.File(context.filesDir, "photos").apply { mkdirs() }

    /** Photo réduite à 1600 px de côté, JPEG, gardée dans le stockage interne (jamais envoyée). */
    fun addPhoto(uri: android.net.Uri) {
        scope.launch {
            val name = java.util.UUID.randomUUID().toString() + ".jpg"
            val ok = kotlinx.coroutines.withContext(Dispatchers.IO) {
                runCatching {
                    val source = context.contentResolver.openInputStream(uri)?.use { android.graphics.BitmapFactory.decodeStream(it) } ?: return@runCatching false
                    val ratio = minOf(1f, 1600f / maxOf(source.width, source.height))
                    val bitmap = if (ratio < 1f) android.graphics.Bitmap.createScaledBitmap(source, (source.width * ratio).toInt(), (source.height * ratio).toInt(), true) else source
                    java.io.File(photosDir, name).outputStream().use { bitmap.compress(android.graphics.Bitmap.CompressFormat.JPEG, 80, it) }
                    true
                }.getOrDefault(false)
            }
            if (ok) database.progress().save(app.shreddish.data.PhotoEntity(dayKey = LocalDate.now().let { it.year * 10_000 + it.monthValue * 100 + it.dayOfMonth }, fileName = name))
        }
    }

    fun deletePhoto(photo: app.shreddish.data.PhotoEntity) {
        scope.launch { database.progress().deletePhoto(photo.id); java.io.File(photosDir, photo.fileName).delete() }
    }

    fun toggleSaved(meal: app.shreddish.core.MealDTO) { scope.launch { database.recipes().toggle(meal) } }

    fun updateMeal(mealId: Long, meal: app.shreddish.core.MealDTO) { scope.launch { store.updateMeal(mealId, meal) } }

    fun deletePlan(planId: String) {
        scope.launch {
            store.deletePlan(planId)
            _state.update { it.copy(warnings = emptyList(), offlineAction = null) }
            // Rappels du planning supprimé retirés tout de suite (iOS : `notifications.reschedule()`).
            runCatching { reminders.reschedule() }
        }
    }
}
