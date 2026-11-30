package app.shreddish

import android.content.Context
import app.shreddish.ai.OpenAIClient
import app.shreddish.ai.StoredFoodMatchCache
import app.shreddish.core.AIClient
import app.shreddish.core.AIError
import app.shreddish.core.FoodMatchCache
import app.shreddish.core.LiveMeal
import app.shreddish.core.LiveMeals
import app.shreddish.core.PlanGenerator
import app.shreddish.core.StubAI
import app.shreddish.core.ValidationIssue
import app.shreddish.data.AIConsent
import app.shreddish.data.PlanStore
import app.shreddish.data.PreferencesEntity
import app.shreddish.data.ShreddishDatabase
import app.shreddish.ui.Format
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.util.Locale

/** Semaine en cours de génération : écran dédié (spec 017, FR-1717). */
data class LiveWeek(val startDay: LocalDate, val dayCount: Int, val mealsPerDay: Int, val targetKcal: Int?)

/** État des actions IA, observé par les écrans (portage de la partie IA d'`AppModel` iOS). */
data class AIState(
    /** Action en cours : un seul appel à la fois. */
    val busyMessage: String? = null,
    val liveWeek: LiveWeek? = null,
    val liveMeals: List<LiveMeal> = emptyList(),
    /** Semaine enregistrée : « Ta semaine est prête » avant de fermer l'écran de génération. */
    val weekReady: Boolean = false,
    val errorMessage: String? = null,
    val warningMessage: String? = null,
    /** Action demandée sans accord : écran d'accord affiché. */
    val needsConsent: Boolean = false,
) {
    val isBusy get() = busyMessage != null
}

/**
 * Actions IA de l'app, à l'échelle de l'application : une rotation d'écran n'annule jamais une génération payée.
 * `stub` : réponses simulées (debug, `--ez stub true`), aucun appel réseau.
 */
