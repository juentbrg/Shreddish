package app.shreddish.core

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext

/** Réponse attendue de l'IA : nom du schéma JSON strict (`shared/ai/schemas.json`). */
enum class ResponseKind(val schemaName: String) {
    WEEK("WeekPlanResponse"),
    DAY("DayPlanResponse"),
    MEAL("MealReplacementResponse"),
    RECIPE("RecipeResponse"),
    FOOD_MATCH("FoodMatchResponse"),
    PREP_SESSION("PrepSessionResponse"),
}

/**
 * Appel à l'IA : renvoie le texte JSON produit. Le client détient ses accès (clé de développement, puis serveur
 * intermédiaire) ; erreurs en [AIError]. `onText` : texte cumulé reçu en flux, si le client le permet.
 */
fun interface AIClient {
    suspend fun generate(kind: ResponseKind, instructions: String, input: String, onText: ((String) -> Unit)?): String
}

/**
 * Données d'une génération (portage de `PlanGenerator.Context`). Budget et contraintes pour une portion, en euros
 * France : voir [GenerationContext.of].
 */
data class GenerationContext(
    val targets: MacroTotals,
    val goal: Goal,
    val preferences: PromptPreferences,
    val constraints: GenerationConstraints,
    val resolver: NutritionResolver,
    /** Huile ajoutée si les lipides manquent ; null si exclue (allergie ou aliment non aimé). */
    val oil: IngredientDTO?,
    /** Ingrédients à écouler (spec 013), rapprochés de Ciqual. */
    val pantry: List<IngredientDTO> = emptyList(),
    /** Recettes sauvegardées à replacer (spec 014). */
    val recipes: List<MealDTO> = emptyList(),
    /** Texte de la semaine reçu en flux (spec 017, FR-1717). */
    val onText: ((String) -> Unit)? = null,
) {
    companion object {
        /**
         * `preferences` et `constraints` : réglages du foyer, budget en devise locale. `budgetShare` : portions du
         * foyer × facteur de prix ; le budget est divisé pour une portion en euros France (specs 017, 024).
         */
        fun of(
            targets: MacroTotals, goal: Goal, preferences: PromptPreferences, constraints: GenerationConstraints,
            budgetShare: Double, cache: FoodMatchCache, supplements: List<OwnedSupplement> = preferences.ownedSupplements,
        ) = GenerationContext(
            targets = targets,
            goal = goal,
            // Arrondi au centime : 137 CHF ÷ 1,37 = 99,999… sinon (spec 024).
            preferences = preferences.copy(weeklyBudgetEur = BudgetMath.cents(preferences.weeklyBudgetEur / budgetShare)),
            constraints = constraints.copy(weeklyBudgetEur = constraints.weeklyBudgetEur / budgetShare),
            resolver = NutritionResolver(cache = cache, supplements = supplements),
            oil = PlanGenerator.allowedOil(constraints),
        )
    }
}

data class WeekGeneration(val plan: WeekPlanDTO, val pantry: List<IngredientDTO>, val warnings: List<ValidationIssue>)
data class DayGeneration(val day: DayPlanDTO, val warnings: List<ValidationIssue>)
data class MealGeneration(val meal: MealDTO, val warnings: List<ValidationIssue>)
data class CostReduction(val days: List<DayPlanDTO>, val warnings: List<ValidationIssue>)

