package app.shreddish.ai

import android.content.Context
import app.shreddish.R
import app.shreddish.core.AIClient
import app.shreddish.core.AIError
import app.shreddish.core.AIResponseDecoder
import app.shreddish.core.AllergyGuard
import app.shreddish.core.BackendProtocol
import app.shreddish.core.GenerationSettings
import app.shreddish.core.MealType
import app.shreddish.core.PrepSessionDTO
import app.shreddish.core.PrepSessionWriting
import app.shreddish.core.PromptBuilder
import app.shreddish.core.PromptPreferences
import app.shreddish.core.QuotaKind
import app.shreddish.core.ResponseKind
import app.shreddish.core.SupplementPlacement
import app.shreddish.data.Household
import app.shreddish.data.MealEntity
import app.shreddish.data.PlanStore
import app.shreddish.data.PlanWithDays
import app.shreddish.data.PreferencesEntity
import app.shreddish.data.ShreddishDatabase
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale

/**
 * Recettes rédigées après la semaine, en arrière-plan (portage de `RecipeGenerator`, spec 010). Un repas ouvert passe
 * en priorité ; échec : recette laissée vide, redemandée à l'ouverture ou au prochain lancement. Batch cooking
 * (spec 025) : un appel par session écrit son déroulé et les étapes du jour J de ses repas. Mode serveur (spec 031) :
 * un ticket « recette » par appel ; accès refusé : file vidée (l'accès oublié arrête les demandes) ; quota du jour
 * atteint : demandes suspendues jusqu'à sa remise à zéro ou à l'activation d'un code.
 */