class AppModel(private val context: Context, private val database: ShreddishDatabase, private val apiKey: String) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val consent = AIConsent(context)
    private val device = app.shreddish.data.DeviceSettings(context)
    private val _consentGranted = MutableStateFlow(consent.isGranted)
    /** Accord pour l'envoi à OpenAI, observé par les Réglages. */
    val consentGranted: StateFlow<Boolean> = _consentGranted
    private val _appearance = MutableStateFlow(device.appearance)
    val appearance: StateFlow<app.shreddish.data.DeviceSettings.Appearance> = _appearance
    private val matchCache: FoodMatchCache = StoredFoodMatchCache(context)
    private val store = PlanStore(database)
    private val _state = MutableStateFlow(AIState())
    val state: StateFlow<AIState> = _state

    var stub = false
    val hasAPIKey get() = stub || apiKey.isNotBlank()
    private val client: AIClient get() = if (stub) slowStub else OpenAIClient(apiKey)

    /** Réponses simulées livrées en flux, comme une vraie génération (écran en direct, rotation pendant l'appel). */
    private val slowStub = AIClient { kind, instructions, input, onText ->
        val text = StubAI.client.generate(kind, instructions, input, null)
        if (onText != null) {
            for (end in 400..text.length step 400) { delay(60); onText(text.substring(0, end)) }
            onText(text)
        } else delay(300)
        text
    }

    fun dismissError() = _state.update { it.copy(errorMessage = null) }
    fun dismissConsent() = _state.update { it.copy(needsConsent = false) }
    fun grantConsent() {
        consent.grant()
        _consentGranted.value = true
        _state.update { it.copy(needsConsent = false) }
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
    fun savePreferences(preferences: PreferencesEntity) { scope.launch { database.preferences().save(preferences) } }

    fun saveMember(member: app.shreddish.data.MemberEntity) { scope.launch { database.members().save(member) } }
    fun deleteMember(member: app.shreddish.data.MemberEntity) { scope.launch { database.members().delete(member) } }

    /** Efface toutes les données locales (FR-211, RGPD) : base, accord IA, correspondances Ciqual, apparence. */
    fun eraseAll() {
        scope.launch {
            kotlinx.coroutines.withContext(Dispatchers.IO) { database.clearAllTables() }
            setConsent(false)
            context.getSharedPreferences("food_matches", Context.MODE_PRIVATE).edit().clear().apply()
            setAppearance(app.shreddish.data.DeviceSettings.Appearance.SYSTEM)
            _state.value = AIState()
        }
    }

    /** Génère et enregistre `dayCount` jours à partir de `startDay` (aujourd'hui au plus tôt). */
    fun generateWeek(startDay: LocalDate, dayCount: Int = 7) {
        scope.launch {
            val profile = database.profiles().observe().first() ?: return@launch
            val today = LocalDate.now()
            val targets = profile.targets(today) ?: return@launch
            val preferences = database.preferences().read() ?: PreferencesEntity().also { database.preferences().save(it) }
            // Portions des membres avec profil recalculées ; allergies du foyer entier (mêmes plats pour tous).
            val members = database.members().all().map { it.refreshedPortion(targets.targetKcal, today).also { m -> database.members().save(m) } }
            val settings = preferences.settings(members.flatMap { it.allergies })
            val share = app.shreddish.data.Household.portions(members)
            val start = maxOf(startDay, today)
            val live = LiveWeek(start, dayCount.coerceIn(1, 7), settings.effectiveMealsPerDay, targets.targetKcal)
            val reader = LiveMeals.Reader()
            var parsedAt = 0
            run(context.getString(R.string.preparation_de_ta_semaine), live) {
                val ctx = settings.context(
                    targets.macros, profile.goal, profile.training?.sessionsPerWeek,
                    app.shreddish.core.GenerationSettings.outputLanguage(Locale.getDefault().language), matchCache, budgetShare = share,
                )
                val result = PlanGenerator(client).generateWeek(ctx, live.dayCount, onText = { text ->
                    // Lecture incrémentale, publiée tous les ~400 caractères : des milliers de deltas par semaine.
                    if (text.length - parsedAt < 400) return@generateWeek
                    parsedAt = text.length
                    val meals = reader.read(text)
                    _state.update { if (it.liveMeals == meals) it else it.copy(liveMeals = meals) }
                })
                store.saveWeek(result.plan, start, targets, System.currentTimeMillis(), today, result.pantry)
                // Écran « semaine prête » : tous les plats enregistrés, kcal après ajustement des portions.
                _state.update { state ->
                    state.copy(liveMeals = result.plan.days.flatMap { day -> PlanStore.sortedMeals(day.meals).map { LiveMeal(day.dayOffset, it.type, it.name, it.kcal, it.time) } })
                }
                result.warnings
            }
        }
    }

    /** Lance une action IA : accord vérifié, indicateur, message d'erreur lisible, avertissements résumés. */
    private suspend fun run(message: String, liveWeek: LiveWeek? = null, action: suspend () -> List<ValidationIssue>) {
        if (_state.value.isBusy) return
        if (!consent.isGranted) {
            _state.update { it.copy(needsConsent = true) }
            return
        }
        _state.update { AIState(busyMessage = message, liveWeek = liveWeek) }
        try {
            val warnings = action()
            if (liveWeek != null) {
                // FR-1717 : la semaine pleine reste à l'écran un instant.
                _state.update { it.copy(weekReady = true) }
                delay(1700)
            }
            _state.update { AIState(warningMessage = describe(warnings)) }
        } catch (e: CancellationException) {
            _state.update { AIState() }
            throw e
        } catch (e: AIError) {
            _state.update { AIState(errorMessage = userMessage(e)) }
        } catch (e: Exception) {
            _state.update { AIState(errorMessage = userMessage(AIError.Unexpected(e.message ?: e.toString()))) }
        }
    }

    /** Message pour l'utilisateur, dans la langue de l'appareil (`AIError.userMessage`). */
    fun userMessage(error: AIError): String = when (error) {
        AIError.MissingKey -> context.getString(R.string.android_missing_api_key)
        AIError.InvalidKey -> context.getString(R.string.android_invalid_api_key)
        AIError.RateLimited -> context.getString(R.string.quota_openai_atteint_ou_trop_de_requetes)
        AIError.Offline -> context.getString(R.string.pas_de_connexion_internet_ton_planning_actuel)
        AIError.Timeout -> context.getString(R.string.openai_met_trop_de_temps_a_repondre)
        is AIError.Server -> context.getString(R.string.openai_est_indisponible_erreur_reessaie_dans_un, error.status)
        AIError.Incomplete -> context.getString(R.string.reponse_incomplete_de_l_ia_reessaie)
        is AIError.InvalidOutput -> context.getString(R.string.l_ia_a_renvoye_un_planning_invalide)
        is AIError.Infeasible -> context.getString(R.string.contraintes_impossibles_a_respecter, error.reason)
        AIError.Cancelled -> context.getString(R.string.generation_annulee)
        is AIError.Unexpected -> context.getString(R.string.erreur_inattendue, error.detail)
    }

    /** Avertissements résumés en une phrase (`AppModel.describe` iOS). */
    fun describe(warnings: List<ValidationIssue>): String? {
        var offTarget = 0
        var unverified = 0
        var allergyFlagged = 0
        var overBudget: Pair<Double, Double>? = null
        var overCeiling: Pair<Double, Double>? = null
        for (warning in warnings) when (warning) {
            is ValidationIssue.DayOffTarget -> offTarget += 1
            is ValidationIssue.UnverifiedMeals -> unverified += warning.count
            is ValidationIssue.AllergyFlagged -> allergyFlagged += warning.count
            is ValidationIssue.WeekOverBudgetWithinTolerance -> overBudget = warning.costEur to warning.budgetEur
            is ValidationIssue.WeekOverBudget -> overCeiling = warning.costEur to warning.ceilingEur
            is ValidationIssue.OverCostLimit -> overCeiling = overCeiling ?: (warning.costEur to warning.limitEur)
            else -> Unit
        }
        val parts = buildList {
            if (allergyFlagged > 0) add(context.getString(R.string.repas_a_verifier_allergene_possible, allergyFlagged))
            if (offTarget > 0) add(context.getString(R.string.jour_s_a_plus_de_10_de, offTarget))
            if (unverified > 0) add(context.getString(R.string.repas_aux_macros_estimees_par_l_ia, unverified))
            overCeiling?.let { (cost, limit) -> add(context.getString(R.string.courses_estimees_a_au_dessus_du_plafond_0c4c, Format.cost(cost), Format.cost(limit))) }
                ?: overBudget?.let { (cost, budget) -> add(context.getString(R.string.courses_estimees_a_pour_de_budget_dans, Format.cost(cost), Format.cost(budget))) }
            if (ValidationIssue.BatchCookingSkipped in warnings) add(context.getString(R.string.pas_de_batch_cooking_cette_semaine_planning))
        }
        return parts.takeIf { it.isNotEmpty() }?.let { context.getString(R.string.signale_s_dans_le_planning, it.joinToString(" · ")) }
    }

    fun deletePlan(planId: String) {
        scope.launch {
            store.deletePlan(planId)
            _state.update { it.copy(warningMessage = null) }
        }
    }
}
