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
    /** Repas remplacé pendant la génération, sans étapes (spec 027). */
    MEAL_DRAFT("MealDraftResponse"),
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
    /** Restes du planning précédent (FR-1706), déduits du coût comme dans l'onglet Courses (spec 027, FR-2714). */
    val carried: List<IngredientDTO> = emptyList(),
    /** Recettes sauvegardées à replacer (spec 014). */
    val recipes: List<MealDTO> = emptyList(),
    /** Achats malins appliqués d'office (spec 027, FR-2718) : recettes nommées et chiffrées comme le produit acheté. */
    val hacks: Set<String> = emptySet(),
    /** Achats malins du planning comptés dans le ticket (appliqués ou acceptés sur la carte des courses). */
    val shoppingAccepted: Set<String> = emptySet(),
    /** Texte de la semaine reçu en flux (spec 017, FR-1717). */
    val onText: ((String) -> Unit)? = null,
) {
    /** Ingrédients proposés à l'IA en priorité : déclarés puis stock (FR-2725) ; déduits des courses une seule fois. */
    val promptPantry get() = pantry + carried

    companion object {
        /**
         * `preferences` et `constraints` : réglages, budget saisi pour une portion en devise locale (2026-12-15) ;
         * `priceFactor` le ramène en euros France (spec 024). L'IA prévoit une portion (spec 017).
         */
        fun of(
            targets: MacroTotals, goal: Goal, preferences: PromptPreferences, constraints: GenerationConstraints,
            priceFactor: Double, cache: FoodMatchCache, supplements: List<OwnedSupplement> = preferences.ownedSupplements,
        ) = GenerationContext(
            targets = targets,
            goal = goal,
            // Arrondi au centime : 137 CHF ÷ 1,37 = 99,999… sinon (spec 024).
            preferences = preferences.copy(weeklyBudgetEur = BudgetMath.cents(preferences.weeklyBudgetEur / priceFactor)),
            constraints = constraints.copy(weeklyBudgetEur = constraints.weeklyBudgetEur / priceFactor),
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
        // Courses au-dessus du plafond : avertissement seulement ; la reprise passe par « Réduire le coût » (spec 027).
        val days = SavedRecipeMatcher.restoreSteps(onTarget, ctx.recipes)
        WeekGeneration(
            WeekPlanDTO(sanitized.prepSessions, days), ctx.pantry,
            finalWarnings(week.warnings, days, ctx.constraints, unverified, weekCost(days, ctx), weekStock(days, ctx)),
        )
    }

    private suspend fun requestWeek(ctx: GenerationContext) = withBudgetRefusalRecovery { scale, feedback ->
        val input = PromptBuilder.weekInput(
            ctx.targets, ctx.goal, ctx.preferences.copy(weeklyBudgetEur = ctx.preferences.weeklyBudgetEur * scale), feedback,
            ctx.promptPantry, ctx.recipes, ctx.constraints.dayCount,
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
                costLimit * scale, listOfNotNull(correction, feedback).joinToString(" ").ifEmpty { null }, ctx.promptPantry, recipes,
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
        val after = days.map { if (it.dayOffset == dayOffset) newDay else it }
        DayGeneration(newDay, withPlanBudget(finalWarnings(result.warnings, listOf(newDay), dayCtx.constraints, unverified), after, ctx, periodBudget))
    }

    /** Remplace le repas `mealIndex` du jour `dayOffset` par une alternative proche en kcal (US3). */
    suspend fun replaceMeal(
        ctx: GenerationContext, days: List<DayPlanDTO>, dayOffset: Int, mealIndex: Int, prepSessionIndexes: Set<Int>,
        periodBudget: Double, cravings: List<Craving> = emptyList(),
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
                others, meal.type, avoid, mealLimit * scale, feedback, cravings,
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
        replacement = BudgetHack.applied(replacement, ctx.hacks)
        // Étapes écrites pour les quantités d'avant ajustement : réécrites par le rédacteur de recettes.
        if (!RecipeConsistency.stepsMatch(replacement)) replacement = replacement.copy(steps = emptyList())
        // Spec 018 : coût calculé par l'application ; courses de la semaine signalées au-dessus du plafond.
        val warnings = result.warnings.filter { !it.isRecomputed } + if (verified) emptyList() else listOf(ValidationIssue.UnverifiedMeals(1))
        MealGeneration(replacement, withPlanBudget(warnings, replaced(days, dayOffset, mealIndex, replacement), ctx, periodBudget))
    }

    /**
     * Remplace le repas `mealIndex` du jour `dayOffset` par une recette sauvegardée choisie (« Une envie particulière ? »,
     * spec 014), sans appel à l'IA (portage de `placeRecipe` iOS) : type et heure de la case gardés, portions ajustées aux
     * macros restantes du jour, coût recalculé ; étapes gardées si les quantités restent proches, sinon réécrites.
     */
    suspend fun placeRecipe(
        ctx: GenerationContext, days: List<DayPlanDTO>, dayOffset: Int, mealIndex: Int, recipe: MealDTO, periodBudget: Double,
    ): MealGeneration = withContext(confined) {
        val day = days.first { it.dayOffset == dayOffset }
        val meal = day.meals[mealIndex]
        val others = day.meals.filterIndexed { index, _ -> index != mealIndex }
        val draft = recipe.copy(type = meal.type, time = meal.time, prepSessionRef = null)
        val (resolved, verified) = resolvedWithParts(draft, ctx.resolver)
        var replacement = PortionAdjuster.adjust(listOf(resolved), ctx.targets - Totals.planned(others), ctx.resolver, ctx.oil)[0]
        replacement = BudgetHack.applied(replacement, ctx.hacks)
        replacement = replacement.copy(steps = if (SavedRecipeMatcher.sameIngredients(replacement.ingredients, recipe.ingredients)) recipe.steps else emptyList())
        val warnings = if (verified) emptyList() else listOf(ValidationIssue.UnverifiedMeals(1))
        MealGeneration(replacement, withPlanBudget(warnings, replaced(days, dayOffset, mealIndex, replacement), ctx, periodBudget))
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
        CostReduction(after, AIOutputValidator.budgetWarnings(weekCost(after, periodCtx), periodCtx.constraints, weekStock(after, periodCtx)))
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
            // Achats malins appliqués (FR-2718) : le produit acheté, à son prix.
            DayPlanDTO(day.dayOffset, adjusted.map { BudgetHack.applied(it, ctx.hacks).copy(steps = emptyList()) })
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
     * Jours hors cible après ajustement : une régénération du jour avec retour précis. Déjeuners et dîners trop
     * répétés sur un jour dans la cible : seul le repas en cause est remplacé (un appel court). Gardés s'ils
     * corrigent sans dégrader l'autre critère.
     */
    private suspend fun retryOffTargetDays(days: List<DayPlanDTO>, ctx: GenerationContext): List<DayPlanDTO> {
        val targets = ctx.targets
        val variety = ctx.preferences.variety
        val guide = PromptBuilder.guide(targets, ctx.preferences)
        val allRepeats = VarietyCheck.repeatedMeals(days, variety)
        // Jours avec une recette sauvegardée ou un repas de session gardés (spec 025, FR-2504).
        val recipeNames = ctx.recipes.map { it.name }.toSet()
        val eligible = days.filter { day -> day.meals.none { it.name in recipeNames } && !BatchPlan.hasBatchMeal(day) }
        val offTarget = eligible.filter { Totals.needsRegeneration(Totals.planned(it.meals), targets) }.map { it.dayOffset }.toSet()
        val repeatedMeals = allRepeats.filter { repeat ->
            repeat.dayOffset !in offTarget && eligible.any { it.dayOffset == repeat.dayOffset }
        }
        if (offTarget.isEmpty() && repeatedMeals.isEmpty()) return days
        val dayLimit = ctx.constraints.budgetCeilingEur / ctx.constraints.dayCount
        val allNames = days.flatMap { it.meals }.map { it.name }
        val (dayDrafts, mealDrafts) = coroutineScope {
            val dayJobs = eligible.filter { it.dayOffset in offTarget }.map { day ->
                val avoid = days.filter { it.dayOffset != day.dayOffset }.flatMap { it.meals }.map { it.name }
                val feedback = buildList {
                    allRepeats.filter { it.dayOffset == day.dayOffset }.forEach { add(PromptBuilder.varietyFeedback(it, days, variety, guide)) }
                    val totals = Totals.planned(day.meals)
                    add(PromptBuilder.offTargetFeedback(totals, targets, PortionAdjuster.hasElasticStarch(day.meals, ctx.resolver)))
                    // Spec 033 (2026-12-16) : protéines en trop expliquées, variété de la période rappelée.
                    PromptBuilder.proteinExcessFeedback(ProteinLoad.of(day.meals, ctx.resolver), totals, targets)?.let(::add)
                    PromptBuilder.dayVarietyFeedback(days, day.dayOffset, variety)?.let(::add)
                }
                async { attempt { requestDay(ctx, day.dayOffset, avoid, costLimit = dayLimit, correction = feedback.joinToString(" ")).sanitized } }
            }
            val mealJobs = repeatedMeals.map { repeat ->
                val day = days.first { it.dayOffset == repeat.dayOffset }
                val limit = maxOf(day.meals[repeat.index].costEur, dayLimit / day.meals.size)
                async { mealDraft(repeat.index, day, limit, PromptBuilder.varietyFeedback(repeat, days, variety, guide), allNames, ctx)?.let { repeat to it } }
            }
            dayJobs.awaitAll().filterNotNull() to mealJobs.awaitAll().filterNotNull()
        }
        // Un seul appel pour les ingrédients ambigus de toutes les reprises.
        answerFoodQuestions(dayDrafts.flatMap { it.meals } + mealDrafts.map { it.second }, ctx)
        val dayCandidates = dayDrafts.mapNotNull { finish(listOf(it), ctx).first.firstOrNull() }
        val mealCandidates = mealDrafts.map { (repeat, draft) -> repeat to finishMeal(draft, repeat.index, days.first { it.dayOffset == repeat.dayOffset }, ctx) }
        var result = days
        fun accept(trial: List<DayPlanDTO>, index: Int, day: Boolean = false) {
            val before = Totals.targetDistance(Totals.planned(result[index].meals), targets)
            val after = Totals.targetDistance(Totals.planned(trial[index].meals), targets)
            val repeatsBefore = VarietyCheck.repeatedMeals(result, variety).size
            val repeatsAfter = VarietyCheck.repeatedMeals(trial, variety).size
            // Santé, puis prix, puis variété (FR-2720) : poisson en conserve en trop retiré quel que soit le prix ; une
            // reprise de variété ne fait ni passer ni monter le ticket au-dessus du plafond.
            val healthAfter = VarietyCheck.healthRepeats(trial, variety)
            val healthBefore = VarietyCheck.healthRepeats(result, variety)
            val fixesHealth = healthAfter < healthBefore
            val affordable = fixesHealth || weekCost(trial, ctx) <= maxOf(ctx.constraints.budgetCeilingEur, weekCost(result, ctx) + 0.01)
            val fixesVariety = repeatsAfter < repeatsBefore && after <= before + 0.15 && affordable
            val fixesTargets = after < before && repeatsAfter <= repeatsBefore
            // Jour régénéré revenu dans la cible (spec 033, 2026-12-16) : nutrition avant variété, une répétition de plus
            // tolérée, jamais de santé (poisson en conserve).
            val rescuesDay = day && after < before && repeatsAfter <= repeatsBefore + 1 && healthAfter <= healthBefore &&
                Totals.needsRegeneration(Totals.planned(result[index].meals), targets) &&
                !Totals.needsRegeneration(Totals.planned(trial[index].meals), targets)
            if (fixesVariety || fixesTargets || rescuesDay) result = trial
        }
        for (candidate in dayCandidates.sortedBy { it.dayOffset }) {
            val index = result.indexOfFirst { it.dayOffset == candidate.dayOffset }
            if (index >= 0) accept(result.toMutableList().also { it[index] = candidate }, index, day = true)
        }
        for ((repeat, meal) in mealCandidates.sortedWith(compareBy({ it.first.dayOffset }, { it.first.index }))) {
            val index = result.indexOfFirst { it.dayOffset == repeat.dayOffset }
            if (index < 0) continue
            val day = result[index]
            accept(result.toMutableList().also { it[index] = day.copy(meals = day.meals.toMutableList().also { m -> m[repeat.index] = meal }) }, index)
        }
        return result
    }

    // Budget (specs 018, 027)

    /**
     * Semaine au-dessus du plafond (spec 027, FR-2703) : jusqu'à `BudgetReduction.MAX_ROUNDS` tours ; à chaque tour, les
     * repas qui utilisent les lignes de courses les plus chères (6 au plus) sont renvoyés à l'IA sans ces produits ; les
     * remplaçants d'une même ligne sont essayés ensemble, puis un par un, et gardés si la semaine coûte moins sans
     * s'écarter des cibles du jour ni répéter les plats. Arrêt sous le plafond ou quand un tour gagne moins de 1 €.
     */
    private suspend fun retryOverBudgetMeals(days: List<DayPlanDTO>, ctx: GenerationContext, locked: Set<String> = emptySet()): List<DayPlanDTO> {
        val ceiling = ctx.constraints.budgetCeilingEur
        if (ceiling <= 0 || days.isEmpty()) return days
        var result = days
        val avoid = days.flatMap { it.meals }.map { it.name }.toMutableList()
        repeat(BudgetReduction.MAX_ROUNDS) {
            val before = weekCost(result, ctx)
            if (before <= ceiling + 0.01) return result
            result = reductionRound(result, before, ctx, locked, avoid.toList())
            result.flatMap { it.meals }.map { it.name }.forEach { if (it !in avoid) avoid += it }
            if (before - weekCost(result, ctx) < BudgetReduction.MIN_ROUND_GAIN_EUR) return result
        }
        return result
    }

    /** Un tour de réduction : remplaçants demandés en parallèle, puis appliqués par ligne de courses. */
    private suspend fun reductionRound(
        days: List<DayPlanDTO>, cost: Double, ctx: GenerationContext, locked: Set<String>, avoid: List<String>,
    ): List<DayPlanDTO> {
        val budget = ctx.constraints.weeklyBudgetEur
        val picked = BudgetReduction.targets(
            days, cost - budget, locked, ctx.recipes.map { it.name }.toSet(), ctx.constraints.ownedSupplements, ctx.promptPantry,
        )
        if (picked.isEmpty()) return days
        val bought = weekIngredients(days)
        val replacements = coroutineScope {
            picked.mapNotNull { target ->
                val day = days.firstOrNull { it.dayOffset == target.offset } ?: return@mapNotNull null
                val meal = day.meals[target.index]
                val feedback = PromptBuilder.weekOverBudgetFeedback(cost, budget, meal.costEur, target.drop, bought.filter { it !in target.drop })
                async { mealDraft(target.index, day, meal.costEur, feedback, avoid, ctx)?.let { target to it } }
            }.awaitAll().filterNotNull()
        }.let { drafts ->
            answerFoodQuestions(drafts.map { it.second }, ctx)
            drafts.associate { (target, draft) -> target to finishMeal(draft, target.index, days.first { it.dayOffset == target.offset }, ctx) }
        }
        var result = days
        // Groupes dans l'ordre des lignes, repas dans l'ordre du choix (même ordre en Swift).
        val groups = LinkedHashMap<String, MutableList<Pair<BudgetReduction.Target, MealDTO>>>()
        for (target in picked) {
            val meal = replacements[target] ?: continue
            groups.getOrPut(target.line) { mutableListOf() } += target to meal
        }
        for (items in groups.values) {
            val trial = accepted(items, result, ctx)
            if (trial != null) { result = trial; continue }
            if (items.size == 1) continue
            for (item in items) accepted(listOf(item), result, ctx)?.let { result = it }
        }
        return result
    }

    /** Semaine avec ces remplaçants si elle coûte moins, chaque jour changé reste près des cibles et les plats ne se répètent pas plus. */
    private fun accepted(items: List<Pair<BudgetReduction.Target, MealDTO>>, days: List<DayPlanDTO>, ctx: GenerationContext): List<DayPlanDTO>? {
        val trial = days.toMutableList()
        for ((target, meal) in items) {
            val dayIndex = trial.indexOfFirst { it.dayOffset == target.offset }
            if (dayIndex < 0) return null
            trial[dayIndex] = trial[dayIndex].copy(meals = trial[dayIndex].meals.toMutableList().also { it[target.index] = meal })
        }
        for (offset in items.map { it.first.offset }.toSet()) {
            val old = days.firstOrNull { it.dayOffset == offset } ?: return null
            val new = trial.firstOrNull { it.dayOffset == offset } ?: return null
            val oldTotals = Totals.planned(old.meals)
            val newTotals = Totals.planned(new.meals)
            // Protéines jamais sacrifiées au budget : pas plus de 5 g sous la cible (ou sous l'ancien jour).
            val proteinFloor = minOf(oldTotals.proteinG, ctx.targets.proteinG) - BudgetReduction.PROTEIN_SLACK_G
            if (Totals.targetDistance(newTotals, ctx.targets) > Totals.targetDistance(oldTotals, ctx.targets) + 0.15 || newTotals.proteinG < proteinFloor) return null
        }
        // Santé, puis prix, puis variété (FR-2720) : compositions répétées et poisson en conserve en trop bloquent.
        val variety = ctx.preferences.variety
        fun blocking(d: List<DayPlanDTO>) = VarietyCheck.repeatedMeals(d, variety).count { it.protein == null } + VarietyCheck.healthRepeats(d, variety)
        if (blocking(trial) > blocking(days) || weekCost(trial, ctx) >= weekCost(days, ctx) - 0.01) return null
        return trial
    }

    /** Brouillon de remplaçant d'un repas (retour `feedback`, plafond `limit`), sans étapes ; null en cas d'échec. */
    private suspend fun mealDraft(index: Int, day: DayPlanDTO, limit: Double, feedback: String, avoid: List<String>, ctx: GenerationContext): MealDTO? {
        val meal = day.meals[index]
        val others = day.meals.filterIndexed { i, _ -> i != index }
        val constraints = ctx.constraints.copy(costLimitEur = limit)
        val input = PromptBuilder.replaceMealInput(ctx.targets, ctx.goal, ctx.preferences, day.dayOffset, others, meal.type, avoid, limit, feedback,
            budgetDays = ctx.constraints.dayCount)
        val decoded = attempt { AIResponseDecoder.decodeMeal(client.generate(ResponseKind.MEAL_DRAFT, PromptBuilder.systemInstructions, input, null)) } ?: return null
        return AIOutputValidator.validate(decoded, constraints, meal.type).sanitized?.copy(prepSessionRef = null, time = meal.time)
    }

    /** Brouillon rapproché de Ciqual (questions déjà posées), portions ajustées aux macros restantes du jour. */
    private fun finishMeal(draft: MealDTO, index: Int, day: DayPlanDTO, ctx: GenerationContext): MealDTO {
        val others = day.meals.filterIndexed { i, _ -> i != index }
        val (resolved, _) = resolvedWithParts(draft, ctx.resolver)
        var replacement = PortionAdjuster.adjust(listOf(resolved), ctx.targets - Totals.planned(others), ctx.resolver, ctx.oil)[0]
        replacement = BudgetHack.applied(replacement, ctx.hacks)
        if (!RecipeConsistency.stepsMatch(replacement)) replacement = replacement.copy(steps = emptyList())
        return replacement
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

        /** Ingrédients de la semaine, les plus présents d'abord (paquets déjà ouverts à réutiliser). */
        fun weekIngredients(days: List<DayPlanDTO>): List<String> =
            days.flatMap { it.meals }.flatMap { it.ingredients }.groupingBy { it.name }.eachCount().entries
                .sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key }).map { it.key }

        fun cost(days: List<DayPlanDTO>) = days.flatMap { it.meals }.sumOf { it.costEur }

        /** Coût de la semaine comparé au budget, comme l'onglet Courses : ticket en paquets entiers (spec 027). */
        fun weekCost(days: List<DayPlanDTO>, ctx: GenerationContext) = weekSummary(days, ctx).checkoutEur

        /** Stock gardé pour la suite compris dans le ticket (FR-2723). */
        fun weekStock(days: List<DayPlanDTO>, ctx: GenerationContext) = weekSummary(days, ctx).keptEur

        private fun weekSummary(days: List<DayPlanDTO>, ctx: GenerationContext): ShoppingSummary {
            val lines = ShoppingListBuilder.buildFromDays(days, ctx.constraints.ownedSupplements, ctx.pantry + ctx.carried, accepted = ctx.shoppingAccepted)
            return ShoppingListBuilder.summary(lines, accepted = ctx.shoppingAccepted)
        }

        /** `days` avec le repas `mealIndex` du jour `dayOffset` remplacé. */
        private fun replaced(days: List<DayPlanDTO>, dayOffset: Int, mealIndex: Int, meal: MealDTO) = days.map { day ->
            if (day.dayOffset != dayOffset) day else day.copy(meals = day.meals.mapIndexed { index, it -> if (index == mealIndex) meal else it })
        }

        /**
         * Courses de tout le planning après un changement partiel (repas remplacé, recette placée, jour régénéré),
         * comparées au plafond de la période comme l'onglet Courses et « Réduire le coût » (`planBudgetWarnings` iOS).
         * Jamais le coût d'un seul repas ou d'un seul jour face à la part du budget qui reste, souvent nulle.
         */
        fun planBudgetWarnings(days: List<DayPlanDTO>, ctx: GenerationContext, periodBudget: Double): List<ValidationIssue> {
            val periodCtx = ctx.copy(constraints = ctx.constraints.copy(weeklyBudgetEur = periodBudget, dayCount = days.size))
            return AIOutputValidator.budgetWarnings(weekCost(days, periodCtx), periodCtx.constraints, weekStock(days, periodCtx))
        }

        /** Plafonds de la part restante (repas, jour) remplacés par les courses de tout le planning. */
        private fun withPlanBudget(
            warnings: List<ValidationIssue>, days: List<DayPlanDTO>, ctx: GenerationContext, periodBudget: Double,
        ): List<ValidationIssue> =
            warnings.filter { it !is ValidationIssue.OverCostLimit && !it.isBudget } + planBudgetWarnings(days, ctx, periodBudget)

        /** Avertissements après recalcul : écarts et budget sur les valeurs finales, plus les repas non vérifiés. */
        fun finalWarnings(
            warnings: List<ValidationIssue>, days: List<DayPlanDTO>, constraints: GenerationConstraints, unverified: Int, weekCost: Double? = null,
            stockEur: Double = 0.0,
        ): List<ValidationIssue> {
            val includeBudget = weekCost != null
            val result = warnings.filter { !it.isRecomputed && (!includeBudget || !it.isBudget) }.toMutableList()
            result += AIOutputValidator.offTargetWarnings(days, constraints.targets)
            if (weekCost != null) result += AIOutputValidator.budgetWarnings(weekCost, constraints, stockEur)
            if (unverified > 0) result += ValidationIssue.UnverifiedMeals(unverified)
            // Couche Ciqual : visible une fois les aliments reliés, après la validation de la réponse.
            val flagged = days.flatMap { it.meals }.count { AllergyGuard.conflict(it, constraints.allergies) != null }
            if (flagged > 0) result += ValidationIssue.AllergyFlagged(flagged)
            return result
        }
    }
}