/**
 * Orchestration de la génération (portage de `PlanGenerator.swift`, sans l'enregistrement) : prompt → appel →
 * validation → nouvel essai, puis Ciqual, portions, jours hors cible et budget. Déclenchée par une action de
 * l'utilisateur. Une génération à la fois sur un seul fil (comme `@MainActor` en Swift) : résolveur et caches
 * jamais touchés en parallèle, les appels réseau seuls se chevauchent.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class PlanGenerator(private val client: AIClient) {
    private val confined = Dispatchers.Default.limitedParallelism(1)

    // Semaine

    /** `dayCount` jours (1 à 7) ; budget hebdo ramené à la période. Enregistrement laissé à l'appelant. */
    suspend fun generateWeek(
        base: GenerationContext, dayCount: Int = 7, pantry: List<IngredientDTO> = emptyList(), recipes: List<MealDTO> = emptyList(),
        onText: ((String) -> Unit)? = null,
    ): WeekGeneration = withContext(confined) {
        val count = dayCount.coerceIn(1, 7)
        val ratio = count / 7.0
        var ctx = base.copy(
            preferences = base.preferences.copy(weeklyBudgetEur = base.preferences.weeklyBudgetEur * ratio),
            constraints = base.constraints.copy(weeklyBudgetEur = base.constraints.weeklyBudgetEur * ratio, dayCount = count),
            onText = onText,
        )
        ctx = ctx.copy(
            pantry = resolvedPantry(pantry, ctx.resolver),
            // Recette sauvegardée qui touche une allergie du foyer (ajoutée depuis) : jamais replacée.
            recipes = recipes.filter { AllergyGuard.conflict(it, ctx.constraints.allergies) == null },
        )
        val week = try {
            requestWeek(ctx)
        } catch (e: AIError) {
            // Repli : une requête par jour en parallèle (research R5). Aussi quand l'IA refuse la semaine entière
            // (réponse jugée trop longue, spec 008) : un jour à la fois, un vrai refus se répète.
            if (e.isRetryable || e.isInfeasible) requestWeekByDays(ctx) else throw e
        }
        val sanitized = week.sanitized ?: throw AIError.InvalidOutput("Semaine invalide")
        val (finished, unverified) = finish(sanitized.days, ctx)
        val onTarget = retryOffTargetDays(finished, ctx)
        val days = SavedRecipeMatcher.restoreSteps(retryOverBudgetMeals(onTarget, ctx), ctx.recipes)
        WeekGeneration(
            WeekPlanDTO(sanitized.prepSessions, days), ctx.pantry,
            finalWarnings(week.warnings, days, ctx.constraints, unverified, weekCost(days, ctx)),
        )
    }

    private suspend fun requestWeek(ctx: GenerationContext) = withBudgetRefusalRecovery { scale, feedback ->
        val input = PromptBuilder.weekInput(
            ctx.targets, ctx.goal, ctx.preferences.copy(weeklyBudgetEur = ctx.preferences.weeklyBudgetEur * scale), feedback,
            ctx.pantry, ctx.recipes, ctx.constraints.dayCount,
        )
        val text = client.generate(ResponseKind.WEEK, PromptBuilder.systemInstructions, input, ctx.onText)
        val result = AIOutputValidator.validate(AIResponseDecoder.decodeWeek(text), ctx.constraints)
        if (!result.isValid) throw AIError.InvalidOutput(result.fatal.toString())
        result
    }

    private suspend fun requestWeekByDays(ctx: GenerationContext): ValidationResult<WeekPlanDTO> {
        val dayCount = ctx.constraints.dayCount
        // Chaque jour reçoit sa part du plafond de la période (spec 003, FR-203).
        val dayLimit = ctx.constraints.budgetCeilingEur / dayCount
        val results = coroutineScope {
            (0 until dayCount).map { offset ->
                async {
                    requestDay(ctx, offset, emptyList(), costLimit = dayLimit, recipes = SavedRecipeMatcher.recipes(ctx.recipes, offset, dayCount))
                }
            }.awaitAll()
        }
        // Semaine reconstituée : contrôle global (jours, budget) sans batch cooking.
        val constraints = ctx.constraints.copy(batchCooking = false, enforceVariety = false)
        val result = AIOutputValidator.validate(WeekPlanDTO(emptyList(), results.mapNotNull { it.sanitized }), constraints)
        if (!result.isValid) throw AIError.InvalidOutput(result.fatal.toString())
        result.warnings.addAll(0, results.flatMap { it.warnings })
        if (ctx.constraints.batchCooking) result.warnings += ValidationIssue.BatchCookingSkipped
        return result
    }

    // Jour et repas

    private suspend fun requestDay(
        ctx: GenerationContext, offset: Int, avoid: List<String>, prepSessions: Set<Int> = emptySet(), costLimit: Double,
        correction: String? = null, recipes: List<MealDTO> = emptyList(),
    ): ValidationResult<DayPlanDTO> {
        val constraints = ctx.constraints.copy(costLimitEur = costLimit)
        return withBudgetRefusalRecovery { scale, feedback ->
            val input = PromptBuilder.dayInput(
                ctx.targets, ctx.goal, ctx.preferences.copy(weeklyBudgetEur = ctx.preferences.weeklyBudgetEur * scale), offset, avoid,
                costLimit * scale, listOfNotNull(correction, feedback).joinToString(" ").ifEmpty { null }, ctx.pantry, recipes,
            )
            val text = client.generate(ResponseKind.DAY, PromptBuilder.systemInstructions, input, null)
            val result = AIOutputValidator.validate(AIResponseDecoder.decodeDay(text), constraints, offset, prepSessions)
            if (!result.isValid) throw AIError.InvalidOutput(result.fatal.toString())
            result
        }
    }

    /**
     * Régénère le jour `dayOffset` de `days` ; les autres restent intacts (US3). `ctx` : cibles du planning, budget
     * hebdo d'une portion ; `periodBudget` : budget de la période d'une portion ; `pantry` : ingrédients à écouler
     * choisis pour ce jour (sinon ceux du contexte).
     */
    suspend fun regenerateDay(
        ctx: GenerationContext, days: List<DayPlanDTO>, dayOffset: Int, prepSessionIndexes: Set<Int>, periodBudget: Double,
        pantry: List<IngredientDTO> = emptyList(),
    ): DayGeneration = withContext(confined) {
        val dayCtx = if (pantry.isEmpty()) ctx else ctx.copy(pantry = resolvedPantry(pantry, ctx.resolver))
        val avoid = days.flatMap { it.meals }.map { it.name }
        val otherDaysCost = cost(days.filter { it.dayOffset != dayOffset })
        val limit = BudgetMath.dayLimit(periodBudget, ctx.constraints.budgetTolerance, otherDaysCost)
        val result = requestDay(dayCtx, dayOffset, avoid, prepSessionIndexes, limit)
        val sanitized = result.sanitized ?: throw AIError.InvalidOutput("Jour invalide")
        val (finished, unverified) = finish(listOf(sanitized), dayCtx)
        var newDay = finished.firstOrNull() ?: throw AIError.InvalidOutput("Jour invalide")
        // Spec 018 : coût calculé au-dessus de la part du budget restante, un essai moins cher.
        if (cost(listOf(newDay)) > limit + 0.01) cheaperDay(newDay, limit, avoid, dayCtx)?.let { newDay = it }
        DayGeneration(newDay, finalWarnings(result.warnings, listOf(newDay), dayCtx.constraints, unverified))
    }

    /** Remplace le repas `mealIndex` du jour `dayOffset` par une alternative proche en kcal (US3). */
    suspend fun replaceMeal(
        ctx: GenerationContext, days: List<DayPlanDTO>, dayOffset: Int, mealIndex: Int, prepSessionIndexes: Set<Int>,
        periodBudget: Double,
    ): MealGeneration = withContext(confined) {
        val day = days.first { it.dayOffset == dayOffset }
        val meal = day.meals[mealIndex]
        val others = day.meals.filterIndexed { index, _ -> index != mealIndex }
        val otherDaysCost = cost(days.filter { it.dayOffset != dayOffset })
        val dayLimit = BudgetMath.dayLimit(periodBudget, ctx.constraints.budgetTolerance, otherDaysCost)
        val mealLimit = BudgetMath.mealLimit(dayLimit, others.sumOf { it.costEur })
        val avoid = days.flatMap { it.meals }.map { it.name }
        val constraints = ctx.constraints.copy(costLimitEur = mealLimit)
        val result = withBudgetRefusalRecovery { scale, feedback ->
            val input = PromptBuilder.replaceMealInput(
                ctx.targets, ctx.goal, ctx.preferences.copy(weeklyBudgetEur = ctx.preferences.weeklyBudgetEur * scale), dayOffset,
                others, meal.type, avoid, mealLimit * scale, feedback,
            )
            val text = client.generate(ResponseKind.MEAL, PromptBuilder.systemInstructions, input, null)
            val checked = AIOutputValidator.validate(AIResponseDecoder.decodeMeal(text), constraints, meal.type)
            var sanitized = checked.sanitized ?: throw AIError.InvalidOutput(checked.fatal.toString())
            sanitized.prepSessionRef?.let { if (it !in prepSessionIndexes) sanitized = sanitized.copy(prepSessionRef = null) }
            // Structure de la journée choisie (spec 026) : le remplaçant garde l'heure de sa case.
            if (constraints.dayStructure != null) sanitized = sanitized.copy(time = meal.time)
            checked.sanitized = sanitized
            checked
        }
        val draft = result.sanitized ?: throw AIError.InvalidOutput("Repas invalide")
        // Spec 010 : macros Ciqual, portions ajustées aux macros restantes du jour.
        answerFoodQuestions(listOf(draft), ctx)
        val (resolved, verified) = resolvedWithParts(draft, ctx.resolver)
        var replacement = PortionAdjuster.adjust(listOf(resolved), ctx.targets - Totals.planned(others), ctx.resolver, ctx.oil)[0]
        // Étapes écrites pour les quantités d'avant ajustement : réécrites par le rédacteur de recettes.
        if (!RecipeConsistency.stepsMatch(replacement)) replacement = replacement.copy(steps = emptyList())
        // Spec 018 : coût calculé par l'application, signalé au-dessus de la part du budget restante.
        val overLimit = if (replacement.costEur > mealLimit + 0.01) {
            listOf(ValidationIssue.OverCostLimit(BudgetMath.cents(replacement.costEur), BudgetMath.cents(mealLimit)))
        } else emptyList()
        MealGeneration(
            replacement,
            result.warnings.filter { !it.isRecomputed && !it.isBudget } + overLimit + if (verified) emptyList() else listOf(ValidationIssue.UnverifiedMeals(1)),
        )
    }

    /**
     * Courses au-dessus du plafond (spec 027, « Réduire le coût ») : repas à venir les plus chers remplacés par moins
     * cher. `locked` : repas mangés ou sautés (« jour-rang ») ; `periodBudget` : budget de la période d'une portion.
     */
    suspend fun reduceCost(
        ctx: GenerationContext, days: List<DayPlanDTO>, locked: Set<String>, periodBudget: Double,
    ): CostReduction = withContext(confined) {
        val periodCtx = ctx.copy(
            preferences = ctx.preferences.copy(weeklyBudgetEur = BudgetMath.cents(periodBudget)),
            constraints = ctx.constraints.copy(weeklyBudgetEur = periodBudget, dayCount = days.size),
        )
        val after = retryOverBudgetMeals(days, periodCtx, locked)
        CostReduction(after, AIOutputValidator.budgetWarnings(weekCost(after, periodCtx), periodCtx.constraints))
    }

    // Ciqual et portions (spec 010)

    /** Rapprochement Ciqual, macros recalculées et portions ajustées jour par jour. */
    private suspend fun finish(days: List<DayPlanDTO>, ctx: GenerationContext): Pair<List<DayPlanDTO>, Int> {
        answerFoodQuestions(days.flatMap { it.meals }, ctx)
        var unverified = 0
        val finished = days.map { day ->
            val meals = day.meals.map { meal ->
                val (resolved, verified) = resolvedWithParts(meal, ctx.resolver)
                if (!verified) unverified += 1
                resolved
            }
            // Étapes éventuelles de l'IA écrites pour d'autres quantités : la recette est rédigée ensuite.
            val adjusted = PortionAdjuster.adjust(meals, ctx.targets, ctx.resolver, ctx.oil)
            DayPlanDTO(day.dayOffset, adjusted.map { it.copy(steps = emptyList()) })
        }
        return finished to unverified
    }

    /** Macros Ciqual, avocat, banane… ramenés à la demi-pièce (macros recalculées). */
    private fun resolvedWithParts(meal: MealDTO, resolver: NutritionResolver): Pair<MealDTO, Boolean> {
        val first = resolver.resolve(meal)
        val snapped = WholeProduce.snap(first.first)
        if (snapped.ingredients == first.first.ingredients) return first
        return resolver.resolve(snapped, keepCodes = true)
    }

    /** Un seul appel groupé pour les ingrédients ambigus ; en cas d'échec, macros de l'IA conservées. */
    private suspend fun answerFoodQuestions(meals: List<MealDTO>, ctx: GenerationContext) {
        val questions = ctx.resolver.questions(meals)
        if (questions.isEmpty()) return
        attempt {
            val text = client.generate(ResponseKind.FOOD_MATCH, PromptBuilder.foodMatchInstructions, PromptBuilder.foodMatchInput(questions), null)
            ctx.resolver.record(AIResponseDecoder.decodeFoodChoices(text), questions)
        }
    }

    /**
     * Jours hors cible après ajustement, ou aux déjeuners et dîners trop répétés : une régénération avec retour
     * précis, gardée si elle corrige sans dégrader l'autre critère.
     */
    private suspend fun retryOffTargetDays(days: List<DayPlanDTO>, ctx: GenerationContext): List<DayPlanDTO> {
        val targets = ctx.targets
        val repeated = VarietyCheck.repeatedDays(days)
        // Jours avec une recette sauvegardée ou un repas de session gardés (spec 025, FR-2504).
        val recipeNames = ctx.recipes.map { it.name }.toSet()
        val toRetry = days.filter { day ->
            day.meals.none { it.name in recipeNames } && !BatchPlan.hasBatchMeal(day) &&
                (repeated[day.dayOffset] != null || Totals.needsRegeneration(Totals.planned(day.meals), targets))
        }
        if (toRetry.isEmpty()) return days
        val dayLimit = ctx.constraints.budgetCeilingEur / ctx.constraints.dayCount
        val candidates = coroutineScope {
            toRetry.map { day ->
                val avoid = days.filter { it.dayOffset != day.dayOffset }.flatMap { it.meals }.map { it.name }
                val feedback = buildList {
                    repeated[day.dayOffset]?.let { add(PromptBuilder.varietyFeedback(it)) }
                    val totals = Totals.planned(day.meals)
                    if (Totals.needsRegeneration(totals, targets)) add(PromptBuilder.offTargetFeedback(totals, targets))
                }
                async {
                    attempt {
                        val draft = requestDay(ctx, day.dayOffset, avoid, costLimit = dayLimit, correction = feedback.joinToString(" ")).sanitized
                        draft?.let { finish(listOf(it), ctx).first.firstOrNull() }
                    }
                }
            }.awaitAll().filterNotNull()
        }
        var result = days
        for (candidate in candidates.sortedBy { it.dayOffset }) {
            val index = result.indexOfFirst { it.dayOffset == candidate.dayOffset }
            if (index < 0) continue
            val trial = result.toMutableList().also { it[index] = candidate }
            val before = Totals.targetDistance(Totals.planned(result[index].meals), targets)
            val after = Totals.targetDistance(Totals.planned(candidate.meals), targets)
            val repeatsBefore = VarietyCheck.repeatedDays(result).size
            val repeatsAfter = VarietyCheck.repeatedDays(trial).size
            val fixesVariety = repeatsAfter < repeatsBefore && after <= before + 0.15
            val fixesTargets = after < before && repeatsAfter <= repeatsBefore
            if (fixesVariety || fixesTargets) result = trial
        }
        return result
    }

    // Budget (specs 018, 027)

    /** Repas d'un jour, par rang, et son coût. */
    data class MealSlot(val offset: Int, val index: Int, val cost: Double)

    /**
     * Semaine au-dessus du plafond (spec 027) : repas les plus chers, assez pour combler l'écart en divisant leur coût
     * par deux (6 au plus), renvoyés à l'IA avec le total des courses ; chaque remplaçant gardé si la semaine coûte
     * moins sans s'écarter des cibles du jour.
     */
    private suspend fun retryOverBudgetMeals(days: List<DayPlanDTO>, ctx: GenerationContext, locked: Set<String> = emptySet()): List<DayPlanDTO> {
        val weekCost = weekCost(days, ctx)
        val budget = ctx.constraints.weeklyBudgetEur
        if (ctx.constraints.budgetCeilingEur <= 0 || days.isEmpty() || weekCost <= ctx.constraints.budgetCeilingEur + 0.01) return days
        val excess = weekCost - budget
        val picked = costlyMeals(days, excess, locked, ctx.recipes.map { it.name }.toSet())
        if (picked.isEmpty()) return days
        // Part à retirer de chaque repas choisi, 65 % au plus.
        val cut = minOf(excess / picked.sumOf { it.cost }, 0.65)
        val bought = weekIngredients(days)
        val avoid = days.flatMap { it.meals }.map { it.name }
        val replacements = coroutineScope {
            picked.mapNotNull { slot ->
                val day = days.firstOrNull { it.dayOffset == slot.offset } ?: return@mapNotNull null
                val meal = day.meals[slot.index]
                val limit = meal.costEur * (1 - cut)
                val feedback = PromptBuilder.weekOverBudgetFeedback(
                    weekCost, budget, meal.costEur, limit, meal.ingredients.sortedByDescending { it.costEur }.take(3), bought,
                )
                async { cheaperMeal(slot.index, day, limit, feedback, avoid, ctx)?.let { slot to it } }
            }.awaitAll().filterNotNull()
        }
        var result = days
        // Plus chers d'abord ; égalité départagée par jour puis rang (même ordre en Swift).
        for ((slot, candidate) in replacements.sortedWith(compareByDescending<Pair<MealSlot, MealDTO>> { it.first.cost }.thenBy { it.first.offset }.thenBy { it.first.index })) {
            val dayIndex = result.indexOfFirst { it.dayOffset == slot.offset }
            if (dayIndex < 0) continue
            val trial = result.toMutableList()
            trial[dayIndex] = trial[dayIndex].copy(meals = trial[dayIndex].meals.toMutableList().also { it[slot.index] = candidate })
            val before = Totals.targetDistance(Totals.planned(result[dayIndex].meals), ctx.targets)
            val after = Totals.targetDistance(Totals.planned(trial[dayIndex].meals), ctx.targets)
            if (after <= before + 0.15 && VarietyCheck.repeatedDays(trial).size <= VarietyCheck.repeatedDays(result).size &&
                weekCost(trial, ctx) < weekCost(result, ctx) - 0.01
            ) result = trial
        }
        return result
    }

    /** Remplaçant moins cher d'un repas, portions ajustées aux macros restantes du jour ; null en cas d'échec ou s'il ne coûte pas moins. */
    private suspend fun cheaperMeal(index: Int, day: DayPlanDTO, limit: Double, feedback: String, avoid: List<String>, ctx: GenerationContext): MealDTO? {
        val meal = day.meals[index]
        val others = day.meals.filterIndexed { i, _ -> i != index }
        val constraints = ctx.constraints.copy(costLimitEur = limit)
        val input = PromptBuilder.replaceMealInput(ctx.targets, ctx.goal, ctx.preferences, day.dayOffset, others, meal.type, avoid, limit, feedback)
        val decoded = attempt { AIResponseDecoder.decodeMeal(client.generate(ResponseKind.MEAL, PromptBuilder.systemInstructions, input, null)) } ?: return null
        val draft = AIOutputValidator.validate(decoded, constraints, meal.type).sanitized?.copy(prepSessionRef = null, time = meal.time) ?: return null
        answerFoodQuestions(listOf(draft), ctx)
        val (resolved, _) = resolvedWithParts(draft, ctx.resolver)
        var replacement = PortionAdjuster.adjust(listOf(resolved), ctx.targets - Totals.planned(others), ctx.resolver, ctx.oil)[0]
        if (!RecipeConsistency.stepsMatch(replacement)) replacement = replacement.copy(steps = emptyList())
        return if (replacement.costEur < meal.costEur - 0.01) replacement else null
    }

    /** Une régénération du jour avec ses ingrédients les plus chers ; null si elle ne coûte pas moins ou s'écarte plus des cibles. */
    private suspend fun cheaperDay(day: DayPlanDTO, limit: Double, avoid: List<String>, ctx: GenerationContext): DayPlanDTO? {
        val cost = cost(listOf(day))
        val expensive = day.meals.flatMap { it.ingredients }.sortedByDescending { it.costEur }.take(3)
        val feedback = PromptBuilder.overBudgetFeedback(cost, limit, expensive)
        val draft = attempt { requestDay(ctx, day.dayOffset, avoid, costLimit = limit, correction = feedback).sanitized } ?: return null
        val candidate = finish(listOf(draft), ctx).first.firstOrNull() ?: return null
        val before = Totals.targetDistance(Totals.planned(day.meals), ctx.targets)
        val after = Totals.targetDistance(Totals.planned(candidate.meals), ctx.targets)
        return if (cost(listOf(candidate)) < cost && after <= before + 0.15) candidate else null
    }

    // Nouveaux essais

    /**
     * Refus « budget trop bas » de l'IA (spec 008) : nouvel essai avec la raison, puis avec un budget annoncé doublé.
     * Le coût obtenu reste contrôlé avec le vrai budget : avertissement s'il dépasse, jamais de blocage.
     */
    private suspend fun <T> withBudgetRefusalRecovery(operation: suspend (scale: Double, feedback: String?) -> ValidationResult<T>): ValidationResult<T> {
        val reason = try {
            return withRetry { operation(1.0, null) }
        } catch (e: AIError) {
            if (!e.isBudgetRefusal) throw e
            (e as AIError.Infeasible).reason
        }
        val refusal = PromptBuilder.budgetRefusalFeedback(reason)
        try {
            return withRetry { operation(1.0, refusal) }
        } catch (e: AIError) {
            if (!e.isBudgetRefusal) throw e
        }
        return withRetry { operation(2.0, refusal) }
    }

    /** Un essai + un nouvel essai si l'erreur s'y prête (research R6). Annulation jamais avalée. */
    private suspend fun <T> withRetry(operation: suspend () -> T): T {
        var attempt = 0
        while (true) {
            try {
                return operation()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                val error = e as? AIError ?: AIError.Unexpected(e.message ?: e.toString())
                if (!error.isRetryable || attempt > 0) throw error
                attempt += 1
            }
        }
    }

    /** `try?` de Swift : échec → null, annulation propagée. */
    private suspend fun <T> attempt(body: suspend () -> T): T? = try {
        body()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        null
    }

    companion object {
        /** Appels au plus pour faire baisser les courses d'une semaine (spec 027). */
        const val MAX_COST_RETRIES = 6

        /** Ingrédients à écouler avec leur code Ciqual, pour les déduire des courses par produit. */
        fun resolvedPantry(pantry: List<IngredientDTO>, resolver: NutritionResolver): List<IngredientDTO> {
            val items = pantry.filter { it.name.trim().isNotEmpty() && it.quantity > 0 }
            // Restes proposés par l'application : code déjà connu ; saisies libres rapprochées de Ciqual.
            val typed = items.filter { it.foodCode == null }
            if (typed.isEmpty()) return items
            val meal = MealDTO(MealType.LUNCH, "Stock", typed, prepMinutes = 0, kcal = 0.0, proteinG = 0.0, carbsG = 0.0, fatG = 0.0)
            return items.filter { it.foodCode != null } + resolver.resolve(meal).first.ingredients
        }

        /** Huile de cuisson, sauf si l'huile ou le colza est exclu. */
        fun allowedOil(constraints: GenerationConstraints): IngredientDTO? {
            val probe = MealDTO(MealType.LUNCH, "", listOf(PortionAdjuster.COOKING_OIL), prepMinutes = 0, kcal = 0.0, proteinG = 0.0, carbsG = 0.0, fatG = 0.0)
            val excluded = AIOutputValidator.excludedFood(probe, constraints.excludedFoods)
                ?: AllergyGuard.conflict(probe, constraints.allergies)?.food
            return if (excluded == null) PortionAdjuster.COOKING_OIL else null
        }

        /** Repas les plus chers, assez pour combler `excess` en divisant leur coût par deux (6 au plus). */
        fun costlyMeals(days: List<DayPlanDTO>, excess: Double, locked: Set<String>, recipeNames: Set<String>): List<MealSlot> {
            val candidates = days.flatMap { day ->
                day.meals.mapIndexedNotNull { index, meal ->
                    if ("${day.dayOffset}-$index" in locked || meal.name in recipeNames || meal.prepSessionRef != null || meal.costEur <= 0) null
                    else MealSlot(day.dayOffset, index, meal.costEur)
                }
            }.sortedByDescending { it.cost }
            val picked = mutableListOf<MealSlot>()
            for (slot in candidates) {
                if (picked.sumOf { it.cost / 2 } < excess && picked.size < MAX_COST_RETRIES) picked += slot
            }
            return picked
        }

        /** Ingrédients de la semaine, les plus présents d'abord (paquets déjà ouverts à réutiliser). */
        fun weekIngredients(days: List<DayPlanDTO>): List<String> =
            days.flatMap { it.meals }.flatMap { it.ingredients }.groupingBy { it.name }.eachCount().entries
                .sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key }).map { it.key }

        fun cost(days: List<DayPlanDTO>) = days.flatMap { it.meals }.sumOf { it.costEur }

        /** Coût de la semaine comparé au budget, comme l'onglet Courses (spec 027). */
        fun weekCost(days: List<DayPlanDTO>, ctx: GenerationContext): Double {
            val lines = ShoppingListBuilder.buildFromDays(days, ctx.constraints.ownedSupplements, ctx.pantry)
            return ShoppingListBuilder.summary(lines).budgetCostEur(ctx.constraints.budgetBasis)
        }

        /** Avertissements après recalcul : écarts et budget sur les valeurs finales, plus les repas non vérifiés. */
        fun finalWarnings(
            warnings: List<ValidationIssue>, days: List<DayPlanDTO>, constraints: GenerationConstraints, unverified: Int, weekCost: Double? = null,
        ): List<ValidationIssue> {
            val includeBudget = weekCost != null
            val result = warnings.filter { !it.isRecomputed && (!includeBudget || !it.isBudget) }.toMutableList()
            result += AIOutputValidator.offTargetWarnings(days, constraints.targets)
            if (weekCost != null) result += AIOutputValidator.budgetWarnings(weekCost, constraints)
            if (unverified > 0) result += ValidationIssue.UnverifiedMeals(unverified)
            // Couche Ciqual : visible une fois les aliments reliés, après la validation de la réponse.
            val flagged = days.flatMap { it.meals }.count { AllergyGuard.conflict(it, constraints.allergies) != null }
            if (flagged > 0) result += ValidationIssue.AllergyFlagged(flagged)
            return result
        }
    }
}