class RecipeWriter(
    private val context: Context,
    private val database: ShreddishDatabase,
    private val scope: CoroutineScope,
    private val client: suspend (QuotaKind) -> AIClient,
    private val consented: () -> Boolean,
) {
    private val store = PlanStore(database)
    private val queue = ArrayDeque<Long>()
    private val inFlight = HashSet<Long>()
    private val failedSessions = HashSet<String>()
    private val sessionsInFlight = HashSet<String>()
    /** Recettes refusées une fois pour un allergène dans les étapes : la suivante est gardée. */
    private val allergyRefused = HashSet<Long>()
    /** Quota du jour atteint (mode serveur) : aucune demande avant sa remise à zéro ou [resume]. */
    private var pausedUntil: java.time.Instant? = null
    private val halted get() = pausedUntil?.isAfter(java.time.Instant.now()) == true
    private val _preparing = MutableStateFlow<Set<Long>>(emptySet())
    /** Repas en file ou en cours de rédaction. */
    val preparing: StateFlow<Set<Long>> = _preparing
    private val _sessions = MutableStateFlow<Set<String>>(emptySet())
    /** Sessions en cours d'écriture (« planning-index »). */
    val sessions: StateFlow<Set<String>> = _sessions

    private fun publish() {
        _preparing.value = inFlight + queue
        _sessions.value = sessionsInFlight.toSet()
    }

    /** Contenu d'une session tiré du planning tel qu'il est (`BatchPlan.Content`). */
    data class SessionContent(
        val planId: String, val session: PrepSessionDTO, val meals: List<MealEntity>, val signature: Int,
        /** Ingrédients cuisinés pendant la session (portion), sans le riz cuit le jour même (FR-3313). */
        val prepIngredients: List<app.shreddish.core.IngredientDTO> = emptyList(),
        /** Repas (rangs dans `meals`) mangés plus de 24 h après la session : riz cuit le jour même. */
        val riceSameDay: Set<Int> = emptySet(),
    ) {
        val isWritten get() = session.written?.signature == signature
    }

    companion object {
        const val MAX_CONCURRENT = 4
        const val MIN_SESSION_MEALS = 2

        fun sessionKey(planId: String, index: Int) = "$planId-$index"

        /**
         * Repas d'une session, par jour puis rang, et empreinte (jour, rang, nom, ingrédients, portions, repas dont le riz se
         * cuit le jour même s'il y en a).
         */
        fun content(plan: PlanWithDays, session: PrepSessionDTO, portions: Double): SessionContent {
            val withDays = plan.days.flatMap { day -> day.meals.filter { it.prepSessionRef == session.index }.map { day.day to it } }
            // Même ordre que `withDays` : jour puis rang.
            val prep = app.shreddish.core.RigidStarch.sessionPrep(plan.days.map { it.dto }, session)
            val riceSameDay = prep.indices.filter { prep[it].sameDayRice.isNotEmpty() }.toSet()
            val signature = buildString {
                append(portions)
                for ((day, meal) in withDays) append('|').append(day.dayKey).append(':').append(meal.order).append(':').append(meal.name).append(':').append(meal.ingredientsJson)
                if (riceSameDay.isNotEmpty()) append("|riz:").append(riceSameDay.sorted().joinToString(","))
            }.hashCode()
            return SessionContent(plan.plan.id, session, withDays.map { it.second }, signature, prep.flatMap { it.ingredients }, riceSameDay)
        }

        fun sessionsToWrite(plans: List<PlanWithDays>, portions: Double) = plans.flatMap { plan ->
            plan.plan.prepSessions.map { content(plan, it, portions) }.filter { !it.isWritten && it.meals.size >= MIN_SESSION_MEALS }
        }
    }

    /** Accès retrouvé (code d'invitation activé) : file relancée au prochain [fillMissing]. */
    fun resume() { pausedUntil = null }

    /** Erreur d'un appel : accès refusé ou quota du jour atteint vident la file (inutile d'insister). */
    private fun stopIfRefused(error: Exception) {
        if (error is AIError.QuotaExceeded) {
            pausedUntil = error.resetsAt?.let(BackendProtocol::instant) ?: java.time.Instant.now().plusSeconds(3600)
        } else if (error !is AIError.AccessRequired) return
        queue.clear()
        publish()
    }

    fun isPreparing(meal: MealEntity, planId: String?) =
        meal.id in inFlight || meal.id in queue || (meal.prepSessionRef != null && planId != null && sessionKey(planId, meal.prepSessionRef) in sessionsInFlight)

    private suspend fun preferences() = database.preferences().read() ?: PreferencesEntity()

    private fun language() = GenerationSettings.outputLanguage(Locale.getDefault().language)

    private suspend fun promptPreferences(): Pair<PreferencesEntity, PromptPreferences> {
        val p = preferences()
        val members = database.members().all()
        return p to p.settings(members.flatMap { it.allergies }).promptPreferences(null, language())
    }

    /** Met en file toutes les recettes manquantes des plannings actifs ; déroulés de session d'abord. */
    fun fillMissing() {
        scope.launch {
            if (!consented() || halted) return@launch
            val plans = store.active()
            val portions = Household.portions(database.members().all())
            val awaiting = writeSessions(plans, portions)
            for (plan in plans) for (day in plan.days) for (meal in day.meals) {
                if (meal.steps.isNotEmpty() || meal.id in inFlight || meal.id in queue) continue
                if (meal.prepSessionRef != null && sessionKey(plan.plan.id, meal.prepSessionRef) in awaiting) continue
                queue.addLast(meal.id)
            }
            publish()
            pump()
        }
    }

    /** Repas ouvert : rédigé tout de suite, hors file (repas préparé : sa session). */
    fun prioritize(mealId: Long) {
        scope.launch {
            if (!consented() || halted || mealId in inFlight) return@launch
            val plans = store.active()
            val plan = plans.firstOrNull { p -> p.days.any { d -> d.meals.any { it.id == mealId } } } ?: return@launch
            val meal = plan.days.flatMap { it.meals }.first { it.id == mealId }
            if (meal.steps.isNotEmpty()) return@launch
            val portions = Household.portions(database.members().all())
            val ref = meal.prepSessionRef
            if (ref != null && sessionsToWrite(listOf(plan), portions).any { it.session.index == ref } && sessionKey(plan.plan.id, ref) !in failedSessions) {
                writeSessions(plans, portions)
                return@launch
            }
            queue.remove(mealId)
            start(mealId)
        }
    }

    /** Déroulés manquants ou périmés écrits, un appel par session. Renvoie les sessions encore attendues. */
    private suspend fun writeSessions(plans: List<PlanWithDays>, portions: Double): Set<String> {
        val (_, prompt) = promptPreferences()
        val pending = HashSet<String>()
        for (content in sessionsToWrite(plans, portions)) {
            val key = sessionKey(content.planId, content.session.index)
            if (key in failedSessions) continue
            pending += key
            if (key in sessionsInFlight) continue
            sessionsInFlight += key
            publish()
            val plan = plans.first { it.plan.id == content.planId }
            val meals = content.meals.mapIndexed { index, meal ->
                val day = plan.days.first { d -> d.meals.any { it.id == meal.id } }.day
                val dto = meal.dto.let { it.copy(ingredients = it.ingredients.map { i -> i.copy(quantity = i.quantity * portions, costEur = i.costEur * portions) }) }
                PromptBuilder.PrepSessionMeal(day.offset, "${weekdayName(day.day)} ${mealPart(meal.type)}", dto, index in content.riceSameDay)
            }
            val input = PromptBuilder.prepSessionInput(content.session, meals, portions, prompt)
            scope.launch {
                val response = try {
                    AIResponseDecoder.decodePrepSession(client(QuotaKind.RECIPE).generate(ResponseKind.PREP_SESSION, PromptBuilder.prepSessionInstructions, input, null))
                } catch (e: CancellationException) { throw e } catch (e: Exception) { stopIfRefused(e); null }
                if (response == null) {
                    // Refus du serveur : session redemandée une fois l'accès ou le quota retrouvé.
                    if (!halted && consented()) failedSessions += key
                } else {
                    // Repas inchangés pendant l'écriture : déroulé enregistré.
                    val current = store.active().firstOrNull { it.plan.id == content.planId }
                        ?.let { p -> p.plan.prepSessions.firstOrNull { it.index == content.session.index }?.let { content(p, it, portions) } }
                    if (current != null && current.signature == content.signature) {
                        val steps = response.meals.filter { it.index in current.meals.indices }.associate { current.meals[it.index].id to it.steps }
                        store.storeSession(content.planId, content.session.index, PrepSessionWriting(response.durationMinutes, response.steps, content.signature), steps)
                    }
                }
                sessionsInFlight -= key
                publish()
                fillMissing()
            }
        }
        return pending
    }

    private fun pump() {
        // Rien n'est envoyé à OpenAI sans consentement (spec 017).
        if (!consented() || halted) return
        while (inFlight.size < MAX_CONCURRENT && queue.isNotEmpty()) start(queue.removeFirst())
    }

    private fun start(mealId: Long) {
        inFlight += mealId
        publish()
        scope.launch {
            try {
                val plans = store.active()
                val day = plans.flatMap { it.days }.firstOrNull { d -> d.meals.any { it.id == mealId } } ?: return@launch
                val meal = day.meals.first { it.id == mealId }
                if (meal.steps.isNotEmpty()) return@launch
                val (preferences, prompt) = promptPreferences()
                val members = database.members().all()
                val settings = preferences.settings(members.flatMap { it.allergies })
                val dtos = day.meals.map { it.dto }
                val host = SupplementPlacement.hostIndex(dtos, preferences.trainingTimeMinutes)
                val doses = if (host != null && day.meals[host].id == mealId) SupplementPlacement.doses(settings.supplements) else emptyList()
                val input = PromptBuilder.recipeInput(meal.dto, doses, prompt)
                val steps = try {
                    AIResponseDecoder.decodeRecipe(client(QuotaKind.RECIPE).generate(ResponseKind.RECIPE, PromptBuilder.recipeInstructions, input, null))
                } catch (e: CancellationException) { throw e } catch (e: Exception) { stopIfRefused(e); null } ?: return@launch
                val current = database.plans().meal(mealId) ?: return@launch
                if (current.steps.isNotEmpty()) return@launch
                // Étape qui ajoute un allergène du foyer : refusée une fois, redemandée plus tard.
                val written = current.dto.copy(steps = steps)
                val addsAllergen = AllergyGuard.conflict(written, settings.allergies) != null && AllergyGuard.conflict(current.dto, settings.allergies) == null
                if (addsAllergen && mealId !in allergyRefused) allergyRefused += mealId else store.writeSteps(mealId, steps)
            } finally {
                inFlight -= mealId
                publish()
                pump()
            }
        }
    }

    private fun weekdayName(day: LocalDate) = day.dayOfWeek.getDisplayName(TextStyle.FULL, Locale.getDefault()).lowercase(Locale.getDefault())

    private fun mealPart(type: MealType) = context.getString(
        when (type) {
            MealType.BREAKFAST -> R.string.matin_b3fb
            MealType.LUNCH -> R.string.midi
            MealType.SNACK -> R.string.collation_aee2
            MealType.DINNER -> R.string.soir
        },
    )
}
